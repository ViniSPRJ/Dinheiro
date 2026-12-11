import { expect, it, vi } from 'vitest';
import { runReview, type ReviewStore, type Claim } from './runner.js';
import type { Snapshot } from './valuation.js';

const asOf = '2026-12-09T16:00:00.000Z';
const inputs: Snapshot = { asOf, currency: 'BRL', lines: [{
  id: 'asset', kind: 'STOCK', currency: 'BRL', quantity: '1',
  price: { value: '100', observedAt: asOf, availableAt: asOf, source: 'fixture' },
}] };
const claim: Claim = { id: 'review', lease: 'lease', input: inputs };
const repo = (): ReviewStore => ({
  claim: vi.fn().mockResolvedValueOnce(claim).mockResolvedValue(undefined),
  finish: vi.fn().mockResolvedValue(true),
  reserve: vi.fn().mockResolvedValue(true),
});

it('runs one review when triggered repeatedly and only drafts a review', async () => {
  const store = repo();
  const focus = vi.fn().mockResolvedValue('concentration');
  await runReview(store, 'review', focus);
  await runReview(store, 'review', focus);
  expect(focus).toHaveBeenCalledTimes(1);
  expect(store.finish).toHaveBeenCalledTimes(1);
  expect(store.finish).toHaveBeenCalledWith(claim, expect.objectContaining({
    valuation: expect.objectContaining({ total: '100.00', maxWeight: '100.0000' }),
    proposal: { status: 'draft', kind: 'review_concentration' },
  }));
});

it('never asks a model or proposes action when valuation is incomplete', async () => {
  const store = repo();
  vi.mocked(store.claim).mockReset().mockResolvedValue({ ...claim, input: { ...inputs, lines: [{ ...inputs.lines[0], price: undefined }] } });
  const focus = vi.fn();
  await runReview(store, 'review', focus);
  expect(focus).not.toHaveBeenCalled();
  expect(store.finish).toHaveBeenCalledWith(expect.anything(), expect.objectContaining({ focus: 'coverage', proposal: null }));
});

it('finishes deterministically if the model is unavailable', async () => {
  const store = repo();
  await runReview(store, 'review', async () => null);
  expect(store.finish).toHaveBeenCalledWith(claim, expect.objectContaining({ usedModel: false, focus: 'concentration' }));
});
