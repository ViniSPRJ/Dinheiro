import express from 'express';
import jwt from 'jsonwebtoken';
import { createRequire } from 'node:module';
import { afterEach, beforeEach, expect, it, vi } from 'vitest';
import { config } from '../config/index.js';
import { errorHandler } from '../middleware/errorHandler.js';
import analytics from '../routes/analytics.routes.js';

vi.mock('../config/index.js', () => ({
  config: { nodeEnv: 'test', jwt: { secret: 'synthetic-key-for-irpf-history-tests' } },
}));
const { findUnique, snapshot } = vi.hoisted(() => ({ findUnique: vi.fn(), snapshot: vi.fn() }));
vi.mock('../utils/prisma.js', () => ({ prisma: { user: { findUnique }, $transaction: snapshot } }));
vi.mock('../utils/redis.js', () => ({ redis: {} }));

const request = createRequire(__filename)('supertest')(express().use('/analytics', analytics).use(errorHandler));
const path = '/analytics/irpf-test-history';
const user = { id: 'irpf-review', email: 'irpf@example.invalid', name: null, deletedAt: null };
const token = 'Bearer ' + jwt.sign({ sub: user.id }, config.jwt.secret);
const history = () => request.get(path).set('Authorization', token);

beforeEach(() => {
  vi.stubEnv('NODE_ENV', 'test');
  vi.stubEnv('DINHEIRO_IRPF_TEST_USER_ID', user.id);
  vi.stubEnv('DINHEIRO_RECEIPT_TEST_USER_ID', undefined);
  vi.stubEnv('DINHEIRO_PDF_TEST_USER_ID', undefined);
  findUnique.mockResolvedValue(user);
});

afterEach(() => {
  vi.unstubAllEnvs();
  vi.resetAllMocks();
});

it('requires authentication and never borrows the receipt or pdf grants', async () => {
  expect((await request.get(path)).status).toBe(401);
  vi.stubEnv('DINHEIRO_RECEIPT_TEST_USER_ID', user.id);
  vi.stubEnv('DINHEIRO_IRPF_TEST_USER_ID', undefined);
  expect((await history()).status).toBe(403);
  vi.stubEnv('DINHEIRO_PDF_TEST_USER_ID', user.id);
  expect((await history()).status).toBe(403);
  vi.stubEnv('DINHEIRO_IRPF_TEST_USER_ID', 'other');
  expect((await history()).status).toBe(403);
  expect(snapshot).not.toHaveBeenCalled();
});

it('blocks other domains and production before reading the ledger', async () => {
  findUnique.mockResolvedValueOnce({ ...user, email: 'irpf@example.org' });
  expect((await history()).status).toBe(403);
  vi.stubEnv('NODE_ENV', 'production');
  expect((await history()).status).toBe(403);
  expect(snapshot).not.toHaveBeenCalled();
});

it('reads only the authorized synthetic owner and leaves receipt and pdf access disabled', async () => {
  const findMany = vi.fn().mockResolvedValue([]);
  snapshot.mockImplementationOnce(read => read({
    account: { findMany, count: async () => 0 },
    transaction: { findMany },
    investment: { findMany },
  }));
  expect((await request.get('/analytics/receipt-test-history').set('Authorization', token)).status).toBe(403);
  expect((await request.get('/analytics/pdf-test-history').set('Authorization', token)).status).toBe(403);
  const result = await history();
  expect(result.status).toBe(200);
  expect(result.headers['cache-control']).toBe('no-store');
  expect(result.body.data).toMatchObject({ accounts: [], entries: [], version: expect.stringMatching(/^[a-f0-9]{64}$/) });
  expect(findMany).toHaveBeenCalledTimes(3);
  for (const [query] of findMany.mock.calls) expect(query.where.userId).toBe(user.id);
});
