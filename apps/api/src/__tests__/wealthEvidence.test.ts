import { describe, expect, it } from 'vitest';
import { reconcileSources, reviewWealth, reviewReconciledWealth } from '../services/wealthReview.js';

const date = '2026-01-09';
const owner = 'demo';
const cash = { id: 'cash', owner, kind: 'asset', currency: 'BRL', amount: '100.00' };
const debt = { ...cash, kind: 'debt', id: 'debt', amount: '20' };
const proof = { date, version: 'document-1', sources: [cash, debt] };
function closing(asOf = date) {
  return {
    date: asOf, version: 'v1', liabilities: 'declared', ptax: null,
    sources: [debt, cash].map(item => ({ ...item, asOf, validThrough: asOf, missingCount: 0, version: '1' })),
  };
}

describe('native source evidence', () => {
  it('detects compensating discrepancies even when net worth is unchanged', () => {
    const input = closing();
    expect(reconcileSources(input, proof).nativeBalancesMatch).toBe(true);
    input.sources[0].amount = '30';
    input.sources[1].amount = '110';
    expect(reconcileSources(input, proof)).toMatchObject({
      nativeBalancesMatch: false, differences: ['debt', 'cash'],
    });
  });

  it('identifies missing and extra sources and rejects mismatched owners or dates', () => {
    const input = closing();
    expect(reconcileSources(input, { ...proof, sources: [cash, { ...debt, id: 'other' }] }).differences)
      .toEqual(['debt', 'other']);
    expect(() => reconcileSources(input, { ...proof, sources: [cash, cash] })).toThrow();
    expect(() => reconcileSources(input, { ...proof, sources: [{ ...cash, owner: 'other' }] })).toThrow();
    expect(() => reconcileSources(input, { ...proof, date: '2026-01-08' })).toThrow();
  });

  it('does not require PTAX for a domestic-only report and distinguishes negative equity', () => {
    const before = closing('2026-01-08');
    const after = closing();
    after.sources[0].amount = '130';
    expect(reviewWealth({ owner, before, after, currency: 'BRL' }).comparison).toMatchObject({
      status: 'complete', opening: '80.00', closing: '-30.00', change: '-110.00', fx: '0.00',
    });
    expect(reviewWealth({ owner, before, after, currency: 'USD' }).comparison.status).toBe('not_comparable');
  });
});

it('withholds the comparison when two discrepancies cancel each other', () => {
  const before = closing('2026-01-08');
  const after = closing();
  const previous = { ...proof, date: before.date };
  const input = { owner, currency: 'BRL', before, after };
  expect(reviewReconciledWealth(input, previous, proof).comparison).toMatchObject({
    status: 'complete', change: '0.00',
  });
  after.sources[0].amount = '30';
  after.sources[1].amount = '110';
  const rejected = reviewReconciledWealth(input, previous, proof);
  expect(rejected.comparison).toEqual({ status: 'not_comparable', reason: 'unreconciled' });
  expect(rejected.evidence.after.differences).toEqual(['debt', 'cash']);
  expect(rejected).not.toHaveProperty('after.total');
});

it('isolates future sources and unknown liabilities without treating them as zero', () => {
  const before = closing('2026-01-08');
  const after = closing();
  after.sources[0].asOf = after.sources[0].validThrough = '2026-01-10';
  const result = reviewWealth({ owner, before, after, currency: 'BRL' });
  expect(result.after.status).toBe('incomplete');
  expect(result.after.coverage[0].state).toBe('future');
  expect(result.after.knownAssets.BRL).toBe('100.00');
  expect(result.before.status).toBe('complete');
  expect(result.comparison.status).toBe('not_comparable');
});

it('retains the native figures if the exchange quote is unusable', () => {
  const before = closing('2026-01-08');
  const after = closing();
  for (const rate of ['0', '-5', 'NaN', '5,00']) {
    const invalid = { ...after, ptax: { date, version: '1', rate } };
    const result = reviewWealth({ owner, before, after: invalid, currency: 'USD' });
    expect(result.after).toMatchObject({ status: 'incomplete', missingFX: true, native: { BRL: '80.00' } });
    expect(result.after).not.toHaveProperty('total');
  }
});

it('marks a source without a validity policy as unverified', () => {
  const before = closing('2026-01-08');
  const after = closing();
  const sources = [after.sources[0], { ...after.sources[1], validThrough: null }];
  const review = reviewWealth({ owner, before, after: { ...after, sources }, currency: 'BRL' });
  expect(review.after.coverage[1].state).toBe('unverified');
  expect(review.after).not.toHaveProperty('total');
  expect(review.before.status).toBe('complete');
});

it('checks the closing exchange rate and date against independent evidence', () => {
  function usd(day: string, rate: string) {
    const line = { ...cash, currency: 'USD', amount: '120' };
    const ptax = { date: day, rate, version: 'bcb-1' };
    const input = { ...closing(day), liabilities: 'none', ptax,
      sources: [{ ...closing(day).sources[1], ...line }] };
    return { input, reference: { date: day, version: 'ref', sources: [line], ptax } };
  }
  const first = usd('2026-01-08', '5');
  const last = usd(date, '9');
  const input = { owner, currency: 'BRL', before: first.input, after: last.input };
  for (const ptax of [null, first.reference.ptax, { ...last.input.ptax, rate: '5' },
    { ...last.input.ptax, date: first.input.date }]) {
    const result = reviewReconciledWealth(input, first.reference, { ...last.reference, ptax });
    expect(result.comparison.status).toBe('not_comparable');
    expect(result.after).not.toHaveProperty('total');
    expect(result.after).toMatchObject({ native: { USD: '120.00' } });
  }
  expect(reviewReconciledWealth(input, first.reference, last.reference).comparison.status).toBe('complete');
});

it('preserves verified partial portfolio amounts without a total', () => {
  const previous = closing('2026-01-08');
  const line = { ...cash, kind: 'portfolio', amount: '120' };
  const after = { ...closing(), liabilities: 'none', sources: [{ ...closing().sources[1], ...line, missingCount: 2 }] };
  const result = reviewReconciledWealth({ owner, currency: 'BRL', before: previous, after },
    { ...proof, date: previous.date }, { ...proof, sources: [line] });
  expect(result.after).toMatchObject({ status: 'incomplete', missingCount: 2, native: { BRL: '120.00' } });
  expect(result.after).not.toHaveProperty('total');
  expect(result.comparison.status).toBe('not_comparable');
});
