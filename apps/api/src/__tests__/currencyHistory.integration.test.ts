import { it, expect, vi } from 'vitest';
import express from 'express';
import jwt from 'jsonwebtoken';
import { createRequire } from 'node:module';

vi.mock('../utils/redis.js', () => ({ redis: {} }));
it.skipIf(process.env.DINHEIRO_FX_DISPOSABLE_DB !== 'true')('keeps historical currencies and honors ownership', async () => {
  const { prisma } = await import('../utils/prisma.js');
  const { config } = await import('../config/index.js');
  const { default: accounts } = await import('../routes/account.routes.js');
  const { default: analytics } = await import('../routes/analytics.routes.js');
  const { brazilDay } = await import('../services/displayCurrency.js');
  const { errorHandler } = await import('../middleware/errorHandler.js');
  const app = express().use(express.json()).use('/accounts', accounts).use('/analytics', analytics).use(errorHandler);
  const request = createRequire(__filename)('supertest')(app);
  const user = await prisma.user.create({ data: { email: 'fx-test@example.invalid' } });
  const token = 'Bearer ' + jwt.sign({ sub: user.id }, config.jwt.secret);
  try {
    const make = (currency: string) => prisma.account.create({ data: {
      userId: user.id, name: currency, type: 'CHECKING', currency, currentBalance: 0, initialBalance: 0,
    } });
    const a = await make('BRL');
    const b = await make('USD');
    const add = (accountId: string | null, amount: string) => prisma.transaction.create({
      data: { userId: user.id, description: 'demo', date: new Date(brazilDay()), type: 'INCOME', accountId, amount },
    });
    await add(a.id, '100');
    await add(b.id, '20');
    const change = (currency: string) => request.patch('/accounts/' + a.id).set('Authorization', token).send({ currency });
    expect((await change('USD')).status).toBe(409);
    expect((await change('BRL')).status).toBe(200);
    const get = () => request.get('/analytics/currency-dashboard').set('Authorization', token);
    expect((await request.get('/analytics/currency-dashboard')).status).toBe(401);
    expect((await get()).body.data.income).toEqual({ BRL: '100.00', USD: '20.00' });
    const flow = await request.get('/analytics/currency-flow').set('Authorization', token);
    expect(flow.body.data.months.at(-1).income).toEqual({ BRL: '100.00', USD: '20.00' });
    await add(null, '4');
    expect((await get()).body.data.income).toBeNull();
  } finally {
    await prisma.user.delete({ where: { id: user.id } });
    await prisma.$disconnect();
  }
});
