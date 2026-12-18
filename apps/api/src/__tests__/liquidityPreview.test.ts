import express from 'express';
import jwt from 'jsonwebtoken';
import { createRequire } from 'node:module';
import { afterEach, beforeEach, expect, it, vi } from 'vitest';
import { config } from '../config/index.js';
import { errorHandler } from '../middleware/errorHandler.js';
import analytics from '../routes/analytics.routes.js';

vi.mock('../config/index.js', () => ({
  config: { nodeEnv: 'test', jwt: { secret: 'synthetic-key-for-liquidity-preview-tests' } },
}));
const { findUnique } = vi.hoisted(() => ({ findUnique: vi.fn() }));
vi.mock('../utils/prisma.js', () => ({ prisma: { user: { findUnique } } }));
vi.mock('../utils/redis.js', () => ({ redis: {} }));

const request = createRequire(__filename)('supertest')(express().use('/analytics', analytics).use(errorHandler));
const path = '/analytics/liquidity-test-preview';
const user = { id: 'liquidity-review', email: 'liquidity@example.invalid', name: null, deletedAt: null };
const token = 'Bearer ' + jwt.sign({ sub: user.id }, config.jwt.secret);
const preview = () => request.get(path).set('Authorization', token);

function snapshot(overrides: Record<string, unknown> = {}) {
  return {
    owner: user.id,
    asOf: '2026-12-18',
    currency: 'BRL',
    coverageReady: true,
    issues: ['Conferido com extrato sintético'],
    liquidAccounts: [
      { id: 'acc-checking', name: 'Conta corrente', kind: 'CHECKING', currency: 'BRL', balance: '1000.00' },
      { id: 'acc-cash', name: 'Caixa', kind: 'CASH', currency: 'BRL', balance: '50.00' },
    ],
    commitments: [{ id: 'com-rent', name: 'Aluguel', accountId: 'acc-checking', currency: 'BRL', amount: '300.00' }],
    months: [{
      month: '2026-12',
      complete: false,
      entries: [{ id: 'ent-1', date: '2026-12-10', description: 'Mercado', amount: '120.50', currency: 'BRL', kind: 'essential' }],
    }],
    ptax: { date: '2026-12-18', version: 'ptax-synthetic-1', rate: '5.4321' },
    ...overrides,
  };
}

function withSnapshot(value: unknown) {
  vi.stubEnv('DINHEIRO_LIQUIDITY_TEST_SNAPSHOT', value === undefined ? undefined : JSON.stringify(value));
  return preview();
}

beforeEach(() => {
  vi.stubEnv('NODE_ENV', 'test');
  vi.stubEnv('DINHEIRO_LIQUIDITY_TEST_USER_ID', user.id);
  vi.stubEnv('DINHEIRO_LIQUIDITY_TEST_SNAPSHOT', undefined);
  vi.stubEnv('DINHEIRO_IRPF_TEST_USER_ID', undefined);
  vi.stubEnv('DINHEIRO_WEEKLY_TEST_USER_ID', undefined);
  vi.stubEnv('DINHEIRO_PDF_TEST_USER_ID', undefined);
  findUnique.mockResolvedValue(user);
});

afterEach(() => {
  vi.unstubAllEnvs();
  vi.resetAllMocks();
});

it('requires authentication', async () => {
  expect((await request.get(path)).status).toBe(401);
});

it('stays closed without its own grant, with another grant, outside test, or outside the synthetic domain', async () => {
  vi.stubEnv('DINHEIRO_LIQUIDITY_TEST_USER_ID', undefined);
  expect((await withSnapshot(snapshot())).status).toBe(403);

  vi.stubEnv('DINHEIRO_LIQUIDITY_TEST_USER_ID', user.id);
  for (const grant of ['DINHEIRO_IRPF_TEST_USER_ID', 'DINHEIRO_WEEKLY_TEST_USER_ID', 'DINHEIRO_PDF_TEST_USER_ID']) {
    vi.stubEnv('DINHEIRO_LIQUIDITY_TEST_USER_ID', undefined);
    vi.stubEnv(grant, user.id);
    expect((await withSnapshot(snapshot())).status).toBe(403);
    vi.stubEnv(grant, undefined);
  }

  vi.stubEnv('DINHEIRO_LIQUIDITY_TEST_USER_ID', 'other');
  expect((await withSnapshot(snapshot())).status).toBe(403);

  vi.stubEnv('DINHEIRO_LIQUIDITY_TEST_USER_ID', user.id);
  findUnique.mockResolvedValueOnce({ ...user, email: 'liquidity@example.org' });
  expect((await withSnapshot(snapshot())).status).toBe(403);

  vi.stubEnv('NODE_ENV', 'production');
  expect((await withSnapshot(snapshot())).status).toBe(403);
});

