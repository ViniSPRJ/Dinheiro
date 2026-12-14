import { randomUUID } from 'node:crypto';
import { createRequire } from 'node:module';
import { expect, it, vi } from 'vitest';
import express from 'express';
import jwt from 'jsonwebtoken';

vi.mock('../utils/redis.js', () => ({ redis: {} }));

it.skipIf(process.env.DINHEIRO_FX_DISPOSABLE_DB !== 'true')('isolates the read-only goal preview and rejects ambiguous funding', async () => {
  const { prisma } = await import('../utils/prisma.js');
  const { config } = await import('../config/index.js');
  const { default: routes } = await import('../routes/goal.routes.js');
  const { errorHandler } = await import('../middleware/errorHandler.js');
  const app = express().use('/api/goals', routes).use(errorHandler);
  const request = createRequire(__filename)('supertest')(app);
  const makeUser = () => prisma.user.create({ data: { email: randomUUID() + '@example.invalid' } });
  const owner = await makeUser();
  const other = await makeUser();
  const route = '/api/goals/reserve-preview';
  const get = (sub = owner.id) => request.get(route).set('Authorization', 'Bearer ' + jwt.sign({ sub }, config.jwt.secret));
  const configure = (...links: unknown[]) => vi.stubEnv('DINHEIRO_GOAL_TEST_LINKS', JSON.stringify(links));
  try {
    const account = (userId: string, currency: string) => prisma.account.create({ data: {
      userId, name: 'Reserva', type: 'SAVINGS', currency, initialBalance: 500, currentBalance: 500,
    } });
    const create = (userId: string) => prisma.goal.create({ data: {
      userId, name: 'Viagem', targetAmount: 6400, currentAmount: 400, targetDate: new Date('2030-07-31'),
    } });
    const brl = await account(owner.id, 'BRL');
    const usd = await account(owner.id, 'USD');
    const outsider = await account(other.id, 'BRL');
    const goal = await create(owner.id);
    const second = await create(owner.id);
    const foreign = await create(other.id);
    const link = { goalID: goal.id, accountID: brl.id, day: 31, currency: 'BRL' };
    const linkUSD = { goalID: second.id, accountID: usd.id, day: 15, currency: 'USD' };
    configure(link, linkUSD);
    expect((await request.get(route)).status).toBe(401);
    vi.stubEnv('DINHEIRO_GOAL_TEST_USER_ID', owner.id);
    expect((await get(other.id)).status).toBe(403);
    vi.stubEnv('NODE_ENV', 'production');
    expect((await get()).status).toBe(403);
    vi.stubEnv('NODE_ENV', 'test');
    await prisma.goalContribution.create({ data: { goalId: goal.id, amount: 100, date: new Date('2020-01-01') } });
    const initial = await get();
    expect(initial.status).toBe(200);
    expect(initial.headers['cache-control']).toBe('no-store');
    expect(initial.body.data.goals).toMatchObject([
      { id: goal.id, accountID: brl.id, reserved: '400.00', balance: '500.00', target: '6400.00', currency: 'BRL', deadline: '2030-07-31' },
      { id: second.id, currency: 'USD', day: 15 },
    ]);
    expect((await get()).body.data.version).toBe(initial.body.data.version);
    for (const invalid of [[link, link], [link, { ...link, goalID: second.id }],
      [{ ...link, accountID: outsider.id }], [{ ...link, goalID: foreign.id }],
      [{ ...link, currency: 'USD' }], [{ ...link, day: 32 }], []]) {
      configure(...invalid);
      expect((await get()).status).toBe(409);
    }
    configure(link, linkUSD);
    const change = (currentBalance: number, isArchived = false) =>
      prisma.account.update({ where: { id: brl.id }, data: { currentBalance, isArchived } });
    await change(501);
    expect((await get()).body.data.version).not.toBe(initial.body.data.version);
    await change(399);
    expect((await get()).status).toBe(409);
    await change(500, true);
    expect((await get()).status).toBe(409);
    await change(500);
    for (const movement of [
      { date: new Date('2099-01-01'), isPending: false },
      { date: new Date('2020-01-01'), isPending: true },
      { date: new Date('2020-01-01'), isPending: false, status: 'PENDING' as const },
    ]) {
      const pending = await prisma.transaction.create({ data: { ...movement, userId: owner.id,
        description: 'Crédito não realizado', type: 'INCOME', amount: 500, accountId: brl.id } });
      expect((await get()).status).toBe(409);
      await prisma.transaction.delete({ where: { id: pending.id } });
    }
    const excess = await prisma.goalContribution.create({ data: {
      goalId: goal.id, amount: 301, date: new Date('2020-02-01'),
    } });
    expect((await get()).status).toBe(409);
    await prisma.goalContribution.delete({ where: { id: excess.id } });
    expect((await get()).status).toBe(200);
    await prisma.goalContribution.create({ data: { goalId: goal.id, amount: 100, date: new Date('2099-01-01') } });
    expect((await get()).status).toBe(409);
    expect(await prisma.goal.findUnique({ where: { id: goal.id } })).toEqual(goal);
    expect(await prisma.goalContribution.count({ where: { goalId: goal.id } })).toBe(2);
  } finally {
    vi.unstubAllEnvs();
    await prisma.user.deleteMany({ where: { id: { in: [owner.id, other.id] } } });
  }
});
