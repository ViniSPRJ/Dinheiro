import { Prisma } from '@prisma/client';

// High-precision clone, never touching the global Prisma.Decimal config.
const D = Prisma.Decimal.clone({ precision: 60, toExpNeg: -40, toExpPos: 40 });

const plainDecimal = /^-?\d+(?:\.\d+)?$/;

function amount(value: string): Prisma.Decimal {
  if (typeof value !== "string" || value.length > 48 || !plainDecimal.test(value)) throw new Error('Invalid amount');
  const parsed = new D(value);
  if (!parsed.isFinite()) throw new Error('Invalid amount');
  return parsed;
}

function rate(value: string): Prisma.Decimal {
  const parsed = amount(value);
  if (!(parsed.gt(0) && parsed.isFinite())) throw new Error('Invalid PTAX rate');
  return parsed;
}

// PRD 2.0 section 2.2: the wealth explanation splits the exact change of a
// currency-converted net worth into balanceChange = (S1 - S0) * F1 (native
// moves valued at the closing rate) and fx = S0 * (F1 - F0) (the opening net
// position revalued between the two rates), plus a rounding residual, so the
// sum reproduces the displayed change in the display currency. The closing
// balance is never revalued for FX: only the opening net position S0 moves
// with the rate. All inputs are native net balances with sign; PTAX rates
// are BRL per USD, strictly positive. Pure function: no bank, no network,
// no global mutation.
export function explainFX(
  before: { BRL: string; USD: string },
  after: { BRL: string; USD: string },
  rate0: string,
  rate1: string,
  currency: 'BRL' | 'USD',
) {
  if (currency !== 'BRL' && currency !== 'USD') throw new Error('Invalid currency');
  const r0 = rate(rate0);
  const r1 = rate(rate1);
  const b = { BRL: amount(before.BRL), USD: amount(before.USD) };
  const a = { BRL: amount(after.BRL), USD: amount(after.USD) };

  const asDisplay = (x: { BRL: Prisma.Decimal; USD: Prisma.Decimal }, r: Prisma.Decimal) =>
    currency === 'BRL' ? x.BRL.plus(x.USD.mul(r)) : x.BRL.div(r).plus(x.USD);

  const opening = asDisplay(b, r0);
  const closing = asDisplay(a, r1);


  // Balance move: (S1 - S0) * F1 — native moves valued at the closing rate.
  const revalued = asDisplay(b, r1);
  const balanceEffect = closing.minus(revalued);
  // FX move: S0 * (F1 - F0) — the opening net position revalued.
  const fxEffect = revalued.minus(opening);

  const round = (x: Prisma.Decimal) => x.toDecimalPlaces(2, D.ROUND_HALF_UP);
  const roundedChange = round(closing).minus(round(opening));
  const roundedBalance = round(balanceEffect);
  const roundedFx = round(fxEffect);
  const rounding = roundedChange.minus(roundedBalance).minus(roundedFx);

  return {
    opening: round(opening).toFixed(2),
    closing: round(closing).toFixed(2),
    change: roundedChange.toFixed(2),
    balanceChange: roundedBalance.toFixed(2),
    fx: roundedFx.toFixed(2),
    rounding: rounding.toFixed(2),
  };
}
