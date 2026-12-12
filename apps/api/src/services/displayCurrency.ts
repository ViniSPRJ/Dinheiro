import { Prisma } from '@prisma/client';
import { z } from 'zod';

const day = 86_400_000;
export function brazilDay(now = new Date()) {
  const parts = new Intl.DateTimeFormat('sv-SE', { timeZone: 'America/Sao_Paulo' });
  return parts.format(now);
}

function bcbDay(iso: string) {
  return iso.slice(5, 10) + '-' + iso.slice(0, 4);
}

const responseSchema = z.object({
  value: z.array(z.object({
    cotacaoVenda: z.number().positive().finite(),
    dataHoraCotacao: z.string().regex(/^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}/),
  })),
});

// Public closing reference only. Never send user data or API headers to BCB.
export async function fetchPTAX(today: string, request = fetch) {
  const since = new Date(Date.parse(today) - 7 * day).toISOString().slice(0, 10);
  const url = 'https://olinda.bcb.gov.br/olinda/servico/PTAX/versao/v1/odata/' +
    'CotacaoDolarPeriodo(dataInicial=@dataInicial,dataFinalCotacao=@dataFinalCotacao)' +
    '?@dataInicial=%27' + bcbDay(since) + '%27&@dataFinalCotacao=%27' + bcbDay(today) + '%27&%24format=json';
  const response = await request(url, { signal: AbortSignal.timeout(5000), redirect: 'error' });
  if (!response.ok) throw new Error('PTAX unavailable');
  const rows = responseSchema.parse(await response.json()).value;
  const latest = rows.filter(row => {
    const date = row.dataHoraCotacao.slice(0, 10);
    return date >= since && date <= today && Number.isFinite(Date.parse(date))
      && new Date(date).toISOString().startsWith(date);
  }).sort((a, b) => b.dataHoraCotacao.localeCompare(a.dataHoraCotacao))[0];
  if (!latest) throw new Error('No current PTAX');
  return { rate: String(latest.cotacaoVenda), date: latest.dataHoraCotacao.slice(0, 10) };
}

let cached: { day: string; until: number; result: ReturnType<typeof fetchPTAX> } | undefined;
export function currentPTAX() {
  const today = brazilDay();
  if (!cached || cached.day !== today || cached.until <= Date.now()) {
    cached = { day: today, until: Date.now() + 15 * 60_000, result: fetchPTAX(today) };
    const entry = cached;
    entry.result.catch(() => { if (cached === entry) entry.until = Date.now() + 15_000; });
  }
  return cached.result;
}

export class CurrencyPair {
  private BRL = new Prisma.Decimal(0);
  private USD = new Prisma.Decimal(0);
  private complete = true;
  add(currency: string | undefined, value: Prisma.Decimal) {
    if (currency === 'BRL' || currency === 'USD') this[currency] = this[currency].plus(value);
    else this.complete = false;
  }
  toJSON() {
    return this.complete ? { BRL: this.BRL.toFixed(2), USD: this.USD.toFixed(2) } : null;
  }
}
