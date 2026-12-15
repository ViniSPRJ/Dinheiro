import { Prisma } from '@prisma/client';
import { z } from 'zod';
import { ptaxCalendar } from './ptaxCalendar.js';
import { explainFX } from './wealthFX.js';

const Decimal = Prisma.Decimal.clone({ precision: 60 });
const key = z.string().min(1).max(128).regex(/^[A-Za-z0-9_@.:-]+$/);
const currency = z.enum(['BRL', 'USD']);
const day = z.string().regex(/^\d{4}-\d{2}-\d{2}$/).refine(value =>
  value >= '1994-07-01' && Number.isFinite(Date.parse(value))
  && new Date(value).toISOString().slice(0, 10) === value);
const source = z.object({
  id: key, owner: key, version: key,
  kind: z.enum(['asset', 'debt', 'portfolio']),
  currency,
  // Non-negative known balance. Debts are subtracted exactly once.
  amount: z.string().regex(/^(0|[1-9]\d{0,12})(\.\d{1,2})?$/),
  asOf: day, validThrough: day.nullish(),
  missingCount: z.number().int().min(0).max(1_000_000),
}).strict();
const quote = z.object({
    date: day, version: key,
    rate: z.string().regex(/^(0|[1-9]\d{0,5})(\.\d{1,8})?$/)
      .refine(value => /[1-9]/.test(value)),
  }).strict();
const snapshot = z.object({
  date: day, version: key, liabilities: z.enum(['declared', 'none', 'unknown']),
  sources: z.array(source).min(1).max(10_000),
  ptax: quote.nullable().catch(null),
}).strict();
const schema = z.object({ owner: key, currency, before: snapshot, after: snapshot }).strict();
type Snapshot = z.infer<typeof snapshot>;
type Currency = z.infer<typeof currency>;

function close(input: Snapshot, owner: string, display: Currency) {
  const ids = new Set<string>();
  const balances = { BRL: new Decimal(0), USD: new Decimal(0) };
  const assets = { BRL: new Decimal(0), USD: new Decimal(0) };
  let missingCount = 0;
  let hasDebt = false;
  let needsFX = false;
  const coverage = input.sources.map(row => {
    if (ids.has(row.id) || row.owner !== owner || (row.validThrough && row.asOf > row.validThrough)) {
      throw new Error('Invalid source identity or validity');
    }
    ids.add(row.id);
    hasDebt ||= row.kind === 'debt';
    needsFX ||= row.currency !== display;
    const state = row.asOf > input.date ? 'future' : !row.validThrough ? 'unverified'
      : row.validThrough < input.date ? 'expired'
      : row.missingCount > 0 ? 'partial' : 'valid';
    missingCount += row.missingCount;
    // A partial portfolio carries its known subtotal. Never include stale or future amounts.
    if (state === 'valid' || state === 'partial') {
      const value = new Decimal(row.amount);
      if (row.kind !== 'debt') assets[row.currency] = assets[row.currency].plus(value);
      balances[row.currency] = balances[row.currency].plus(row.kind === 'debt' ? value.neg() : value);
    }
    return { ...row, state };
  });
  if (hasDebt && input.liabilities === 'none') throw new Error('Contradictory liabilities');
  const liabilitiesKnown = input.liabilities === 'none' || (input.liabilities === 'declared' && hasDebt);
  const ptax = input.ptax?.date === ptaxCalendar(input.date).expected ? input.ptax : null;
  const native = { BRL: balances.BRL.toFixed(2), USD: balances.USD.toFixed(2) };
  const details = {
    date: input.date, version: input.version, currency: display, native,
    knownAssets: { BRL: assets.BRL.toFixed(2), USD: assets.USD.toFixed(2) },
    coverage, missingCount, liabilities: input.liabilities, ptax,
    missingFX: needsFX && !ptax, missingLiabilities: !liabilitiesKnown,
  };
  if (details.missingFX || details.missingLiabilities || coverage.some(row => row.state !== 'valid')) {
    return { ...details, status: 'incomplete' as const };
  }
  // With only the display currency, no exchange factor participates in the valuation.
  const total = !needsFX ? native[display] : display === 'BRL'
    ? balances.BRL.plus(balances.USD.times(ptax!.rate)).toFixed(2)
    : balances.USD.plus(balances.BRL.div(ptax!.rate)).toFixed(2);
  return { ...details, status: 'complete' as const, total };
}

function sameUniverse(a: Snapshot, b: Snapshot) {
  const index = new Map(a.sources.map(row => [row.id, row]));
  return a.sources.length === b.sources.length && b.sources.every(row => {
    const prior = index.get(row.id);
    return prior?.kind === row.kind && prior.currency === row.currency;
  });
}

// One publication can anchor several closing dates, but cannot have two rates.
function conflictingPublication(before: Snapshot, after: Snapshot) {
  return !!(before.ptax && after.ptax &&
    before.ptax.date === after.ptax.date &&
    before.ptax.date === ptaxCalendar(before.date).expected &&
    after.ptax.date === ptaxCalendar(after.date).expected &&
    !new Decimal(before.ptax.rate).eq(after.ptax.rate));
}

