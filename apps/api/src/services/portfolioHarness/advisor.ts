import type { Valuation } from './valuation.js';

// Cross-check only. This reuses OpenSwarm's existing computational endpoint,
// not its proposal staging system, and is off unless explicitly configured.
export async function readLocalAdvisor(rawUrl: string | undefined, valuation: Valuation, send: typeof fetch = fetch) {
  if (!rawUrl || valuation.status !== 'complete') return null;
  try {
    const url = new URL(rawUrl);
    if (!['http:', 'https:'].includes(url.protocol) || !['127.0.0.1', 'localhost', '[::1]'].includes(url.hostname) ||
        url.username || url.password || url.pathname !== '/' || url.search || url.hash) return null;
    const total = Number(valuation.total);
    const response = await send(url.origin + '/advisor/optimize', {
      method: 'POST', signal: AbortSignal.timeout(5_000), redirect: 'error',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({
        client_id: 'm1-review-only', currency: valuation.currency, stage: false,
        holdings: valuation.allocation.map(({ kind, pct }) => ({
          type: kind, current_value: Math.round(total * Number(pct)) / 100,
        })),
      }),
    });
    if (!response.ok) return null;
    const data = await response.json() as { diagnosis?: { total_abs_drift_pct?: unknown } };
    const driftPct = data.diagnosis?.total_abs_drift_pct;
    return typeof driftPct === 'number' && Number.isFinite(driftPct) && driftPct >= 0 && driftPct <= 200
      ? { driftPct } : null;
  } catch { return null; }
}
