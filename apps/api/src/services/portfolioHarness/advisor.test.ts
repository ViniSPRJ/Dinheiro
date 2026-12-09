import { expect, it, vi } from 'vitest';
import { readLocalAdvisor } from './advisor.js';
const valuation = { status: 'complete' as const, currency: 'BRL', total: '1000.00', maxWeight: '100.0000',
  allocation: [{ kind: 'STOCK', pct: '100.0000' }] };
it('only calls an explicit loopback advisor, with staging disabled and no user ID', async () => {
  const send = vi.fn<typeof fetch>().mockResolvedValue(new Response(JSON.stringify({
    diagnosis: { total_abs_drift_pct: 70 }, rebalancing_actions: [{ ticker: 'ignored' }],
  })));
  expect(await readLocalAdvisor('https://external.example', valuation, send)).toBeNull();
  expect(send).not.toHaveBeenCalled();
  expect(await readLocalAdvisor('http://127.0.0.1:8020', valuation, send)).toEqual({ driftPct: 70 });
  const [url, opts] = send.mock.calls[0];
  expect(url).toBe('http://127.0.0.1:8020/advisor/optimize');
  expect(opts?.redirect).toBe('error');
  expect(JSON.parse(String(opts?.body))).toEqual({
    client_id: 'm1-review-only', holdings: [{ type: 'STOCK', current_value: 1000 }],
    currency: 'BRL', stage: false,
  });
});
