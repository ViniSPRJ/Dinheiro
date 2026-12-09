import { compare, valuePortfolio, type Snapshot, type Comparison, type Valuation } from './valuation.js';
import type { Focus } from './providers.js';

export type Claim = { id: string; lease: string; input: Snapshot; prior?: Snapshot };
type Reserve = (amount: number, dailyLimit: number) => Promise<boolean>;
export type Review = {
  asOf: string;
  valuation: Valuation;
  comparison: Comparison;
  focus: Focus;
  usedModel: boolean;
  advisor: { driftPct: number } | null;
  proposal: { status: 'draft'; kind: 'review_concentration' } | null;
};
export type ReviewStore = {
  claim(id: string): Promise<Claim | undefined>;
  finish(claim: Claim, result: Review): Promise<boolean>;
  reserve(claim: Claim, amount: number, dailyLimit: number): Promise<boolean>;
};

export async function runReview(
  store: ReviewStore,
  id: string,
  model: (valuation: Valuation, reserve: Reserve) => Promise<Focus | null>,
  crossCheck: (valuation: Valuation) => Promise<{ driftPct: number } | null> = async () => null,
): Promise<boolean> {
  const claim = await store.claim(id);
  if (!claim) return false;
  const { input, prior } = claim;
  const valuation = valuePortfolio(input);
  const concentrated = valuation.status === 'complete' && Number(valuation.maxWeight) >= 50;
  const fallback = valuation.status === 'incomplete' ? 'coverage' : concentrated ? 'concentration' : 'allocation';
  const selection = valuation.status === 'complete'
    ? await model(valuation, (amount, limit) => store.reserve(claim, amount, limit))
    : null;
  const focus = selection === 'allocation' || (selection === 'concentration' && concentrated) ? selection : fallback;
  return store.finish(claim, {
    asOf: input.asOf,
    valuation,
    comparison: compare(input, prior),
    focus, usedModel: selection === focus,
    advisor: valuation.status === 'complete' ? await crossCheck(valuation) : null,
    proposal: concentrated ? { status: 'draft', kind: 'review_concentration' } : null,
  });
}
