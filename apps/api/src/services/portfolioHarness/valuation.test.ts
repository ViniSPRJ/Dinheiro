import { describe, expect, it } from 'vitest';
import { compare, valuePortfolio, type Snapshot } from './valuation.js';

const time = '2026-12-09T16:00:00.000Z';
const quote = (value: string, availableAt = time) =>
  ({ value, availableAt, observedAt: time, source: 'synthetic' });
const snapshot = (fx?: ReturnType<typeof quote>): Snapshot => ({
  asOf: time,
  currency: 'BRL',
  lines: [
    { id: 'local', kind: 'STOCK', quantity: '10', currency: 'BRL', price: quote('100') },
    { id: 'foreign', kind: 'INTERNATIONAL', quantity: '10', currency: 'USD', price: quote('20'), fx },
    { id: 'cash', kind: 'CASH', quantity: '1', currency: 'BRL', price: quote('1000') },
  ],
});

describe('portfolio valuation', () => {
  it('keeps FX revaluation separate from position changes', () => {
    const before = snapshot(quote('5'));
    const after = snapshot(quote('5.5'));
    const report = valuePortfolio(after);
    expect(report).toMatchObject({ status: 'complete', total: '3100.00', maxWeight: '35.4839' });
    expect(compare(after, before)).toEqual({ kind: 'fx_only', change: '100.00' });
    expect(compare({ ...after, lines: after.lines.map(line =>
      line.id === 'foreign' ? { ...line, quantity: '11' } : line) }, before)).toEqual({ kind: 'not_comparable' });
  });

  it('does not use a later publication in a replay or renormalize partial data', () => {
    for (const fx of [undefined, quote('5.5', '2026-12-09T21:30:00.000Z')]) {
      expect(valuePortfolio(snapshot(fx))).toEqual({
        status: 'incomplete', currency: 'BRL', knownSubtotal: '2000.00', missingCount: 1,
      });
    }
  });

  it('does not present an empty or malformed portfolio as complete', () => {
    expect(valuePortfolio({ ...snapshot(), lines: [] }).status).toBe('incomplete');
    const invalid = snapshot(quote('NaN'));
    expect(valuePortfolio(invalid).status).toBe('incomplete');
  });
});
