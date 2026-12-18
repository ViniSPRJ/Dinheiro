import { createHash } from 'node:crypto';
import { Prisma } from '@prisma/client';
import { z } from 'zod';

const Decimal = Prisma.Decimal.clone({ precision: 60 });
const key = z.string().regex(/^[A-Za-z0-9_@.:-]{1,128}$/);
const currency = z.enum(['BRL', 'USD']);
const day = z.string().regex(/^\d{4}-\d{2}-\d{2}$/).refine(value =>
  value >= '1994-07-01' && Number.isFinite(Date.parse(value))
  && new Date(value).toISOString().slice(0, 10) === value);
const monthKey = z.string().regex(/^\d{4}-(0[1-9]|1[0-2])$/).refine(value => value >= '1994-07');
const nonNegativeAmount = z.string().regex(/^(0|[1-9]\d{0,12})\.\d{2}$/);
const positiveAmount = nonNegativeAmount.refine(value => /[1-9]/.test(value));
const liquidAccount = z.object({
  id: key,
  name: z.string().trim().min(1).max(120),
  kind: z.enum(['CHECKING', 'SAVINGS', 'CASH']),
  currency,
  balance: nonNegativeAmount,
}).strict();
const commitment = z.object({
  id: key,
  name: z.string().trim().min(1).max(120),
  accountId: key,
  currency,
  amount: nonNegativeAmount,
}).strict();
const entry = z.object({
  id: key,
  date: day,
  description: z.string().trim().min(1).max(200),
  amount: positiveAmount,
  currency,
  kind: z.enum(['essential', 'non_essential', 'internal_transfer']),
}).strict();
const month = z.object({
  month: monthKey,
  complete: z.boolean(),
  entries: z.array(entry).max(500),
}).strict();
const ptax = z.object({
  date: day,
  version: key,
  rate: z.string().regex(/^(0|[1-9]\d{0,5})(\.\d{1,8})?$/).refine(value => /[1-9]/.test(value)),
}).strict();
const snapshot = z.object({
  owner: key,
  asOf: day,
  currency,
  coverageReady: z.boolean(),
  issues: z.array(z.string().trim().min(1).max(200)).max(50),
  liquidAccounts: z.array(liquidAccount).min(1).max(100),
  commitments: z.array(commitment).max(100),
  months: z.array(month).min(1).max(12),
  ptax: ptax.nullable().optional(),
}).strict();

function reject(reason: string): never {
  throw new Error(`Liquidity preview rejected: ${reason}`);
}

function isMonthEnded(monthStr: string, asOf: string): boolean {
  const asOfMonth = asOf.slice(0, 7);
  if (monthStr < asOfMonth) return true;
  if (monthStr > asOfMonth) return false;
  const year = Number(monthStr.slice(0, 4));
  const mon = Number(monthStr.slice(5, 7));
  const lastDay = new Date(Date.UTC(year, mon, 0)).getUTCDate();
  return asOf === `${monthStr}-${String(lastDay).padStart(2, '0')}`;
}

// Pure validation and versioning: no database access, no writes, no inference.
export function buildLiquidityPreview(expectedOwner: string, rawInput: unknown) {
  const parsed = snapshot.parse(rawInput);
  if (parsed.owner !== expectedOwner) reject('owner');

  const accounts = new Map<string, z.infer<typeof liquidAccount>>();
  for (const account of parsed.liquidAccounts) {
    if (accounts.has(account.id)) reject('duplicate account');
    if (account.currency !== parsed.currency) reject('account currency');
    accounts.set(account.id, account);
  }

  const commitmentIds = new Set<string>();
  const committed = new Map<string, Prisma.Decimal>();
  for (const item of parsed.commitments) {
    if (commitmentIds.has(item.id)) reject('duplicate commitment');
    commitmentIds.add(item.id);
    const account = accounts.get(item.accountId);
    if (!account) reject('commitment account');
    if (item.currency !== parsed.currency) reject('commitment currency');
    const total = (committed.get(item.accountId) ?? new Decimal(0)).plus(item.amount);
    if (total.gt(account.balance)) reject('commitment exceeds balance');
    committed.set(item.accountId, total);
  }

  const asOfMonth = parsed.asOf.slice(0, 7);
  const monthKeys = new Set<string>();
  const entryIds = new Set<string>();
  for (const bucket of parsed.months) {
    if (monthKeys.has(bucket.month) || bucket.month > asOfMonth) reject('month');
    if (bucket.complete && !isMonthEnded(bucket.month, parsed.asOf)) reject('incomplete current month');
    monthKeys.add(bucket.month);
    for (const item of bucket.entries) {
      if (entryIds.has(item.id)) reject('duplicate entry');
      entryIds.add(item.id);
      if (item.currency !== parsed.currency || !item.date.startsWith(`${bucket.month}-`) || item.date > parsed.asOf) {
        reject('entry');
      }
    }
  }

  const payload = {
    owner: parsed.owner,
    asOf: parsed.asOf,
    currency: parsed.currency,
    coverageReady: parsed.coverageReady,
    issues: parsed.issues,
    liquidAccounts: parsed.liquidAccounts,
    commitments: parsed.commitments,
    months: parsed.months,
    ptax: parsed.ptax ?? null,
  };
  const version = createHash('sha256').update(JSON.stringify(payload)).digest('hex');

  // The owner is part of the hash but never echoed back.
  return {
    version,
    asOf: parsed.asOf,
    currency: parsed.currency,
    coverageReady: parsed.coverageReady,
    issues: parsed.issues,
    liquidAccounts: parsed.liquidAccounts,
    commitments: parsed.commitments,
    months: parsed.months,
    ptax: parsed.ptax ?? null,
  };
}
