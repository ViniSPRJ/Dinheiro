import { useQuery } from '@tanstack/react-query';
import { api } from '../../services/api';

type Valuation =
  | { status: 'incomplete'; currency: string; knownSubtotal: string; missingCount: number }
  | { status: 'complete'; currency: string; total: string; maxWeight: string; allocation: { kind: string; pct: string }[] };
type Result = {
  state: 'pending' | 'running' | 'complete' | 'failed';
  report: null | {
    asOf: string;
    valuation: Valuation;
    focus: 'concentration' | 'coverage' | 'allocation';
    comparison: { kind: 'fx_only' | 'unchanged' | 'not_comparable'; change?: string };
    proposal: { status: 'draft'; kind: 'review_concentration' } | null;
  };
};
type Response = { enabled: boolean; result: Result | null };

const money = (value: string, currency: string) =>
  new Intl.NumberFormat('pt-BR', {
    style: 'currency', currency: /^[A-Z]{3}$/.test(currency) ? currency : 'BRL',
  }).format(Number(value));
const pct = (value: string) => new Intl.NumberFormat('pt-BR', { maximumFractionDigits: 2 }).format(Number(value)) + '%';
const labels: Record<string, string> = { STOCK: 'Ações', FII: 'FIIs', CRYPTO: 'Cripto', CASH: 'Caixa', INTERNATIONAL: 'Exterior' };

export default function DailyPortfolioReviewCard() {
  const { data } = useQuery({
    queryKey: ['advisor', 'daily-review'],
    queryFn: async (): Promise<Response> => (await api.get('/advisor/daily-review')).data.data,
    retry: false,
    refetchInterval: query => query.state.data?.enabled ? 60_000 : false,
  });
  if (!data?.enabled) return null;
  const { result } = data;
  const report = result?.report;
  const valuation = report?.valuation;
  return (
    <section className="rounded-xl border border-gray-200 bg-white p-5 dark:border-gray-700 dark:bg-gray-900" aria-label="Revisão diária da carteira">
      <h2 className="font-semibold">Revisão diária da carteira · Piloto</h2>
      {!result && <p>Nenhuma revisão registrada ainda.</p>}
      {result?.state === 'failed' && <p>A última revisão não pôde ser concluída.</p>}
      {(result?.state === 'pending' || result?.state === 'running') && <p>Revisão em andamento.</p>}
      {report && <p className="mt-1 text-sm">Corte: {new Date(report.asOf).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo', timeZoneName: 'short' })}.</p>}
      {valuation?.status === 'incomplete' && <p className="mt-2">Revisão incompleta: {valuation.missingCount} posição(ões) sem marcação válida. {money(valuation.knownSubtotal, valuation.currency)} é apenas o subtotal conhecido. Sem proposta.</p>}
      {valuation?.status === 'complete' && report && (
        <div className="mt-2 space-y-2 text-sm">
          <p>Total analisado: <strong>{money(valuation.total, valuation.currency)}</strong>. Maior posição: <strong>{pct(valuation.maxWeight)}</strong>.</p>
          <p>Foco da revisão: {report.focus === 'concentration' ? 'concentração' : 'alocação'}.</p>
          <ul className="flex flex-wrap gap-x-3">
            {valuation.allocation.map(item => <li key={item.kind}>{labels[item.kind] ?? item.kind}: {pct(item.pct)}</li>)}
          </ul>
          {report.comparison.kind === 'fx_only' && report.comparison.change && <p>Variação cambial estimada: {money(report.comparison.change, valuation.currency)}. Quantidades e preços locais iguais nos dois recortes.</p>}
          {report.comparison.kind === 'not_comparable' && <p>Não há base comparável para atribuir a variação.</p>}
          {report.proposal && <p><strong>Proposta para revisão:</strong> avaliar o risco de concentração antes de decidir qualquer ajuste. Nenhuma alteração foi executada.</p>}
        </div>
      )}
    </section>
  );
}
