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
    const history = '/analytics/ptax/2024-03-02';
    const fetchBCB = vi.spyOn(globalThis, 'fetch');
    try {
      const read = (url: string) => request.get(url).set('Authorization', token);
      expect((await request.get(history)).status).toBe(401);
      for (const path of ['2024-02-30', '2024-02-01/2024-03-03', '2100-01-01',
        '2024-03-02/2024-03-01', '1994-06-30', '2024-03-02?x=1']) {
        expect((await read('/analytics/ptax/' + path)).status).toBe(400);
      }
      expect(fetchBCB).not.toHaveBeenCalled();
      fetchBCB.mockResolvedValueOnce(Response.json({}, { status: 500 }));
      expect((await read(history)).status).toBe(503);
      fetchBCB.mockResolvedValueOnce(Response.json({ value: [
        { tipoBoletim: 'Fechamento', dataHoraCotacao: '2024-03-01 16:03:40.975', cotacaoVenda: 4.9596 },
      ] }));
      const result = await read(history);
      expect(result.body.data).toEqual({ start: '2024-03-02', end: '2024-03-02',
        previous: { date: '2024-03-01', rate: '4.9596' }, observations: [] });
      expect((await read(history)).body).toEqual(result.body);
      expect(fetchBCB).toHaveBeenCalledTimes(2);
      expect(fetchBCB.mock.calls[1][1]?.headers).toBeUndefined();
      fetchBCB.mockResolvedValueOnce(Response.json({ value: [
        { tipoBoletim: 'Fechamento', dataHoraCotacao: '2024-02-29 14:45:45.193', cotacaoVenda: 4.9833 },
      ] }));
      expect((await read('/analytics/ptax/2024-02-29/2024-03-02')).body.data.observations)
        .toEqual([{ date: '2024-02-29', rate: '4.9833' }]);
    } finally {
      fetchBCB.mockRestore();
    }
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

it.skipIf(process.env.DINHEIRO_FX_DISPOSABLE_DB !== 'true')('keeps a funded goal visible when explicitly requested', async () => {
  const { prisma } = await import('../utils/prisma.js');
  const { config } = await import('../config/index.js');
  const { default: goals } = await import('../routes/goal.routes.js');
  const app = express().use(express.json()).use('/goals', goals);
  const request = createRequire(__filename)('supertest')(app);
  const user = await prisma.user.create({ data: { email: 'goal-test@example.invalid' } });
  const token = 'Bearer ' + jwt.sign({ sub: user.id }, config.jwt.secret);
  try {
    const goal = await prisma.goal.create({ data: { userId: user.id, name: 'Viagem',
      targetAmount: 100, currentAmount: 90, targetDate: new Date('2026-01-20') } });
    const get = (suffix = '') => request.get('/goals' + suffix).set('Authorization', token);
    expect((await get()).body.data.goals).toHaveLength(1);
    const contribution = await request.post('/goals/' + goal.id + '/contributions')
      .set('Authorization', token).send({ amount: 10, date: '2026-01-10' });
    expect(contribution.status).toBe(201);
    expect((await get()).body.data.goals).toHaveLength(0);
    expect((await get('?includeCompleted=true')).body.data.goals).toMatchObject([
      { id: goal.id, currentAmount: 100, targetAmount: 100, isCompleted: true },
    ]);
  } finally {
    await prisma.user.delete({ where: { id: user.id } });
    await prisma.$disconnect();
  }
});