// Pure contract for already scoped, normalized snapshots. No persistence or inference.
export function reviewWealth(input: unknown) {
  const parsed = schema.safeParse(input);
  if (!parsed.success) throw new Error('Invalid wealth review');
  const data = parsed.data;
  if (data.before.date >= data.after.date) throw new Error('Invalid closing dates');
  const conflicting = conflictingPublication(data.before, data.after);
  const before = close(conflicting ? { ...data.before, ptax: null } : data.before, data.owner, data.currency);
  const after = close(conflicting ? { ...data.after, ptax: null } : data.after, data.owner, data.currency);
  const reason = before.status !== 'complete' || after.status !== 'complete'
    ? 'incomplete' : !sameUniverse(data.before, data.after) ? 'universe_changed' : null;
  if (reason) return { before, after, comparison: { status: 'not_comparable' as const, reason } };

  const breakdown = explainFX(before.native, after.native,
    before.ptax?.rate ?? '1', after.ptax?.rate ?? '1', data.currency);
  return { before, after, comparison: { status: 'complete' as const, ...breakdown } };
}

// Independent evidence is never inferred from the closing total. Compare each
// source in its native currency, including the scope and sign convention.
export function reconcileSources(closing: unknown, reference: unknown, currency: Currency = 'BRL') {
  const row = source.pick({ id: true, owner: true, kind: true, currency: true, amount: true });
  const evidence = z.object({
    date: day, version: key, ptax: quote.nullish().catch(null), sources: z.array(row).min(1).max(10_000),
  }).strict();
  const original = snapshot.safeParse(closing);
  const independent = evidence.safeParse(reference);
  if (!original.success || !independent.success || original.data.date !== independent.data.date) {
    throw new Error('Invalid reconciliation evidence');
  }
  const input = original.data;
  const owner = input.sources[0].owner;
  const byID = new Map(independent.data.sources.map(item => [item.id, item]));
  if (byID.size !== independent.data.sources.length || independent.data.sources.some(item => item.owner !== owner)) {
    throw new Error('Invalid evidence scope');
  }
  const review = close(input, owner, currency);
  const fx = independent.data.ptax;
  const needsFX = input.sources.some(item => item.currency !== currency);
  const fxMatches = !needsFX || !!(fx && review.ptax && fx.date === review.ptax.date
    && new Decimal(fx.rate).eq(review.ptax.rate));
  const differences: string[] = [];
  for (const item of review.coverage) {
    const ref = byID.get(item.id);
    byID.delete(item.id);
    if (!ref || ref.kind !== item.kind || ref.currency !== item.currency ||
        (item.state !== 'valid' && item.state !== 'partial') || !new Decimal(item.amount).eq(ref.amount)) {
      differences.push(item.id);
    }
  }
  differences.push(...byID.keys());
  return {
    date: input.date, version: input.version, referenceVersion: independent.data.version,
    differences, fxMatches, nativeBalancesMatch: !review.missingLiabilities && differences.length === 0,
  };
}

// Use this entry point when testing an independent pair of statements. A
// matching net amount alone is insufficient to publish either conclusion.
export function reviewReconciledWealth(input: unknown, openingProof: unknown, closingProof: unknown) {
  const parsed = schema.safeParse(input);
  if (!parsed.success) throw new Error('Invalid wealth review');
  const review = reviewWealth(parsed.data);
  const before = reconcileSources(parsed.data.before, openingProof, parsed.data.currency);
  const after = reconcileSources(parsed.data.after, closingProof, parsed.data.currency);
  const evidence = { before, after };
  if (!before.nativeBalancesMatch || !after.nativeBalancesMatch || !before.fxMatches || !after.fxMatches) {
    const confirmed = (result: typeof review.before, proof: typeof before) => {
      if (!proof.nativeBalancesMatch) return { date: result.date, status: 'unreconciled' as const };
      if (proof.fxMatches) return result;
      return { date: result.date, status: 'unreconciled' as const, native: result.native,
        knownAssets: result.knownAssets, missingCount: result.missingCount };
    };
    return { evidence, before: confirmed(review.before, before), after: confirmed(review.after, after),
      comparison: { status: 'not_comparable' as const, reason: 'unreconciled' } };
  }
  return { evidence, ...review };
}

const flows = z.array(z.object({
  id: key, sourceId: key, destinationId: key.optional(), owner: key, date: day, currency, version: key,
  kind: z.enum(['inflow', 'earnings', 'spending', 'transfer', 'exchange']),
  destinationAmount: z.string().regex(/^(0|[1-9]\d{0,12})\.\d{2}$/).optional(),
  feeId: key.optional(),
  amount: z.string().regex(/^-?(0|[1-9]\d{0,12})\.\d{2}$/),
}).strict()).max(10000).optional();

type Flows = z.infer<typeof flows>;

