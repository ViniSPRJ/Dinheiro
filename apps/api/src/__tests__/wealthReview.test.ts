import { describe, it, expect } from 'vitest';
import { reviewWealth } from '../services/wealthReview.js';

// Synthetic data only. Amounts follow the BRL/USD example in PRD 2.0, section 2.2.
const OWNER = 'synthetic-owner';
const D0 = '2026-06-30';
const D1 = '2026-07-31';

type Kind = 'asset' | 'debt' | 'portfolio';
type Currency = 'BRL' | 'USD';

function src(
  date: string,
  id: string,
  kind: Kind,
  currency: Currency | string,
  amount: unknown,
  extra: Record<string, unknown> = {},
) {
  return {
    id,
    owner: OWNER,
    kind,
    currency,
    amount,
    asOf: date,
    validThrough: date,
    version: `${id}@${date}`,
    missingCount: 0,
    ...extra,
  };
}

function closing(date: string, sources: unknown[], ptax: unknown = null, liabilities = 'declared') {
  return { date, version: `closing@${date}`, liabilities, sources, ptax };
}

function rate(date: string, value: string) {
  return { date, rate: value, version: `ptax@${date}` };
}

function prdBeforeSources() {
  return [
    src(D0, 'conta-brl', 'asset', 'BRL', '1000.00'),
    src(D0, 'conta-usd', 'asset', 'USD', '100.00'),
    src(D0, 'divida-brl', 'debt', 'BRL', '200.00'),
  ];
}

function prdAfterSources() {
  return [
    src(D1, 'conta-brl', 'asset', 'BRL', '1100.00'),
    src(D1, 'conta-usd', 'asset', 'USD', '100.00'),
    src(D1, 'divida-brl', 'debt', 'BRL', '200.00'),
  ];
}

// PRD: net BRL 800 -> 900, USD 100 -> 100, PTAX 5.00 -> 5.20.
// Totals in BRL: 1300.00 -> 1420.00. Totals in USD: 260.00 -> 273.08.
function prdInput(currency: Currency = 'BRL') {
  return {
    owner: OWNER,
    currency,
    before: closing(D0, prdBeforeSources(), rate(D0, '5.00')),
    after: closing(D1, prdAfterSources(), rate(D1, '5.20')),
  };
}

