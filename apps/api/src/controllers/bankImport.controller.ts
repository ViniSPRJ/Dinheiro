import { createHash, createHmac, randomBytes } from 'node:crypto';
import type { RequestHandler } from 'express';
import { Prisma, type BankImport, type Transaction } from '@prisma/client';
import { z } from 'zod';
import { config } from '../config/index.js';
import { prisma } from '../utils/prisma.js';
import { pdfPrefix, requirePdfTest } from '../services/pdfTestImport.js';
import { ledgerSnapshot } from '../services/ledgerSnapshot.js';
import { wealthLedger } from '../services/wealthLedger.js';
import { BadRequestError, ConflictError, NotFoundError } from '../middleware/errorHandler.js';

const pdfSource = 'santander-pdf-test';
const batch = z.string().regex(/^[a-f0-9]{64}$/);
const draftSchema = z.object({
  source: z.string().regex(/^[a-z0-9_.-]{1,48}$/),
  pdfVersion: batch.optional(),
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
}).strict().refine(d => new Set(d.rows.map(r => r.sourceId)).size === d.rows.length)
  .refine(d => d.source === pdfSource
    ? d.currency === 'BRL' && !!d.pdfVersion &&
      new Set(d.rows.map(r => r.date + ':' + r.amount.replace(/^(-?)0+(?=\d)/, '$1'))).size === d.rows.length
    : d.pdfVersion === undefined);
type Draft = z.infer<typeof draftSchema>;
type Tx = Prisma.TransactionClient;
const digest = (value: unknown) => createHash('sha256').update(JSON.stringify(value)).digest('hex');
const conflict = () => new ConflictError('Revise o extrato e faça outra prévia.');

function receiptData({ batchId, confirmed, rows, reversedAt }: BankImport) {
  return { batchId, confirmed, rows, ...(reversedAt && { reversed: true }) };
}

// Keep only a fingerprint of the original records. Order and identity are bound to
// the imported receipt rows. No PDF, draft or copy of the descriptions is stored.
function importedHash(records: Transaction[]) {
  return digest(records.map(t => [t.id, t.userId, t.accountId, t.externalId, t.date, t.type, t.amount,
    t.description, t.status, t.isPending, t.transferFromId, t.transferToId, t.recurringRuleId,
    t.categoryId, t.notes, t.mlCategorized, t.categoryConfidence, t.createdAt, t.updatedAt, t.deletedAt]));
}

async function reversePdf(tx: Tx, receipt: BankImport, accountId: string) {
  if (!receipt.pdfTest || !receipt.confirmed || !receipt.importedHash) throw conflict();
  if (receipt.reversedAt) return receiptData(receipt);
  const { userId, batchId } = receipt;
  const outcomes = z.array(z.object({
    status: z.enum(['imported', 'duplicate']), transactionId: z.string(),
  })).safeParse(receipt.rows);
  if (!outcomes.success) throw conflict();
  const ids = outcomes.data.filter(r => r.status === 'imported').map(r => r.transactionId);
  if (!ids.length || new Set(ids).size !== ids.length) throw conflict();
  // Archiving or soft deletion leaves the balance in place. Undo the original
  // posting on that same account without changing its visibility or status.
  const account = await tx.account.findFirst({
    where: { id: accountId, userId, currency: 'BRL' }, select: { id: true },
  });
  if (!account) throw conflict();

  await tx.$queryRaw`SELECT id FROM "Transaction" WHERE "userId" = ${userId}
    AND "accountId" = ${accountId} AND id IN (${Prisma.join(ids)}) ORDER BY id FOR UPDATE`;
  const where = { userId, accountId, id: { in: ids }, deletedAt: null, tags: { none: {} } };
  const records = await tx.transaction.findMany({ where });
  const byId = new Map(records.map(t => [t.id, t]));
  if (records.length !== ids.length || importedHash(ids.map(id => byId.get(id)!)) !== receipt.importedHash) {
    throw conflict();
  }
  const delta = records.reduce((sum, t) => t.type === 'INCOME' ? sum.plus(t.amount) : sum.minus(t.amount),
    new Prisma.Decimal(0));
  const reversedAt = new Date();
  const removed = await tx.transaction.updateMany({ where, data: { deletedAt: reversedAt } });
  if (removed.count !== ids.length) throw conflict();
  await tx.account.update({ where: { id: accountId }, data: { currentBalance: { decrement: delta } } });
  return receiptData(await tx.bankImport.update({ where: { batchId }, data: { reversedAt } }));
}