function checkedFlows(owner: string, before: Snapshot, after: Snapshot, rows: Flows, proofs: Flows) {
  if (!rows && !proofs) return null;
  if (!rows || !proofs || rows.length !== proofs.length) throw new Error('Incomplete flow references');
  const refs = new Map(proofs.map(row => [row.id, row]));
  if (refs.size !== proofs.length) throw new Error('Repeated reference');
  const sources = new Map(before.sources.map(row => [row.id, row]));
  const net = new Map<string, Prisma.Decimal>();
  const byId = new Map(rows.map(row => [row.id, row]));
  const claimedFees = new Set<string>();
  const result = rows.map(({ id, sourceId, destinationId, destinationAmount, feeId,
    date, currency, kind, amount, version, owner: user }) => {
    const ref = refs.get(id);
    const value = new Decimal(amount);
    if (!ref || ref.version === version || ref.owner !== owner || user !== owner ||
        ref.destinationId !== destinationId || ref.destinationAmount !== destinationAmount || ref.feeId !== feeId ||
        (kind === 'transfer' || kind === 'exchange') !== (destinationId !== undefined) ||
        (kind === 'exchange') !== (destinationAmount !== undefined) ||
        ref.sourceId !== sourceId || ref.date !== date || ref.currency !== currency ||
        ref.kind !== kind || ref.amount !== amount || sources.get(sourceId)?.currency !== currency ||
        date <= before.date || date > after.date || value.isZero() || (kind !== 'earnings' && value.isNegative())) {
      throw new Error('Unverified movement');
    }
    refs.delete(id);
    if (destinationId) {
      const target = sources.get(destinationId);
      const received = destinationAmount ? new Decimal(destinationAmount) : value;
      if (!target || destinationId === sourceId || !received.isPositive() || received.isZero() ||
          (kind === 'exchange') !== (target.currency !== currency) ||
          (kind === 'exchange' && (target.kind === 'debt' || sources.get(sourceId)?.kind === 'debt'))) {
        throw new Error('Invalid destination');
      }
      net.set(destinationId, (net.get(destinationId) ?? new Decimal(0)).plus(received));
    }
    // The fee already debits the account through its own independently checked spending row.
    if (feeId) {
      const fee = byId.get(feeId);
      if (kind !== 'exchange' || !fee || fee.kind !== 'spending' || fee.sourceId !== sourceId ||
          fee.date !== date || claimedFees.has(feeId)) throw new Error('Invalid exchange fee');
      claimedFees.add(feeId);
    }
    const delta = kind === 'spending' || destinationId ? value.negated() : value;
    net.set(sourceId, (net.get(sourceId) ?? new Decimal(0)).plus(delta));
    return { id, sourceId, destinationId, destinationAmount, feeId, date, currency, kind, amount, version, referenceVersion: ref.version };
  });
  for (const row of after.sources) {
    const delta = new Decimal(row.amount).minus(sources.get(row.id)!.amount);
    if (!delta.times(row.kind === 'debt' ? -1 : 1).equals(net.get(row.id) ?? 0)) {
      throw new Error('Unexplained source balance');
    }
  }
  return result;
}

// Test profile only. Bind both sets to the authenticated owner, never to a
// request parameter. Verify the quote even when all sources use one currency.
export function weeklyHistory(owner: string, history: unknown, references: unknown) {
  const pair = z.object({ before: snapshot, after: snapshot, flows }).strict().parse(history);
  const proofs = z.object({ before: z.unknown(), after: z.unknown(), flows }).strict().parse(references);
  if (pair.before.date >= pair.after.date || !sameUniverse(pair.before, pair.after)) {
    throw new Error('Incompatible closings');
  }
  const conflicting = conflictingPublication(pair.before, pair.after);
  function checked(item: Snapshot, proof: unknown) {
    const scope = close(item, owner, 'BRL');
    const evidence = reconcileSources(item, proof, 'BRL');
    if (!evidence.nativeBalancesMatch || evidence.referenceVersion === item.version ||
        scope.coverage.some(row => row.state !== 'valid')) {
      throw new Error('Unverified sources');
    }
    const verified = !conflicting && evidence.fxMatches && reconcileSources(item, proof, 'USD').fxMatches
      ? scope.ptax : null;
    return {
      date: item.date, version: item.version, referenceVersion: evidence.referenceVersion,
      brl: scope.native.BRL, usd: scope.native.USD,
      rate: verified?.rate ?? null, rateDate: verified?.date ?? null,
      rateVersion: verified?.version ?? null,
      rateCalendar: verified ? ptaxCalendar(item.date).version : null,
      sources: scope.coverage.map(({ id, kind, currency, amount, asOf, validThrough, version }) =>
        ({ id, kind, currency, amount, asOf, validThrough, version })),
    };
  }
  const before = checked(pair.before, proofs.before);
  const after = checked(pair.after, proofs.after);
  return { before, after,
    flows: checkedFlows(owner, pair.before, pair.after, pair.flows, proofs.flows) };
}
