import { createHash, createHmac, randomBytes } from 'node:crypto';
import type { RequestHandler } from 'express';
import { Prisma } from '@prisma/client';
import { z } from 'zod';
import { config } from '../config/index.js';
import { prisma } from '../utils/prisma.js';
import { ConflictError, NotFoundError } from '../middleware/errorHandler.js';

const batch = z.string().regex(/^[a-f0-9]{64}$/);
const draftSchema = z.object({
  source: z.string().regex(/^[a-z0-9_.-]{1,48}$/),
  accountId: z.string().min(1).max(128),
  currency: z.enum(['BRL', 'USD']),
  rows: z.array(z.object({
    sourceId: z.string().regex(/^[a-zA-Z0-9_.:-]{1,100}$/),
    date: z.string().regex(/^[1-9]\d{3}-\d{2}-\d{2}$/).refine(value => {
      const date = new Date(value);
      return Number.isFinite(date.getTime()) && date.toISOString().slice(0, 10) === value;
    }),
    description: z.string().min(1).max(500).refine(v => v.trim().length > 0 && !/^\s*[=+@-]/.test(v) &&
      ![...v].some(char => char.charCodeAt(0) <= 0x1f || char.charCodeAt(0) === 0x7f)),
    amount: z.string().regex(/^-?\d{1,12}\.\d{2}$/).refine(v => Number(v) !== 0),
  }).strict()).min(1).max(200),
}).strict().refine(d => new Set(d.rows.map(r => r.sourceId)).size === d.rows.length);
type Draft = z.infer<typeof draftSchema>;
type Tx = Prisma.TransactionClient;
const digest = (value: unknown) => createHash('sha256').update(JSON.stringify(value)).digest('hex');
const conflict = () => new ConflictError('Revise o extrato e faça outra prévia.');

async function evaluate(tx: Tx, userId: string, draft: Draft, confirmation?: string, resolve = false) {
  const { accountId, currency, rows } = draft;
  const requestHash = digest([userId, draft]);
  // 64 hex characters: fresh nonce, state fingerprint, authenticated tag.
  // A receipt lookup can verify ownership even if the account has since changed.
  const sign = (prefix: string) => prefix + createHmac('sha256', config.jwt.secret)
    .update(JSON.stringify(['bank-v1', requestHash, prefix])).digest('hex').slice(0, 32);
  if (confirmation) {
    // Serialize writers for this account before checking the immutable receipt.
    await tx.$queryRaw`SELECT id FROM "Account" WHERE id = ${accountId} AND "userId" = ${userId} FOR UPDATE`;
    const receipt = await tx.bankImport.findFirst({ where: { userId, batchId: confirmation } });
    if (receipt) {
      if (receipt.requestHash !== requestHash) throw conflict();
      if (!receipt.confirmed && !resolve) throw conflict();
      return { batchId: confirmation, confirmed: receipt.confirmed, rows: receipt.rows };
    }
    if (sign(confirmation.slice(0, 32)) !== confirmation) throw conflict();
    if (resolve) {
      // Under the same account lock, seal an absent batch against a delayed POST.
      await tx.bankImport.create({ data: { batchId: confirmation, userId, requestHash, confirmed: false, rows: [] } });
      return { batchId: confirmation, confirmed: false, rows: [] };
    }
  }
  const account = await tx.account.findFirst({
    where: { id: accountId, userId, currency, isActive: true, isArchived: false, deletedAt: null },
  });
  if (!account) throw new NotFoundError();
  const keys = rows.map(row => 'bank:' + digest([userId, accountId, draft.source, row.sourceId]));
  const input = rows.map((row, i) => ({
    userId, accountId, externalId: keys[i], description: row.description,
    date: new Date(row.date), amount: new Prisma.Decimal(row.amount).abs(),
    type: row.amount.startsWith('-') ? 'EXPENSE' as const : 'INCOME' as const,
  }));
  const history = await tx.transaction.findMany({
    where: { userId, OR: [
      { externalId: { in: keys } },
      { deletedAt: null, date: { in: input.map(r => r.date) },
        OR: [{ accountId }, { transferFromId: accountId }, { transferToId: accountId }] },
    ] },
    select: { id: true, externalId: true, date: true, amount: true, description: true,
      type: true, accountId: true, transferFromId: true, deletedAt: true, status: true },
  });
  const outcomes = input.map(row => {
    const known = history.find(t => t.externalId === row.externalId);
    const same = (t: typeof history[number]) => t.date.getTime() === row.date.getTime() &&
      t.amount.equals(row.amount) && (t.type === 'TRANSFER'
        ? (t.transferFromId === accountId) === (row.type === 'EXPENSE') : t.type === row.type);
    if (known) {
      const matches = !known.deletedAt && known.accountId === accountId && known.type === row.type &&
        known.status !== 'PENDING' && same(known) && known.description === row.description;
      return matches ? { status: 'duplicate', transactionId: known.id } : { status: 'conflict' };
    }
    // No stable match: even a renamed manual entry or transfer needs human review.
    return { status: history.some(t => !t.deletedAt && same(t)) ? 'review' : 'new' };
  });
  const nonce = confirmation?.slice(0, 16) ?? randomBytes(8).toString('hex');
  const batchId = sign(nonce + digest([account.updatedAt, account.currentBalance, outcomes]).slice(0, 16));
  if (!confirmation) return { batchId, confirmed: false, rows: outcomes };
  if (confirmation !== batchId || !outcomes.some(o => o.status === 'new') ||
      outcomes.some(o => o.status === 'conflict' || o.status === 'review')) throw conflict();

  let delta = new Prisma.Decimal(0);
  for (const [i, row] of input.entries()) {
    if (outcomes[i].status !== 'new') continue;
    const saved = await tx.transaction.create({ data: row, select: { id: true } });
    outcomes[i] = { status: 'imported', transactionId: saved.id };
    delta = delta.plus(rows[i].amount);
  }
  await tx.account.update({ where: { id: accountId }, data: { currentBalance: { increment: delta } } });
  await tx.bankImport.create({ data: { batchId, userId, requestHash, rows: outcomes } });
  return { batchId, confirmed: true, rows: outcomes };
}

function handler(confirm: boolean, resolve = false): RequestHandler {
  return async (req, res, next) => {
    try {
      const { draft, batchId } = confirm
        ? z.object({ draft: draftSchema, batchId: batch }).strict().parse(req.body)
        : { draft: draftSchema.parse(req.body), batchId: undefined };
      const data = await prisma.$transaction(tx => evaluate(tx, req.userId!, draft, batchId, resolve),
        { isolationLevel: confirm ? 'ReadCommitted' : 'RepeatableRead', timeout: 15000 });
      res.set('Cache-Control', 'no-store').json({ status: 'success', data });
    } catch (error) { next(error); }
  };
}
export const previewBankImport = handler(false);
export const confirmBankImport = handler(true);
export const resolveBankImport = handler(true, true);
export const bankImportReceipt: RequestHandler = async (req, res, next) => {
  try {
    const batchId = batch.parse(req.params.batchId);
    const receipt = await prisma.bankImport.findFirst({ where: { batchId, userId: req.userId! } });
    if (!receipt) throw new NotFoundError();
    res.set('Cache-Control', 'no-store').json({ status: 'success', data: { batchId, confirmed: receipt.confirmed, rows: receipt.rows } });
  } catch (error) { next(error); }
};