type Operation = 'preview' | 'confirm' | 'resolve' | 'reverse';
async function evaluate(tx: Tx, userId: string, draft: Draft, operation: Operation, confirmation?: string) {
  const pdfTest = draft.source === pdfSource;
  const { accountId, currency, rows } = draft;
  const requestHash = digest([userId, draft]);
  // 64 hex characters: fresh nonce, state fingerprint, authenticated tag.
  // A receipt lookup can verify ownership even if the account has since changed.
  const sign = (prefix: string) => prefix + createHmac('sha256', config.jwt.secret)
    .update(JSON.stringify(['bank-v1', requestHash, prefix])).digest('hex').slice(0, 32);
  if (confirmation) {
    // The reviewed version covers every account. Serialize PDF writes by
    // owner first, in the same lock order as the account directory.
    if (pdfTest) {
      await tx.$queryRaw`SELECT id FROM "User" WHERE id = ${userId} FOR NO KEY UPDATE`;
    }
    await tx.$queryRaw`SELECT id FROM "Account" WHERE id = ${accountId} AND "userId" = ${userId} FOR UPDATE`;
    const receipt = await tx.bankImport.findFirst({ where: { userId, batchId: confirmation } });
    if (receipt) {
      if (receipt.requestHash !== requestHash || receipt.pdfTest !== pdfTest) throw conflict();
      if (operation === 'reverse') return reversePdf(tx, receipt, accountId);
      if (!receipt.confirmed && operation !== 'resolve') throw conflict();
      return receiptData(receipt);
    }
    if (operation === 'reverse' || sign(confirmation.slice(0, 32)) !== confirmation) throw conflict();
    if (operation === 'resolve') {
      // Under the same account lock, seal an absent batch against a delayed POST.
      await tx.bankImport.create({ data: { batchId: confirmation, userId, requestHash, pdfTest, confirmed: false, rows: [] } });
      return { batchId: confirmation, confirmed: false, rows: [] };
    }
  }
  const account = await tx.account.findFirst({
    where: { id: accountId, userId, currency, isActive: true, isArchived: false, deletedAt: null },
  });
  if (!account || (pdfTest && account.type !== 'CHECKING')) throw new NotFoundError();
  if (pdfTest) {
    const ledger = wealthLedger(await ledgerSnapshot(tx, userId));
    if (!ledger.coverageReady || ledger.version !== draft.pdfVersion || rows.some(r => r.date > ledger.asOf)) {
      throw conflict();
    }
  }
  const prefix = pdfTest ? pdfPrefix : 'bank:';
  const keys = rows.map(row => prefix + digest([userId, accountId, draft.source, row.sourceId]));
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

  const imported: Transaction[] = [];
  let delta = new Prisma.Decimal(0);
  for (const [i, row] of input.entries()) {
    if (outcomes[i].status !== 'new') continue;
    const saved = await tx.transaction.create({ data: row });
    if (pdfTest) imported.push(saved);
    outcomes[i] = { status: 'imported', transactionId: saved.id };
    delta = delta.plus(rows[i].amount);
  }
  await tx.account.update({ where: { id: accountId }, data: { currentBalance: { increment: delta } } });
  await tx.bankImport.create({ data: { batchId, userId, requestHash, rows: outcomes, pdfTest,
    importedHash: pdfTest ? importedHash(imported) : null } });
  return { batchId, confirmed: true, rows: outcomes };
}

function handler(operation: Operation): RequestHandler {
  const confirm = operation !== 'preview';
  return async (req, res, next) => {
    try {
      const { draft, batchId } = confirm
        ? z.object({ draft: draftSchema, batchId: batch }).strict().parse(req.body)
        : { draft: draftSchema.parse(req.body), batchId: undefined };
      if (draft.source === pdfSource) requirePdfTest(req);
      else if (operation === 'reverse') throw new BadRequestError();
      const data = await prisma.$transaction(tx => evaluate(tx, req.userId!, draft, operation, batchId),
        { isolationLevel: confirm ? 'ReadCommitted' : 'RepeatableRead', timeout: 15000 });
      res.set('Cache-Control', 'no-store').json({ status: 'success', data });
    } catch (error) { next(error); }
  };
}
export const previewBankImport = handler('preview');
export const confirmBankImport = handler('confirm');
export const resolveBankImport = handler('resolve');
export const reverseBankImport = handler('reverse');
export const bankImportReceipt: RequestHandler = async (req, res, next) => {
  try {
    const batchId = batch.parse(req.params.batchId);
    const receipt = await prisma.bankImport.findFirst({ where: { batchId, userId: req.userId! } });
    if (!receipt) throw new NotFoundError();
    if (receipt.pdfTest) requirePdfTest(req);
    res.set('Cache-Control', 'no-store').json({ status: 'success', data: receiptData(receipt) });
  } catch (error) { next(error); }
};