describe('reviewWealth: PRD BRL/USD example', () => {
  it('builds native subtotals and BRL totals for both closings', () => {
    const out = reviewWealth(prdInput('BRL'));

    expect(out.before).toMatchObject({
      status: 'complete',
      native: { BRL: '800.00', USD: '100.00' },
      missingCount: 0,
      total: '1300.00',
    });
    expect(out.after).toMatchObject({
      status: 'complete',
      native: { BRL: '900.00', USD: '100.00' },
      missingCount: 0,
      total: '1420.00',
    });
  });

  it('splits the BRL change into balance change and FX with no rounding residue', () => {
    const out = reviewWealth(prdInput('BRL'));

    // 100 balance (150 in - 50 out, as in the PRD) + 20 FX on USD 100 (5.00 -> 5.20).
    expect(out.comparison).toMatchObject({
      status: 'complete',
      opening: '1300.00',
      closing: '1420.00',
      change: '120.00',
      balanceChange: '100.00',
      fx: '20.00',
      rounding: '0.00',
    });
  });

  it('converts the same closings to USD with the PRD convention', () => {
    const out = reviewWealth(prdInput('USD'));

    expect(out.before).toMatchObject({ status: 'complete', total: '260.00' });
    expect(out.after).toMatchObject({ status: 'complete', total: '273.08' });
    // balance = 100 / 5.20 = 19.23; fx = 800 * (1/5.20 - 1/5.00) = -6.15.
    expect(out.comparison).toMatchObject({
      status: 'complete',
      opening: '260.00',
      closing: '273.08',
      change: '13.08',
      balanceChange: '19.23',
      fx: '-6.15',
      rounding: '0.00',
    });
  });

  it('puts a constant USD balance entirely into FX when PTAX moves from 5.00 to 5.50', () => {
    const out = reviewWealth({
      owner: OWNER,
      currency: 'BRL',
      before: closing(D0, [src(D0, 'conta-usd', 'asset', 'USD', '200.00')], rate(D0, '5.00'), 'none'),
      after: closing(D1, [src(D1, 'conta-usd', 'asset', 'USD', '200.00')], rate(D1, '5.50'), 'none'),
    });

    expect(out.comparison).toMatchObject({
      status: 'complete',
      opening: '1000.00',
      closing: '1100.00',
      change: '100.00',
      balanceChange: '0.00',
      fx: '100.00',
      rounding: '0.00',
    });
  });

  it('compares a single BRL currency without PTAX, with liabilities none', () => {
    const out = reviewWealth({
      owner: OWNER,
      currency: 'BRL',
      before: closing(D0, [src(D0, 'conta-brl', 'asset', 'BRL', '1000.00')], null, 'none'),
      after: closing(D1, [src(D1, 'conta-brl', 'asset', 'BRL', '1100.00')], null, 'none'),
    });

    expect(out.before).toMatchObject({ status: 'complete', total: '1000.00' });
    expect(out.after).toMatchObject({ status: 'complete', total: '1100.00' });
    expect(out.comparison).toMatchObject({
      status: 'complete',
      opening: '1000.00',
      closing: '1100.00',
      change: '100.00',
      balanceChange: '100.00',
      fx: '0.00',
      rounding: '0.00',
    });
  });

  it('accepts a leap-day closing on 2028-02-29', () => {
    const out = reviewWealth({
      owner: OWNER,
      currency: 'BRL',
      before: closing('2028-02-29', [src('2028-02-29', 'conta-brl', 'asset', 'BRL', '1000.00')], null, 'none'),
      after: closing('2028-03-31', [src('2028-03-31', 'conta-brl', 'asset', 'BRL', '1100.00')], null, 'none'),
    });

    expect(out.comparison).toMatchObject({ status: 'complete', change: '100.00' });
  });
});

