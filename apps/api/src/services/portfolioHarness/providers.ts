import type { Valuation } from './valuation.js';

const focusIds = ['concentration', 'coverage', 'allocation'] as const;
export type Focus = typeof focusIds[number];
type Route = {
  provider: 'local' | 'claude' | 'openai-compatible';
  endpoint: string;
  model: string;
  key?: string;
  budget?: { daily: number; perRequest: number };
};
type Reserve = (costMicroUsd: number, limitMicroUsd: number) => Promise<boolean>;

const genericPrompt = 'Escolha um foco editorial para revisar uma carteira fictícia: concentration, coverage ou allocation. Responda só com JSON, exemplo {"focus":"allocation"}. Não sugira operações.';
const int = (x?: string) => x && /^\d{1,9}$/.test(x) ? Number(x) : 0;

function base(raw: string, local: boolean): string | undefined {
  try {
    const url = new URL(raw);
    if (url.username || url.password || url.search || url.hash) return;
    const loopback = ['127.0.0.1', 'localhost', '[::1]'].includes(url.hostname);
    if (local ? !loopback || !['http:', 'https:'].includes(url.protocol) : loopback || url.protocol !== 'https:') return;
    return url.toString().replace(/\/$/, '');
  } catch { return; }
}

export function loadProvider(env: Readonly<Record<string, string | undefined>>): Route | null {
  const provider = env.M1_MODEL_PROVIDER ?? 'local';
  const model = env.M1_MODEL;
  if (!model || !/^[\w./:-]{1,120}$/.test(model)) return null;
  if (provider === 'local') {
    const local = base(env.M1_LOCAL_API_URL ?? 'http://127.0.0.1:8012/v1', true);
    return local ? { provider, endpoint: local + '/chat/completions', model, key: env.M1_LOCAL_API_KEY } : null;
  }
  if ((provider !== 'claude' && provider !== 'openai-compatible') ||
      env.M1_CLOUD_ALLOW_GENERIC !== 'true' || !env.M1_EXTERNAL_API_KEY) return null;
  const daily = int(env.M1_CLOUD_DAILY_MICRO_USD);
  const perRequest = int(env.M1_CLOUD_REQUEST_MICRO_USD);
  if (!perRequest || perRequest > daily) return null;
  const compat = env.M1_COMPAT_API_URL && base(env.M1_COMPAT_API_URL, false);
  const endpoint = provider === 'claude' ? 'https://api.anthropic.com/v1/messages' : compat && compat + '/chat/completions';
  return endpoint ? { provider, endpoint, model, key: env.M1_EXTERNAL_API_KEY, budget: { daily, perRequest } } : null;
}

export async function chooseFocus(report: Valuation, route: Route | null, reserve: Reserve, send: typeof fetch = fetch): Promise<Focus | null> {
  if (!route || report.status === 'incomplete') return null;
  const remote = route.provider !== 'local';
  if (remote && (!route.budget || !(await reserve(route.budget.perRequest, route.budget.daily)))) return null;
  const content = remote ? genericPrompt : genericPrompt.replace('fictícia', 'local') +
    '\nEscolha com base nestes dados calculados pelo sistema: ' + JSON.stringify(report);
  const messages = [{ role: 'user', content }];
  const headers: Record<string, string> = { 'content-type': 'application/json' };
  if (route.provider === 'claude') {
    headers['anthropic-version'] = '2023-06-01';
    headers['x-api-key'] = route.key!;
  } else if (route.key) {
    headers.authorization = 'Bearer ' + route.key;
  }
  try {
    const response = await send(route.endpoint, {
      method: 'POST', headers, redirect: 'error', signal: AbortSignal.timeout(60_000),
      body: JSON.stringify({ model: route.model, max_tokens: remote ? 64 : 256, messages }),
    });
    if (!response.ok) return null;
    const body = await response.json() as {
      content?: { type: string; text?: unknown }[];
      choices?: { message?: { content?: unknown } }[];
    };
    const answer = route.provider === 'claude'
      ? body.content?.find((part: { type: string }) => part.type === 'text')?.text
      : body.choices?.[0]?.message?.content;
    if (typeof answer !== 'string' || answer.length > 128) return null;
    const parsed = JSON.parse(answer.trim());
    return parsed && Object.keys(parsed).length === 1 && focusIds.includes(parsed.focus) ? parsed.focus : null;
  } catch {
    // No retry and no automatic cross-provider fallback.
    return null;
  }
}
