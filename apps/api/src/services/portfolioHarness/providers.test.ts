import { expect, it, vi } from 'vitest';
import { chooseFocus, loadProvider } from './providers.js';

const report = { status: 'complete', currency: 'BRL', total: '123456.78', maxWeight: '70.0000',
  allocation: [{ kind: 'PRIVATE_HOLDING', pct: '100.0000' }] } as const;
const valuation = { ...report, allocation: [...report.allocation] };
const anthropic = { M1_MODEL_PROVIDER: 'claude', M1_MODEL: 'synthetic-model', M1_EXTERNAL_API_KEY: 'synthetic-key',
  M1_CLOUD_ALLOW_GENERIC: 'true', M1_CLOUD_DAILY_MICRO_USD: '200',
  M1_CLOUD_REQUEST_MICRO_USD: '100' };
const call = () => vi.fn<typeof fetch>().mockResolvedValue(new Response(JSON.stringify({
  content: [{ type: 'text', text: '{"focus":"concentration"}' }],
})));

it('uses Claude only after explicit opt-in and reserves budget before sending', async () => {
  const fetcher = call();
  const reserve = vi.fn().mockResolvedValue(true);
  const route = loadProvider(anthropic);
  expect(await chooseFocus(valuation, route, reserve, fetcher)).toBe('concentration');
  expect(reserve).toHaveBeenCalledWith(100, 200);
  const [url, req] = fetcher.mock.calls[0];
  expect(url).toBe('https://api.anthropic.com/v1/messages');
  expect(req?.redirect).toBe('error');
  expect(req?.body).not.toMatch(/123456|PRIVATE_HOLDING|70\.0000/);
});

it('makes no external call without opt-in, on budget exhaustion, or after local failure', async () => {
  const fetcher = call();
  const reserve = vi.fn().mockResolvedValue(false);
  expect(await chooseFocus(valuation, loadProvider({ ...anthropic, M1_CLOUD_ALLOW_GENERIC: 'false' }), reserve, fetcher)).toBeNull();
  expect(await chooseFocus(valuation, loadProvider(anthropic), reserve, fetcher)).toBeNull();
  expect(fetcher).not.toHaveBeenCalled();
  const failing = vi.fn<typeof fetch>().mockRejectedValue(new Error('offline'));
  expect(await chooseFocus(valuation, loadProvider({ M1_MODEL: 'local' }), reserve, failing)).toBeNull();
  expect(failing.mock.calls.map(([url]) => url)).toEqual(['http://127.0.0.1:8012/v1/chat/completions']);
});

it('supports a separately configured compatible API and never accepts arbitrary model output', async () => {
  const route = loadProvider({ ...anthropic, M1_MODEL_PROVIDER: 'openai-compatible', M1_COMPAT_API_URL: 'https://api.example.com/v1' });
  const fetcher = vi.fn<typeof fetch>().mockResolvedValue(new Response(JSON.stringify({
    choices: [{ message: { content: '{"focus":"make-a-trade"}' } }],
  })));
  expect(await chooseFocus(valuation, route, async () => true, fetcher)).toBeNull();
  expect(fetcher.mock.calls[0][0]).toBe('https://api.example.com/v1/chat/completions');
  expect(loadProvider({ M1_MODEL_PROVIDER: 'local', M1_MODEL: 'local', M1_LOCAL_API_URL: 'https://api.example.com/v1' })).toBeNull();
});