describe('reviewWealth: blocks and partial closings', () => {
  it('keeps native subtotals and hides the total when the after PTAX is missing', () => {
    const out = reviewWealth({
      ...prdInput('BRL'),
      after: closing(D1, prdAfterSources(), null),
    });

    expect(out.after).toMatchObject({ status: 'incomplete', native: { BRL: '900.00', USD: '100.00' } });
    expect(out.after.total).toBeUndefined();
    expect(out.comparison).toMatchObject({ status: 'not_comparable' });
    expect(out.comparison).toHaveProperty('reason', expect.any(String));
  });

  it('treats a PTAX dated differently from the closing as missing for mixed currencies', () => {
    const out = reviewWealth({
      ...prdInput('BRL'),
      before: closing(D0, prdBeforeSources(), rate('2026-06-29', '5.00')),
    });

    expect(out.before).toMatchObject({ status: 'incomplete', native: { BRL: '800.00', USD: '100.00' } });
    expect(out.before.total).toBeUndefined();
    expect(out.comparison).toMatchObject({ status: 'not_comparable' });
  });

  it('blocks comparison when a source is past its validThrough date', () => {
    const out = reviewWealth({
      ...prdInput('BRL'),
      after: closing(D1, [
        src(D1, 'conta-brl', 'asset', 'BRL', '1100.00'),
        src(D1, 'conta-usd', 'asset', 'USD', '100.00', { asOf: '2026-07-29', validThrough: '2026-07-30' }),
        src(D1, 'divida-brl', 'debt', 'BRL', '200.00'),
      ], rate(D1, '5.20')),
    });

    expect(out.comparison).toMatchObject({ status: 'not_comparable' });
    expect(out.comparison).toHaveProperty('reason', expect.any(String));
  });

  it('accepts a source whose validThrough equals the closing date', () => {
    // Assumes validThrough is inclusive.
    const out = reviewWealth({
      ...prdInput('BRL'),
      after: closing(D1, [
        src(D1, 'conta-brl', 'asset', 'BRL', '1100.00', { validThrough: D1 }),
        src(D1, 'conta-usd', 'asset', 'USD', '100.00', { validThrough: D1 }),
        src(D1, 'divida-brl', 'debt', 'BRL', '200.00', { validThrough: D1 }),
      ], rate(D1, '5.20')),
    });

    expect(out.comparison).toMatchObject({ status: 'complete', change: '120.00' });
  });

  it('shows a known subtotal and two missing prices as partial (M1)', () => {
    const out = reviewWealth({
      owner: OWNER,
      currency: 'BRL',
      before: closing(D0, [
        src(D0, 'carteira-brl', 'portfolio', 'BRL', '120.00', { missingCount: 2 }),
      ], null),
      after: closing(D1, [src(D1, 'conta-brl', 'asset', 'BRL', '1000.00')], null),
    });

    expect(out.before).toMatchObject({ status: 'incomplete', missingCount: 2, native: { BRL: '120.00' } });
    expect(out.before.total).toBeUndefined();
    expect(out.comparison).toMatchObject({ status: 'not_comparable' });
  });

  it('blocks comparison when the after closing is partial (M1) and keeps its subtotals', () => {
    const out = reviewWealth({
      ...prdInput('BRL'),
      after: closing(D1, [
        src(D1, 'conta-brl', 'asset', 'BRL', '1100.00'),
        src(D1, 'conta-usd', 'asset', 'USD', '100.00', { missingCount: 2 }),
        src(D1, 'divida-brl', 'debt', 'BRL', '200.00'),
      ], rate(D1, '5.20')),
    });

    expect(out.after).toMatchObject({ status: 'incomplete', missingCount: 2, native: { BRL: '900.00', USD: '100.00' } });
    expect(out.after.total).toBeUndefined();
    expect(out.comparison).toMatchObject({ status: 'not_comparable' });
  });

  it('marks a closing with unknown liabilities as incomplete and blocks comparison', () => {
    const out = reviewWealth({
      ...prdInput('BRL'),
      after: closing(D1, prdAfterSources(), rate(D1, '5.20'), 'unknown'),
    });

    expect(out.after).toMatchObject({ status: 'incomplete', native: { BRL: '900.00', USD: '100.00' }, knownAssets: { BRL: '1100.00', USD: '100.00' } });
    expect(out.after.total).toBeUndefined();
    expect(out.comparison).toMatchObject({ status: 'not_comparable' });
  });

  it('blocks comparison on a perimeter change and keeps each closing total', () => {
    const out = reviewWealth({
      ...prdInput('BRL'),
      after: closing(D1, [
        src(D1, 'conta-brl', 'asset', 'BRL', '1100.00'),
        src(D1, 'conta-usd', 'asset', 'USD', '100.00'),
        src(D1, 'divida-brl', 'debt', 'BRL', '200.00'),
        src(D1, 'conta-nova', 'asset', 'BRL', '50.00'),
      ], rate(D1, '5.20')),
    });

    expect(out.before).toMatchObject({ status: 'complete', total: '1300.00' });
    // BRL net 1100 + 50 - 200 = 950; USD 100 * 5.20 = 520; total 1470.00.
    expect(out.after).toMatchObject({
      status: 'complete',
      native: { BRL: '950.00', USD: '100.00' },
      total: '1470.00',
    });
    expect(out.comparison).toMatchObject({ status: 'not_comparable' });
    expect(out.comparison).toHaveProperty('reason', expect.any(String));
  });
});

