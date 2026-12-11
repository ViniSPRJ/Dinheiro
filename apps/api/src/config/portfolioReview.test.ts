import { describe, expect, it } from 'vitest';
import { isM1Enabled } from './portfolioReview.js';

describe('portfolio review release defaults', () => {
  it('enables the review on a production install without configuration', () => {
    expect(isM1Enabled({ NODE_ENV: 'production' })).toBe(true);
    expect(isM1Enabled({ NODE_ENV: 'production', DINHEIRO_M1_ENABLED: '' })).toBe(true);
  });

  it('supports an explicit production off switch and rejects ambiguous values', () => {
    expect(isM1Enabled({ NODE_ENV: 'production', DINHEIRO_M1_ENABLED: 'false' })).toBe(false);
    expect(isM1Enabled({ NODE_ENV: 'production', DINHEIRO_M1_ENABLED: 'typo' })).toBe(false);
  });

  it('keeps non-production instances off unless explicitly opted in', () => {
    for (const env of ['development', 'staging', 'test', undefined]) {
      expect(isM1Enabled({ NODE_ENV: env })).toBe(false);
      expect(isM1Enabled({ NODE_ENV: env, DINHEIRO_M1_ENABLED: 'true' })).toBe(true);
    }
  });
});
