import { it, expect, vi } from 'vitest';
import express from 'express';
import jwt from 'jsonwebtoken';
import { createRequire } from 'node:module';

vi.mock('../utils/redis.js', () => ({ redis: {} }));

it.skipIf(process.env.DINHEIRO_FX_DISPOSABLE_DB !== 'true')('serves an isolated wealth ledger and previews explicit card pairs without writes', async () => {
  const { prisma } = await import('../utils/prisma.js');
  const { config } = await import('../config/index.js');
  const { default: analytics } = await import('../routes/analytics.routes.js');
  const { errorHandler } = await import('../middleware/errorHandler.js');
  const app = express().use(express.json()).use('/analytics', analytics).use(errorHandler);
  const request = createRequire(__filename)('supertest')(app);
  const user = await prisma.user.create({ data: { email: 'wealth-ledger-test@example.invalid' } });
  const other = await prisma.user.create({ data: { email: 'wealth-ledger-other@example.invalid' } });
  const token = 'Bearer ' + jwt.sign({ sub: user.id }, config.jwt.secret);
  try {
    const makeAccount = (ownerId: string, name: string, type: 'CHECKING' | 'CREDIT_CARD', currency: string, balance: string) =>
      prisma.account.create({ data: { userId: ownerId, name, type, currency,
        currentBalance: balance, initialBalance: balance } });
    const brl = await makeAccount(user.id, 'Conta BRL', 'CHECKING', 'BRL', '100.00');
    const usd = await makeAccount(user.id, 'Conta USD', 'CHECKING', 'USD', '25.00');
    const card = await makeAccount(user.id, 'Cartão', 'CREDIT_CARD', 'BRL', '0.00');
    const outsider = await makeAccount(other.id, 'Privada', 'CHECKING', 'BRL', '999.00');
    const receipt = () => request.get("/analytics/receipt-test-history").set("Authorization", token);
    expect((await request.get("/analytics/receipt-test-history")).status).toBe(401);
    expect((await receipt()).status).toBe(403);
    try {
      vi.stubEnv("DINHEIRO_RECEIPT_TEST_USER_ID", other.id);
      expect((await receipt()).status).toBe(403);
      vi.stubEnv("DINHEIRO_RECEIPT_TEST_USER_ID", user.id);
      const preview = await receipt();
      expect(preview.status).toBe(200);
      expect(preview.body.data.accounts.map((a: { id: string }) => a.id).sort()).toEqual([brl.id, usd.id, card.id].sort());
      vi.stubEnv("NODE_ENV", "production");
      expect((await receipt()).status).toBe(403);
    } finally {
      vi.unstubAllEnvs();
    }
    const getLedger = () => request.get('/analytics/wealth-ledger').set('Authorization', token);
    expect((await getLedger()).body.data.coverageReady).toBe(true);
    const hidden = await prisma.account.create({ data: { userId: user.id, name: 'Dívida arquivada',
      type: 'LOAN', currency: 'BRL', initialBalance: -400, currentBalance: -400, isArchived: true } });
    expect((await getLedger()).body.data.coverageReady).toBe(false);
    await prisma.account.update({ where: { id: hidden.id }, data: { isArchived: false } });
    expect((await getLedger()).body.data.coverageReady).toBe(true);
    const date = new Date('2026-01-02T12:00:00.000Z');
    const debit = await prisma.transaction.create({ data: { userId: user.id, description: 'Pagamento fatura',
      date, type: 'EXPENSE', accountId: brl.id, amount: '10.00' } });
    const credit = await prisma.transaction.create({ data: { userId: user.id, description: 'Crédito fatura',
      date, type: 'INCOME', accountId: card.id, amount: '10.00' } });
    const privateMovement = await prisma.transaction.create({ data: { userId: other.id, description: 'Movimento privado',
      date, type: 'INCOME', accountId: outsider.id, amount: '999.00' } });

    const get = () => request.get('/analytics/wealth-ledger').set('Authorization', token);
    expect((await request.get('/analytics/wealth-ledger')).status).toBe(401);
    const initial = await get();
    expect(initial.status).toBe(200);
    expect(initial.body.data.accounts.map((a: { id: string }) => a.id)).toEqual(expect.arrayContaining([brl.id, usd.id, card.id]));
    expect(initial.body.data.accounts.map((a: { id: string }) => a.id)).not.toContain(outsider.id);
    expect(initial.body.data.entries.map((e: { id: string }) => e.id)).toEqual(expect.arrayContaining([debit.id, credit.id]));
    expect(initial.body.data.entries.map((e: { id: string }) => e.id)).not.toContain(privateMovement.id);
    expect(initial.body.data.totals).toEqual(expect.arrayContaining([
      expect.objectContaining({ currency: 'BRL', expense: '0.00', income: '0.00', pendingCredits: '10.00', pendingDebits: '10.00' }),
      expect.objectContaining({ currency: 'USD', opening: '25.00', closing: '25.00' }),
    ]));

    const syntheticRows = async () => {
      const where = { userId: { in: [user.id, other.id] } };
      return {
        accounts: await prisma.account.findMany({ where, orderBy: { id: 'asc' } }),
        transactions: await prisma.transaction.findMany({ where, orderBy: { id: 'asc' } }),
      };
    };
    const beforePDF = await syntheticRows();
    try {
      vi.stubEnv('DINHEIRO_PDF_TEST_USER_ID', user.id);
      const pdf = await request.get('/analytics/pdf-test-history').set('Authorization', token);
      expect(pdf.status).toBe(200);
      expect(pdf.body.data.accounts.map((a: { id: string }) => a.id).sort())
        .toEqual([brl.id, usd.id, card.id, hidden.id].sort());
      expect(pdf.body.data.entries.map((e: { id: string }) => e.id).sort())
        .toEqual([debit.id, credit.id].sort());
      expect(await syntheticRows()).toEqual(beforePDF);
    } finally {
      vi.unstubAllEnvs();
    }

    const beforeCounts = {
      accounts: await prisma.account.count({ where: { userId: user.id } }),
      transactions: await prisma.transaction.count({ where: { userId: user.id } }),
    };
    const preview = await request.post('/analytics/wealth-ledger/preview').set('Authorization', token)
      .send({ version: initial.body.data.version, pairs: [{ debitId: debit.id, creditId: credit.id, interest: '0.00' }] });
    expect(preview.status).toBe(200);
    expect(preview.body.data.entries).toHaveLength(1);
    expect(preview.body.data.entries[0]).toMatchObject({ id: debit.id, to: card.id, kind: 'Pagamento de fatura' });
    expect(await prisma.account.count({ where: { userId: user.id } })).toBe(beforeCounts.accounts);
    expect(await prisma.transaction.count({ where: { userId: user.id } })).toBe(beforeCounts.transactions);

    await prisma.transaction.create({ data: { userId: user.id, description: 'Histórico alterado',
      date, type: 'INCOME', accountId: brl.id, amount: '1.00' } });
    const stale = await request.post('/analytics/wealth-ledger/preview').set('Authorization', token)
      .send({ version: initial.body.data.version, pairs: [{ debitId: debit.id, creditId: credit.id, interest: '0.00' }] });
    expect(stale.status).toBe(409);
  } finally {
    await prisma.user.deleteMany({ where: { id: { in: [user.id, other.id] } } });
    await prisma.$disconnect();
  }
});