describe('reviewWealth: invalid input throws', () => {
  it.each([null, undefined, 'texto', 42])('rejects a non-object input (%s)', (value) => {
    expect(() => reviewWealth(value)).toThrow();
  });

  it.each(['', undefined])('rejects a missing or empty owner (%s)', (owner) => {
    expect(() => reviewWealth({ ...prdInput(), owner })).toThrow();
  });

  it.each(['EUR', 'brl', 'usd', ''])('rejects top-level currency %s', (currency) => {
    expect(() => reviewWealth({ ...prdInput(), currency })).toThrow();
  });

  it.each(['EUR', 'usd', ''])('rejects source currency %s', (currency) => {
    expect(() =>
      reviewWealth({
        ...prdInput(),
        before: closing(D0, [src(D0, 'conta-usd', 'asset', currency, '100.00')], rate(D0, '5.00')),
      }),
    ).toThrow();
  });

  it('rejects a source owned by another owner', () => {
    expect(() =>
      reviewWealth({
        ...prdInput(),
        before: closing(D0, [src(D0, 'conta-brl', 'asset', 'BRL', '1000.00', { owner: 'other-owner' })]),
      }),
    ).toThrow();
  });

  it('rejects a duplicate source id inside one closing', () => {
    expect(() =>
      reviewWealth({
        ...prdInput(),
        before: closing(D0, [
          src(D0, 'conta-brl', 'asset', 'BRL', '1000.00'),
          src(D0, 'conta-brl', 'asset', 'BRL', '50.00'),
        ]),
      }),
    ).toThrow();
  });

  it('rejects a debt when liabilities are declared as none', () => {
    expect(() =>
      reviewWealth({
        ...prdInput(),
        before: closing(D0, prdBeforeSources(), rate(D0, '5.00'), 'none'),
      }),
    ).toThrow();
  });

  it.each(['maybe', ''])('rejects an unknown liabilities value (%s)', (liabilities) => {
    expect(() =>
      reviewWealth({
        ...prdInput(),
        before: closing(D0, prdBeforeSources(), rate(D0, '5.00'), liabilities),
      }),
    ).toThrow();
  });

  it.each(['2026-02-30', '2027-02-29', '2026-13-01', '2026-6-15', '2026-06-30T00:00:00Z'])(
    'rejects an impossible or malformed closing date (%s)',
    (date) => {
      expect(() =>
        reviewWealth({
          owner: OWNER,
          currency: 'BRL',
          before: closing(date, [src(date, 'conta-brl', 'asset', 'BRL', '1000.00')], null, 'none'),
          after: closing(D1, [src(D1, 'conta-brl', 'asset', 'BRL', '1100.00')], null, 'none'),
        }),
      ).toThrow();
    },
  );

  it('rejects an impossible source asOf date', () => {
    expect(() =>
      reviewWealth({
        ...prdInput(),
        before: closing(D0, [src(D0, 'conta-brl', 'asset', 'BRL', '1000.00', { asOf: '2026-02-30' })]),
      }),
    ).toThrow();
  });

  it('rejects closing dates in reverse order', () => {
    expect(() =>
      reviewWealth({
        owner: OWNER,
        currency: 'BRL',
        before: closing(D1, [src(D1, 'conta-brl', 'asset', 'BRL', '1000.00')], null, 'none'),
        after: closing(D0, [src(D0, 'conta-brl', 'asset', 'BRL', '1100.00')], null, 'none'),
      }),
    ).toThrow();
  });

  it.each(['1,00', 'abc', '', 100])('rejects an invalid amount (%s)', (amount) => {
    expect(() =>
      reviewWealth({
        ...prdInput(),
        before: closing(D0, [src(D0, 'conta-brl', 'asset', 'BRL', amount)]),
      }),
    ).toThrow();
  });

  it('rejects a missing after closing', () => {
    expect(() => reviewWealth({ owner: OWNER, currency: 'BRL', before: closing(D0, prdBeforeSources()) })).toThrow();
  });
});

describe('reviewWealth: same source across closings', () => {
  it('does not treat a source id repeated in before and after as a duplicate', () => {
    // The PRD example already repeats conta-brl, conta-usd and divida-brl in both closings.
    expect(() => reviewWealth(prdInput('BRL'))).not.toThrow();
  });
});

it('never creates FX movement from two rates for a single publication', () => {
  const friday = '2026-01-30';
  const sunday = '2026-02-01';
  const side = (date: string, value: string) =>
    closing(date, [src(date, 'usd', 'asset', 'USD', '100.00')], rate(friday, value), 'none');
  const input = { owner: OWNER, currency: 'BRL', before: side(friday, '5.00'), after: side(sunday, '5') };
  expect(reviewWealth(input).comparison).toMatchObject({ status: 'complete', change: '0.00' });
  expect(reviewWealth({ ...input, after: side(sunday, '5.10') }).comparison.status).toBe('not_comparable');
});
