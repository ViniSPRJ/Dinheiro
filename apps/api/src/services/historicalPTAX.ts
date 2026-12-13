import { z } from 'zod';

const day = 86_400_000;
const firstBRL = '1994-07-01';
export function validInterval(start: string, end: string) {
  const span = (Date.parse(end) - Date.parse(start)) / day;
  return start >= firstBRL && validCivilDate(start) && validCivilDate(end) && span >= 0 && span < 31;
}

function bcbDay(iso: string) {
  return iso.slice(5, 10) + '-' + iso.slice(0, 4);
}

function validCivilDate(iso: string) {
  return /^\d{4}-\d{2}-\d{2}$/.test(iso) && Number.isFinite(Date.parse(iso)) && new Date(iso).toISOString().startsWith(iso);
}

// Public closing reference only. Never send user data or API headers to BCB.
const responseSchema = z.object({
  value: z.array(z.object({
    tipoBoletim: z.string(),
    cotacaoVenda: z.number().positive().finite(),
    dataHoraCotacao: z.string().regex(/^\d{4}-\d{2}-\d{2} (?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d(?:\.\d{1,6})?$/),
  })),
  '@odata.count': z.number().int().nonnegative().optional(),
  '@odata.nextLink': z.string().optional(),
});

export type HistoricalPTAXPoint = { date: string; rate: string };

// Historical PTAX closing sale series for an ISO interval already validated
// upstream (same civil day; at most 31 days). One BCB CotacaoMoedaPeriodo
// call from 7 days before start, so the previous close can anchor the first
// day. Never fills gaps and never assumes holidays: only observed quotes are
// returned, ascending by date, with at most one anchor before start.
export async function historicalPTAX(start: string, end: string, request = fetch) {
  if (!validInterval(start, end)) throw new Error('Invalid PTAX interval');
  const prior = new Date(Date.parse(start) - 7 * day).toISOString().slice(0, 10);
  const since = prior < firstBRL ? firstBRL : prior;
  const url = 'https://olinda.bcb.gov.br/olinda/servico/PTAX/versao/v1/odata/' +
    'CotacaoMoedaPeriodo(moeda=@moeda,dataInicial=@dataInicial,dataFinalCotacao=@dataFinalCotacao)' +
    '?@moeda=%27USD%27&@dataInicial=%27' + bcbDay(since) + '%27&@dataFinalCotacao=%27' + bcbDay(end) +
    '%27&%24format=json';
  const response = await request(url, { signal: AbortSignal.timeout(5000), redirect: 'error' });
  if (!response.ok) throw new Error('PTAX unavailable');

  const parsed = responseSchema.parse(await response.json());
  if (parsed['@odata.nextLink']) throw new Error('Incomplete PTAX pagination');
  const count = parsed['@odata.count'];
  if (count !== undefined && count !== parsed.value.length) {
    throw new Error('Incomplete PTAX pagination');
  }

  // The USD bulletin also contains opening, intraday and interbank observations.
  const closeOfDay = new Map<string, number>();
  for (const row of parsed.value) {
    if (row.tipoBoletim !== 'Fechamento') continue;
    const date = row.dataHoraCotacao.slice(0, 10);
    if (!validCivilDate(date)) throw new Error('Invalid PTAX observation');
    if (date < since || date > end) continue;
    if (closeOfDay.has(date) && closeOfDay.get(date) !== row.cotacaoVenda) {
      throw new Error('Conflicting PTAX observation');
    }
    closeOfDay.set(date, row.cotacaoVenda);
  }

  const series: HistoricalPTAXPoint[] = [];
  let anchor: HistoricalPTAXPoint | undefined;
  for (const date of [...closeOfDay.keys()].sort()) {
    const point = { date, rate: String(closeOfDay.get(date)!) };
    if (date < start) anchor = point; // keep only the last one before start
    else series.push(point);
  }
  return anchor ? [anchor, ...series] : series;
}
