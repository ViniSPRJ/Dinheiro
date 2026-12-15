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
      expect(success.body.data.flows).toBeNull();

      const friday = '2026-01-30';
      const sunday = '2026-02-01';
      const monday = '2026-02-02';
      const calendarClose = async (date: string, quoteDate: string, proofDate = quoteDate, proofRate = '5.20') => {
        const pair = fixture(owner);
        pair.history.after.date = date;
        pair.proofs.after.date = date;
        for (const source of pair.history.after.sources) {
          source.asOf = date;
          source.validThrough = date;
        }
        pair.history.after.ptax.date = quoteDate;
        pair.proofs.after.ptax.date = proofDate;
        pair.proofs.after.ptax.rate = proofRate;
        configure(pair.history, pair.proofs);
        const response = await get(owner);
        expect(response.status).toBe(200);
        expect(response.body.data.before.rateDate).toBe('2026-01-23');
        expect(response.body.data.after).toMatchObject({ date, brl: '900.00', usd: '100.00' });
        return response.body.data.after;
      };
      expect(await calendarClose(sunday, friday)).toMatchObject({
        rate: expect.stringMatching(/^5\.20*$/), rateDate: friday, rateCalendar: 'BR-2026-v1',
      });
      // Missing an expected publication is different from a scheduled non-publication day.
      for (const [date, quoteDate, proofDate, proofRate] of [
        [sunday, '2026-01-29'], [sunday, monday], [sunday, sunday],
        [sunday, friday, '2026-01-29'], [sunday, friday, friday, '5.21'], [monday, friday],
      ]) {
        const after = await calendarClose(date, quoteDate, proofDate, proofRate);
        expect(after, JSON.stringify({ date, quoteDate, proofDate, proofRate })).toMatchObject({
          rate: null, rateDate: null, rateCalendar: null,
        });
      }

      // Historical closes use the publication calendar for the closing date.
      const archiveVersion = 'BR-1994-2025-v1';
      for (const [start, end, publication, proofDate, proofRate, verified] of [
        ['2025-12-18', '2025-12-21', '2025-12-19', '2025-12-19', '5.20', true],
        ['2025-02-27', '2025-03-04', '2025-02-28', '2025-02-28', '5.20', true],
        ['2025-12-18', '2025-12-22', '2025-12-22', '2025-12-22', '5.20', true],
        ['2025-12-18', '2025-12-22', '2025-12-19', '2025-12-19', '5.20', false],
        ['2025-12-18', '2025-12-21', '2025-12-19', null, null, false],
        ['2025-12-18', '2025-12-21', '2025-12-19', '2025-12-18', '5.20', false],
        ['2025-12-18', '2025-12-21', '2025-12-19', '2025-12-19', '5.21', false],
      ] as const) {
        const pair = fixture(owner);
        for (const side of ['before', 'after'] as const) {
          const date = side === 'before' ? start : end;
          pair.history[side].date = pair.proofs[side].date = date;
          for (const source of pair.history[side].sources) {
            source.asOf = source.validThrough = date;
          }
        }
        pair.history.before.ptax.date = pair.proofs.before.ptax.date = start;
        pair.history.after.ptax.date = publication;
        const ptax = proofDate ? { date: proofDate, version: 'checked-historical', rate: proofRate } : null;
        configure(pair.history, { before: pair.proofs.before, after: { ...pair.proofs.after, ptax } });
        const response = await get(owner);
        expect(response.status).toBe(200);
        expect(response.body.data.before).toMatchObject({ date: start, rateDate: start, rateCalendar: archiveVersion });
        expect(response.body.data.after, JSON.stringify({ end, publication, proofDate, proofRate })).toMatchObject({
          date: end, brl: '900.00', usd: '100.00',
          rate: verified ? expect.stringMatching(/^5\.20*$/) : null,
          rateDate: verified ? publication : null,
          rateCalendar: verified ? archiveVersion : null,
        });
      }

      const conflicting = fixture(owner);
      for (const pair of [conflicting.history, conflicting.proofs]) {
        pair.after.date = '2026-01-25';
        pair.after.ptax.date = '2026-01-23';
      }
      for (const source of conflicting.history.after.sources) {
        source.asOf = source.validThrough = conflicting.history.after.date;
      }
      configure(conflicting.history, conflicting.proofs);
      const inconsistent = await get(owner);
      expect(inconsistent.status).toBe(200);
      expect(inconsistent.body.data.before).toMatchObject({ rate: null, brl: '800.00' });
      expect(inconsistent.body.data.after).toMatchObject({ rate: null, brl: '900.00' });

      const cash = { sourceId: 'cash', owner, currency: 'BRL' };
      const deposit = { ...cash, id: 'deposit', date: '2026-01-24', kind: 'inflow', amount: '150.00', version: 'd1' };
      const expense = { ...cash, id: 'expense', date: '2026-01-30', kind: 'spending', amount: '50.00', version: 'e1' };
      const flows = [deposit, expense];
      const references = [
        { ...cash, id: 'deposit', date: '2026-01-24', kind: 'inflow', amount: '150.00', version: 'r1' },
        { ...cash, id: 'expense', date: '2026-01-30', kind: 'spending', amount: '50.00', version: 'r2' },
      ];
      const withFlows = async (rows?: typeof flows, evidence?: typeof flows) => {
        configure({ ...history, flows: rows }, { ...proofs, flows: evidence });
        return get(owner);
      };
      const explained = await withFlows(flows, references);
      expect(explained.status).toBe(200);
      expect(explained.body.data.flows).toEqual([
        { id: 'deposit', sourceId: 'cash', date: '2026-01-24', currency: 'BRL', kind: 'inflow',
          amount: '150.00', version: 'd1', referenceVersion: 'r1' },
        { id: 'expense', sourceId: 'cash', date: '2026-01-30', currency: 'BRL', kind: 'spending',
          amount: '50.00', version: 'e1', referenceVersion: 'r2' },
      ]);
      expect(explained.text).not.toContain(owner);
      const loss = { ...cash, id: 'loss', date: '2026-01-27', kind: 'earnings', amount: '-50.00', version: 'l1' };
      expect((await withFlows([deposit, loss], [references[0], { ...loss, version: 'r3' }])).status).toBe(200);

      expect((await withFlows(flows)).status).toBe(409);
      expect((await withFlows(undefined, references)).status).toBe(409);
      expect((await withFlows(flows, references.slice(0, 1))).status).toBe(409);
      // A net change of 100 in both inputs cannot conceal different components.
      expect((await withFlows(flows, [{ ...references[0], amount: '160.00' },
        { ...references[1], amount: '60.00' }])).status).toBe(409);
      for (const mismatch of [
        { version: expense.version }, { id: 'different' }, { owner: other },
        { date: '2026-01-29' }, { kind: 'earnings', amount: '-50.00' },
      ]) {
        const rejected = await withFlows(flows, [references[0], { ...references[1], ...mismatch }]);
        expect(rejected.status, JSON.stringify(mismatch)).toBe(409);
      }
      // Matching copies do not make an invalid movement valid.
      for (const invalid of [
        { id: deposit.id }, { owner: other }, { sourceId: 'unknown' }, { currency: 'USD' },
        { date: '2026-01-23' }, { date: '2026-01-31' }, { amount: '49.99' },
        { amount: '-50.00' }, { amount: '50.001' }, { kind: 'transfer' },
      ]) {
        const rejected = await withFlows([deposit, { ...expense, ...invalid }],
          [references[0], { ...references[1], ...invalid }]);
        expect(rejected.status, JSON.stringify(invalid)).toBe(409);
      }

      // Paying principal reduces cash and the liability by the same amount.
      const payment = fixture(owner);
      for (const pair of [payment.history, payment.proofs]) {
        pair.after.sources.find(row => row.id === 'cash')!.amount = '950.00';
        pair.after.sources.find(row => row.id === 'loan')!.amount = '150.00';
      }
      const transfer = { ...cash, id: 'principal', date: '2026-01-27', kind: 'transfer', amount: '50.00' };
      const withTransfer = async (destinationId?: string, checkedDestination = destinationId) => {
        configure(
          { ...payment.history, flows: [{ ...transfer, destinationId, version: 't1' }] },
          { ...payment.proofs, flows: [{ ...transfer, destinationId: checkedDestination, version: 'rt1' }] },
        );
        return get(owner);
      };
      const neutral = await withTransfer('loan');
      expect(neutral.status).toBe(200);
      expect(neutral.body.data).toMatchObject({
        before: { brl: '800.00', usd: '100.00' }, after: { brl: '800.00', usd: '100.00' },
        flows: [{ id: 'principal', sourceId: 'cash', destinationId: 'loan', amount: '50.00',
          currency: 'BRL', kind: 'transfer', date: '2026-01-27', version: 't1', referenceVersion: 'rt1' }],
      });
      expect(neutral.text).not.toContain(owner);
      for (const destination of [undefined, 'cash', 'broker', 'unknown']) {
        expect((await withTransfer(destination)).status, String(destination)).toBe(409);
      }
      expect((await withTransfer('loan', 'cash')).status).toBe(409);

      // Both legs and the separately booked fee must reconcile in native currency.
      const conversion = fixture(owner);
      for (const pair of [conversion.history, conversion.proofs]) {
        pair.after.sources.find(row => row.id === 'cash')!.amount = '468.00';
        pair.after.sources.find(row => row.id === 'broker')!.amount = '200.00';
      }
      const exchange = { ...cash, id: 'buy', kind: 'exchange', date: '2026-01-28', destinationId: 'broker',
        amount: '530.00', destinationAmount: '100.00', feeId: 'fee', version: 'x1' };
      const fee = { ...cash, id: 'fee', date: '2026-01-28', kind: 'spending', amount: '2.00', version: 'f1' };
      type Row = { version: string; [key: string]: unknown };
      const withExchange = (rows: Row[], checked: Row[] = rows.map(row => ({ ...row, version: 'r-' + row.version })),
        pair = conversion) => {
        configure({ ...pair.history, flows: rows }, { ...pair.proofs, flows: checked });
        return get(owner);
      };
      const converted = await withExchange([exchange, fee], [
        { ...cash, id: 'fee', date: '2026-01-28', kind: 'spending', amount: '2.00', version: 'rf' },
        { ...cash, id: 'buy', date: '2026-01-28', kind: 'exchange', destinationId: 'broker',
          amount: '530.00', destinationAmount: '100.00', feeId: 'fee', version: 'rx' },
      ]);
      expect(converted.status).toBe(200);
      expect(converted.body.data).toMatchObject({
        after: { brl: '268.00', usd: '200.00' },
        flows: [
          { id: 'buy', sourceId: 'cash', destinationId: 'broker', kind: 'exchange', amount: '530.00',
            destinationAmount: '100.00', feeId: 'fee', version: 'x1', referenceVersion: 'rx' },
          { id: 'fee', kind: 'spending', amount: '2.00', referenceVersion: 'rf' },
        ],
      });
      expect(converted.text).not.toContain(owner);
      for (const row of converted.body.data.flows) expect(row).not.toHaveProperty('owner');
      // An expense is not implicitly a fee just because its date and account match.
      expect((await withExchange([{ ...exchange, feeId: undefined }, fee])).status).toBe(200);
      for (const invalid of [
        { destinationId: undefined }, { destinationId: 'cash' }, { destinationAmount: undefined },
        { destinationAmount: '0.00' }, { destinationAmount: '-100.00' }, { destinationAmount: '100.001' },
        { destinationAmount: '99.99' }, { feeId: 'unknown' }, { feeId: 'buy' },
      ]) {
        expect((await withExchange([{ ...exchange, ...invalid }, fee])).status, JSON.stringify(invalid)).toBe(409);
      }
      for (const mismatch of [{ destinationAmount: '101.00' }, { feeId: undefined }]) {
        expect((await withExchange([exchange, fee], [
          { ...exchange, ...mismatch, version: 'rx' }, { ...fee, version: 'rf' },
        ])).status).toBe(409);
      }
      for (const invalid of [
        { date: '2026-01-27' }, { kind: 'earnings', amount: '-2.00' },
        { feeId: 'buy' }, { destinationAmount: '2.00' },
      ]) {
        expect((await withExchange([exchange, { ...fee, ...invalid }])).status, JSON.stringify(invalid)).toBe(409);
      }
      // Two purchases add up to the correct balances but cannot share one fee.
      const half = { ...exchange, amount: '265.00', destinationAmount: '50.00' };
      expect((await withExchange([half, { ...half, id: 'buy2', version: 'x2' }, fee])).status).toBe(409);
      for (const invalid of ['same currency', 'debt']) {
        const altered = structuredClone(conversion);
        for (const pair of [altered.history, altered.proofs]) {
          for (const side of [pair.before, pair.after]) {
            const broker = side.sources.find(row => row.id === 'broker')!;
            if (invalid === 'same currency') broker.currency = 'BRL';
            else {
              broker.kind = 'debt';
              broker.amount = side === pair.before ? '200.00' : '100.00';
            }
          }
        }
        expect((await withExchange([exchange, fee], undefined, altered)).status, invalid).toBe(409);
      }

      const sale = fixture(owner);
      for (const pair of [sale.history, sale.proofs]) {
        pair.after.sources.find(row => row.id === 'broker')!.amount = '80.00';
      }
      const sell = { ...exchange, sourceId: 'broker', destinationId: 'cash', currency: 'USD',
        amount: '20.00', destinationAmount: '100.00', feeId: undefined };
      const reverse = await withExchange([sell], undefined, sale);
      expect(reverse.status).toBe(200);
      expect(reverse.body.data.after).toMatchObject({ brl: '900.00', usd: '80.00' });
      configure({ ...sale.history, flows: [sell], after: { ...sale.history.after, ptax: null } },
        { ...sale.proofs, flows: [{ ...sell, version: 'checked-sale' }], after: { ...sale.proofs.after, ptax: null } });
      const unpriced = await get(owner);
      expect(unpriced.status).toBe(200);
      expect(unpriced.body.data.after).toMatchObject({ brl: '900.00', usd: '80.00', rate: null });
      expect(unpriced.body.data.flows[0]).toMatchObject({ amount: '20.00', destinationAmount: '100.00' });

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
