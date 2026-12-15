import { randomUUID } from 'node:crypto';
import { createRequire } from 'node:module';
import express from 'express';
import jwt from 'jsonwebtoken';
import { expect, it, vi } from 'vitest';

vi.mock('../utils/redis.js', () => ({ redis: {} }));

function fixture(owner: string) {
  const snapshot = (date: string, version: string, cash: string, rate: string) => ({
    date, version, liabilities: 'declared',
    sources: [
      { id: 'cash', kind: 'asset', currency: 'BRL', amount: cash },
      { id: 'loan', kind: 'debt', currency: 'BRL', amount: '200.00' },
      { id: 'broker', kind: 'portfolio', currency: 'USD', amount: '100.00' },
    ].map(row => ({ ...row, owner, version: version + '-' + row.id, asOf: date, validThrough: date, missingCount: 0 })),
    ptax: { date, version: 'quote-' + version, rate },
  });
  const proof = (date: string, version: string, cash: string, rate: string) => ({
    date, version,
    sources: [
      { id: 'cash', owner, kind: 'asset', currency: 'BRL', amount: cash },
      { id: 'loan', owner, kind: 'debt', currency: 'BRL', amount: '200.00' },
      { id: 'broker', owner, kind: 'portfolio', currency: 'USD', amount: '100.00' },
    ],
    ptax: { date, version: 'checked-' + version, rate },
  });
  return {
    history: {
      before: snapshot('2026-01-23', 'start', '1000.00', '5.00'),
      after: snapshot('2026-01-30', 'end', '1100.00', '5.20'),
    },
    proofs: {
      before: proof('2026-01-23', 'proof-start', '1000.00', '5.00'),
      after: proof('2026-01-30', 'proof-end', '1100.00', '5.20'),
    },
  };
}

it.skipIf(process.env.DINHEIRO_FX_DISPOSABLE_DB !== 'true')(
  'isolates weekly test history and checks both closes against independent sources', async () => {
    const { prisma } = await import('../utils/prisma.js');
    const { config } = await import('../config/index.js');
    const { default: analytics } = await import('../routes/analytics.routes.js');
    const { errorHandler } = await import('../middleware/errorHandler.js');
    const app = express().use('/analytics', analytics).use(errorHandler);
    const request = createRequire(__filename)('supertest')(app);
    const route = '/analytics/weekly-test-history';
    const ownerKey = 'DINHEIRO_WEEKLY_TEST_USER_ID';
    const historyKey = 'DINHEIRO_WEEKLY_TEST_HISTORY';
    const proofsKey = 'DINHEIRO_WEEKLY_TEST_PROOFS';
    const configure = (history: unknown, proofs: unknown) => {
      vi.stubEnv(historyKey, JSON.stringify(history));
      vi.stubEnv(proofsKey, JSON.stringify(proofs));
    };
    const ids: string[] = [];
    const create = async (domain = 'example.invalid') => {
      const user = await prisma.user.create({ data: { email: randomUUID() + '@' + domain } });
      ids.push(user.id);
      return user.id;
    };
    const get = (sub: string) => request.get(route).set('Authorization', 'Bearer ' + jwt.sign({ sub }, config.jwt.secret));
    try {
      const owner = await create();
      const other = await create();
      const wrongDomain = await create('other.invalid');
      const { history, proofs } = fixture(owner);
      vi.stubEnv('NODE_ENV', 'test');
      vi.stubEnv(ownerKey, '');
      configure(history, proofs);
      expect((await request.get(route)).status).toBe(401);
      expect((await get(owner)).status).toBe(403);
      vi.stubEnv(ownerKey, wrongDomain);
      expect((await get(wrongDomain)).status).toBe(403);
      vi.stubEnv(ownerKey, owner);
      expect((await get(other)).status).toBe(403);
      vi.stubEnv('NODE_ENV', 'production');
      expect((await get(owner)).status).toBe(403);
      vi.stubEnv('NODE_ENV', 'test');

      const success = await get(owner);
      expect(success.status).toBe(200);
      expect(success.headers['cache-control']).toBe('no-store');
      expect(success.body).toMatchObject({ status: 'success', data: {
        before: { date: '2026-01-23', version: 'start', referenceVersion: 'proof-start',
          brl: '800.00', usd: '100.00', rate: expect.stringMatching(/^5(?:\.0+)?$/), rateDate: '2026-01-23' },
        after: { date: '2026-01-30', version: 'end', referenceVersion: 'proof-end',
          brl: '900.00', usd: '100.00', rate: expect.stringMatching(/^5\.20*$/), rateDate: '2026-01-30' },
      } });
      for (const close of [success.body.data.before, success.body.data.after]) {
        expect(close.sources).toHaveLength(3);
        for (const source of close.sources) expect(source).not.toHaveProperty('owner');
      }
      expect(success.text).not.toContain(owner);

      configure({ ...history, after: { ...history.after, ptax: null } },
        { ...proofs, after: { ...proofs.after, ptax: null } });
      const native = await get(owner);
      expect(native.status).toBe(200);
      expect(native.body.data.after).toMatchObject({ brl: '900.00', usd: '100.00', rate: null, rateDate: null });

      for (const key of [historyKey, proofsKey]) {
        for (const invalid of ['', '{', '{}']) {
          configure(history, proofs);
          vi.stubEnv(key, invalid);
          expect((await get(owner)).status).toBe(409);
        }
      }
      const foreign = fixture(other);
      configure(foreign.history, foreign.proofs);
      expect((await get(owner)).status).toBe(409);
      configure(history, foreign.proofs);
      expect((await get(owner)).status).toBe(409);

      for (const side of ['before', 'after'] as const) {
        const changed = fixture(owner);
        // Offset the asset and debt by the same amount. The net total still matches.
        changed.proofs[side].sources[0].amount = side === 'before' ? '1010.00' : '1110.00';
        changed.proofs[side].sources[1].amount = '210.00';
        configure(history, changed.proofs);
        expect((await get(owner)).status).toBe(409);
      }
      const repeated = fixture(owner);
      repeated.proofs.before.version = repeated.history.before.version;
      configure(history, repeated.proofs);
      expect((await get(owner)).status).toBe(409);
      const partial = fixture(owner);
      partial.history.after.sources[2].missingCount = 1;
      configure(partial.history, proofs);
      expect((await get(owner)).status).toBe(409);
      const wrongRate = fixture(owner);
      wrongRate.proofs.before.ptax.rate = '5.01';
      configure(history, wrongRate.proofs);
      const unverified = await get(owner);
      expect(unverified.status).toBe(200);
      expect(unverified.body.data.before).toMatchObject({ brl: '800.00', usd: '100.00', rate: null, rateDate: null });
      expect(unverified.body.data.after.rateDate).toBe('2026-01-30');

      const moved = fixture(owner);
      moved.history.after.sources[0].id = 'replacement';
      moved.proofs.after.sources[0].id = 'replacement';
      configure(moved.history, moved.proofs);
      expect((await get(owner)).status).toBe(409);
    } finally {
      vi.unstubAllEnvs();
      try {
        await prisma.user.deleteMany({ where: { id: { in: ids } } });
      } finally {
        await prisma.$disconnect();
      }
    }
  });
