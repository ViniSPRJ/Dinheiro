import { Prisma } from '@prisma/client';

const Decimal = Prisma.Decimal;
type DecimalValue = InstanceType<typeof Decimal>;
export type Quote = { value: string; observedAt: string; availableAt: string; source: string };
export type Line = { id: string; kind: string; quantity: string; currency: string; price?: Quote; fx?: Quote };
export type Snapshot = { asOf: string; currency: string; lines: Line[] };
export type Valuation =
  | { status: 'incomplete'; currency: string; knownSubtotal: string; missingCount: number }
  | { status: 'complete'; currency: string; total: string; maxWeight: string; allocation: { kind: string; pct: string }[] };
export type Comparison = { kind: 'fx_only' | 'unchanged'; change: string } | { kind: 'not_comparable' };

function amount(value: string): DecimalValue | undefined {
  if (!/^\d{1,20}(\.\d{1,12})?$/.test(value)) return;
  const result = new Decimal(value);
  return result.gt(0) ? result : undefined;
}

function usable(q: Quote | undefined, cutoff: number): DecimalValue | undefined {
  if (!q || !q.source) return;
  const observed = Date.parse(q.observedAt);
  const available = Date.parse(q.availableAt);
  if (!(observed <= available && available <= cutoff)) return;
  return amount(q.value);
}

function marked(snapshot: Snapshot, line: Line) {
  const cutoff = Date.parse(snapshot.asOf);
  const quantity = amount(line.quantity);
  const price = usable(line.price, cutoff);
  const fx = line.currency === snapshot.currency ? new Decimal(1) : usable(line.fx, cutoff);
  if (!quantity || !price || !fx) return;
  return { quantity, price, fx, value: quantity.mul(price).mul(fx) };
}

export function valuePortfolio(snapshot: Snapshot): Valuation {
  const byKind = new Map<string, DecimalValue>();
  let total = new Decimal(0);
  let max = new Decimal(0);
  let missingCount = 0;
  const seen = new Set<string>();
  for (const line of snapshot.lines) {
    const row = seen.has(line.id) ? undefined : marked(snapshot, line);
    seen.add(line.id);
    if (!row) { missingCount++; continue; }
    total = total.add(row.value);
    max = Decimal.max(max, row.value);
    byKind.set(line.kind, (byKind.get(line.kind) ?? new Decimal(0)).add(row.value));
  }
  const { currency } = snapshot;
  if (missingCount || total.isZero()) return { status: 'incomplete', currency, knownSubtotal: total.toFixed(2), missingCount };
  const weight = (value: DecimalValue) => value.div(total).mul(100).toFixed(4);
  return {
    status: 'complete', currency, total: total.toFixed(2), maxWeight: weight(max),
    allocation: [...byKind].sort(([a], [b]) => a.localeCompare(b)).map(([kind, value]) => ({ kind, pct: weight(value) })),
  };
}

export function compare(current: Snapshot, previous?: Snapshot): Comparison {
  if (!previous || current.currency !== previous.currency || current.lines.length !== previous.lines.length ||
      valuePortfolio(current).status !== 'complete' || valuePortfolio(previous).status !== 'complete') return { kind: 'not_comparable' };
  const prior = new Map(previous.lines.map(line => [line.id, line]));
  let change = new Decimal(0);
  let moved = false;
  for (const line of current.lines) {
    const oldLine = prior.get(line.id);
    if (!oldLine || oldLine.currency !== line.currency || oldLine.kind !== line.kind) return { kind: 'not_comparable' };
    const old = marked(previous, oldLine);
    const next = marked(current, line);
    if (!old || !next || !next.quantity.eq(old.quantity) || !next.price.eq(old.price)) return { kind: 'not_comparable' };
    moved ||= !next.fx.eq(old.fx);
    change = change.add(next.value.minus(old.value));
  }
  return { kind: moved ? 'fx_only' : 'unchanged', change: change.toFixed(2) };
}
