import { describe, expect, it } from 'vitest';
import { Prisma } from '@prisma/client';
import { explainFX } from '../services/wealthFX.js';

describe('wealth FX explanation', () => {
  it('explains a BRL month with balance and FX moves', () => {
    expect(explainFX({ BRL: '100.00', USD: '20.00' }, { BRL: '110.00', USD: '22.00' }, '5', '5.5', 'BRL'))
      .toEqual({ opening: '200.00', closing: '231.00', change: '31.00', balanceChange: '21.00', fx: '10.00', rounding: '0.00' });
  });

  it('explains the same month viewed in USD', () => {
    expect(explainFX({ BRL: '100.00', USD: '20.00' }, { BRL: '110.00', USD: '22.00' }, '5', '5.5', 'USD'))
      .toEqual({ opening: '40.00', closing: '42.00', change: '2.00', balanceChange: '3.82', fx: '-1.82', rounding: '0.00' });
  });

  it('explains FX-only months without inventing a balance move', () => {
    expect(explainFX({ BRL: '0.00', USD: '20.00' }, { BRL: '0.00', USD: '20.00' }, '5', '5.5', 'BRL'))
      .toEqual({ opening: '100.00', closing: '110.00', change: '10.00', balanceChange: '0.00', fx: '10.00', rounding: '0.00' });
  });

  it('handles negative native balances with sign', () => {
    expect(explainFX({ BRL: '-50.00', USD: '10.00' }, { BRL: '-40.00', USD: '12.00' }, '5', '5.2', 'BRL'))
      .toEqual({ opening: '0.00', closing: '22.40', change: '22.40', balanceChange: '20.40', fx: '2.00', rounding: '0.00' });
  });

  it('follows the PRD 2.2 example in USD display', () => {
    // Líquido BRL 800, USD 100 -> BRL 900, USD 100, PTAX 5 -> 5.2:
    // balanceChange = (S1 - S0) * F1 = 100 / 5.2 = 19.23 e
    // fx = S0 * (F1 - F0) = 800 * (1/5.2 - 1/5) = -6.15.
    expect(explainFX({ BRL: '800.00', USD: '100.00' }, { BRL: '900.00', USD: '100.00' }, '5', '5.2', 'USD'))
      .toEqual({ opening: '260.00', closing: '273.08', change: '13.08', balanceChange: '19.23', fx: '-6.15', rounding: '0.00' });
  });

  it('keeps the decomposition closed with a rounding residual', () => {
    // balanceEffect 0.005 and fxEffect 0.005 each round up, so the residual
    // absorbs the double rounding: 0.01 - 0.01 - 0.01 = -0.01.
    expect(explainFX({ BRL: '0.00', USD: '1.00' }, { BRL: '0.005', USD: '1.00' }, '5', '5.005', 'BRL'))
      .toEqual({ opening: '5.00', closing: '5.01', change: '0.01', balanceChange: '0.01', fx: '0.01', rounding: '-0.01' });
  });

  it('keeps high precision for large native values', () => {
    const big = '10000000000000000000000000000000.00';
    expect(explainFX({ BRL: big, USD: '0.00' }, { BRL: big, USD: '0.00' }, '3', '3', 'BRL'))
      .toEqual({ opening: big, closing: big, change: '0.00', balanceChange: '0.00', fx: '0.00', rounding: '0.00' });
  });

  it('rejects invalid rates, amounts and currency without touching globals', () => {
    for (const bad of ['0', '-5', 'abc', 'NaN']) {
      expect(() => explainFX({ BRL: '0.00', USD: '0.00' }, { BRL: '0.00', USD: '0.00' }, bad, '5', 'BRL')).toThrow();
    }
    for (const bad of ['1e5', '', '12..3', 'NaN']) {
      expect(() => explainFX({ BRL: bad, USD: '0.00' }, { BRL: '0.00', USD: '0.00' }, '5', '5', 'BRL')).toThrow();
    }
    expect(() => explainFX({ BRL: '0.00', USD: '0.00' }, { BRL: '0.00', USD: '0.00' }, '5', '5', 'EUR' as never)).toThrow();
    // Cloned Decimal keeps default precision untouched for other callers.
    expect(new Prisma.Decimal('1.005').toFixed(2)).toBe('1.01');
  });
});

it('includes the cent between displayed balances in the rounding adjustment', () => {
  const balance = { BRL: '0', USD: '0.01' };
  expect(explainFX(balance, balance, '5.49', '5.50', 'BRL')).toEqual({
    opening: '0.05', closing: '0.06', change: '0.01', balanceChange: '0.00', fx: '0.00', rounding: '0.01',
  });
});
