import { describe, expect, it, vi, afterAll } from 'vitest';
import { PrismaClient } from '@prisma/client';
import express from 'express';
import jwt from 'jsonwebtoken';
import { createRequire } from 'node:module';
import { reviewStore } from './store.js';
import { runReview } from './runner.js';
import type { Snapshot } from './valuation.js';

vi.mock('../../utils/redis.js', () => ({ redis: {} }));
const enabled = process.env.DINHEIRO_M1_DISPOSABLE_DB === 'true';
const db = new PrismaClient();
afterAll(async () => {
  vi.unstubAllEnvs();
  await db.$disconnect();
});

describe.skipIf(!enabled)('M1 on a disposable migrated database', () => {
  it('leases once, resumes safely, reserves cloud budget once, and serves the correct owner', async () => {
    let time = new Date('2026-12-09T16:00:00Z');
    const store = reviewStore(db, () => time);
    const users = await Promise.all(['owner', 'other'].map(name =>
      db.user.create({ data: { email: name + '@example.invalid' } }),
    ));
    const [owner, other] = users;
    const asOf = time.toISOString();
    const snapshot: Snapshot = { currency: 'BRL', asOf, lines: [{ id: 'synthetic', kind: 'STOCK', quantity: '10', currency: 'BRL',
      price: { value: '100', source: 'synthetic', availableAt: asOf, observedAt: asOf } }] };
    const [job1, job2] = await Promise.all([
      store.enqueue(owner.id, time, snapshot),
      store.enqueue(owner.id, time, snapshot),
    ]);
    expect(job1.id).toBe(job2.id);

    const claims = await Promise.all([store.claim(job1.id), store.claim(job1.id)]);
    expect(claims.filter(Boolean)).toHaveLength(1);
    const first = claims.find(Boolean)!;
    expect(await store.reserve(first, 100, 100)).toBe(true);
    time = new Date(+time + 121_000);
    expect(await runReview(store, job1.id, async (_valuation, reserve) => {
      expect(await reserve(100, 100)).toBe(false);
      return null;
    })).toBe(true);
    expect(await runReview(store, job1.id, async () => { throw Error('duplicate'); })).toBe(false);
    expect(await db.portfolioReviewRun.count()).toBe(1);
    expect(await db.transaction.count()).toBe(0);
    expect(await db.investment.count()).toBe(0);
    expect(await store.latest(other.id)).toBeNull();
    const report = (await store.latest(owner.id))?.report;
    expect(report).toMatchObject({ valuation: { total: '1000.00' } });

    const { default: advisor } = await import('../../routes/advisor.routes.js');
    const { config } = await import('../../config/index.js');
    const request = createRequire(__filename)('supertest');
    const instance = express();
    instance.use('/advisor', advisor);
    instance.use((err: { statusCode?: number }, _req: unknown, res: express.Response, _next: unknown) =>
      res.status(err.statusCode ?? 500).end());
    const token = (id: string) => 'Bearer ' + jwt.sign({ sub: id }, config.jwt.secret);
    const get = () => request(instance).get('/advisor/daily-review');
    expect((await get()).status).toBe(401);
    expect((await get().set('Authorization', token(other.id))).body.data.result).toBeNull();
    vi.stubEnv('NODE_ENV', 'production');
    vi.stubEnv('DINHEIRO_M1_ENABLED', '');
    Reflect.deleteProperty(process.env, 'DINHEIRO_M1_ENABLED');
    expect(process.env.NODE_ENV).toBe('production');
    expect(process.env.DINHEIRO_M1_ENABLED).toBeUndefined();
    const own = await get().set('Authorization', token(owner.id));
    expect(own.body.data.enabled).toBe(true);
    expect(own.body.data.result.report).toMatchObject({ valuation: { total: '1000.00' } });
    expect(own.body.data.result).not.toHaveProperty('input');
    vi.stubEnv('DINHEIRO_M1_ENABLED', 'false');
    expect((await get().set('Authorization', token(owner.id))).body.data).toEqual({ enabled: false, result: null });
  });
});