it('keeps the IRPF history route closed for the liquidity grant', async () => {
  vi.stubEnv('DINHEIRO_LIQUIDITY_TEST_USER_ID', user.id);
  vi.stubEnv('DINHEIRO_IRPF_TEST_USER_ID', undefined);
  const result = await request.get('/analytics/irpf-test-history').set('Authorization', token);
  expect(result.status).toBe(403);
});

it.each([
  ['absent snapshot', undefined],
  ['divergent owner', snapshot({ owner: 'other-owner' })],
  ['mixed currency account', snapshot({ liquidAccounts: [
    { id: 'acc-checking', name: 'Conta corrente', kind: 'CHECKING', currency: 'USD', balance: '1000.00' },
  ] })],
  ['mixed currency entry', snapshot({ months: [{ month: '2026-12', complete: false, entries: [
    { id: 'ent-1', date: '2026-12-10', description: 'Mercado', amount: '1.00', currency: 'USD', kind: 'essential' },
  ] }] })],
  ['commitment above balance', snapshot({ commitments: [
    { id: 'com-rent', name: 'Aluguel', accountId: 'acc-checking', currency: 'BRL', amount: '1000.01' },
  ] })],
  ['duplicate id', snapshot({ liquidAccounts: [
    { id: 'acc-checking', name: 'Conta corrente', kind: 'CHECKING', currency: 'BRL', balance: '1000.00' },
    { id: 'acc-checking', name: 'Caixa', kind: 'CASH', currency: 'BRL', balance: '50.00' },
  ] })],
  ['entry before its month', snapshot({ months: [{ month: '2026-12', complete: false, entries: [
    { id: 'ent-1', date: '2026-11-30', description: 'Mercado', amount: '1.00', currency: 'BRL', kind: 'essential' },
  ] }] })],
  ['entry after asOf', snapshot({ months: [{ month: '2026-12', complete: false, entries: [
    { id: 'ent-1', date: '2026-12-19', description: 'Mercado', amount: '1.00', currency: 'BRL', kind: 'essential' },
  ] }] })],
  ['current month marked complete before month-end', snapshot({ months: [{ month: '2026-12', complete: true, entries: [
    { id: 'ent-1', date: '2026-12-10', description: 'Mercado', amount: '1.00', currency: 'BRL', kind: 'essential' },
  ] }] })],
])('rejects %s with 409 and a generic message', async (_name, value) => {
  const result = await withSnapshot(value);
  expect(result.status).toBe(409);
  expect(result.body).toEqual({
    status: 'error',
    message: 'Confira as contas líquidas, compromissos e despesas do ensaio.',
  });
});

it('returns a versioned preview without the owner and with no-store caching', async () => {
  const result = await withSnapshot(snapshot());
  expect(result.status).toBe(200);
  expect(result.headers['cache-control']).toBe('no-store');
  expect(result.body.status).toBe('success');
  expect(result.body.data.version).toMatch(/^[a-f0-9]{64}$/);
  expect(result.body.data).not.toHaveProperty('owner');
  expect(result.body.data).toMatchObject({
    asOf: '2026-12-18',
    currency: 'BRL',
    coverageReady: true,
    ptax: { date: '2026-12-18', version: 'ptax-synthetic-1', rate: '5.4321' },
  });
});

it('returns ptax null when the snapshot has no quote', async () => {
  const explicit = await withSnapshot(snapshot({ ptax: null }));
  expect(explicit.status).toBe(200);
  expect(explicit.body.data.ptax).toBeNull();

  const omitted = await withSnapshot(snapshot({ ptax: undefined }));
  expect(omitted.status).toBe(200);
  expect(omitted.body.data.ptax).toBeNull();
});

it('sets no-store on 401, preserves stale ptax for client fallback, and allows month-end complete months', async () => {
  const unauth = await request.get(path);
  expect(unauth.status).toBe(401);
  expect(unauth.headers['cache-control']).toBe('no-store');

  const stalePtax = await withSnapshot(snapshot({
    ptax: { date: '2026-12-17', version: 'ptax-stale-1', rate: '5.4321' },
  }));
  expect(stalePtax.status).toBe(200);
  expect(stalePtax.body.data.ptax).toEqual({ date: '2026-12-17', version: 'ptax-stale-1', rate: '5.4321' });

  const monthEnd = await withSnapshot(snapshot({
    asOf: '2024-02-29',
    months: [{ month: '2024-02', complete: true, entries: [
      { id: 'ent-feb', date: '2024-02-29', description: 'Aluguel', amount: '100.00', currency: 'BRL', kind: 'essential' },
    ] }],
    ptax: null,
  }));
  expect(monthEnd.status).toBe(200);
});
