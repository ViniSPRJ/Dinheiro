// Fonte de dados do harness. DemoSource roda sem infraestrutura;
// ApiSource fala com a API do Dinheiro quando ela está no ar.

export interface Transaction {
  id: string;
  date: string; // ISO
  description: string;
  amountBRL: number; // negativo = despesa
  type: "income" | "expense";
  category?: string;
}

export interface BudgetStatus {
  category: string;
  limitBRL: number;
  spentBRL: number;
  month: string;
}

export interface PortfolioPosition {
  symbol: string;
  name: string;
  quantity: number;
  avgPriceBRL: number;
  currentPriceBRL: number;
}

export interface Snapshot {
  generatedAt: string;
  source: string;
  transactions: Transaction[];
  unclassified: Transaction[];
  budgets: BudgetStatus[];
  portfolio: PortfolioPosition[];
}

export interface DataSource {
  name: string;
  snapshot(): Promise<Snapshot>;
  /** Persistir uma ação aplicada (no modo auto). Demo: no-op. API: chama endpoint. */
  applyAction?(action: AgentAction): Promise<void>;
}

export type AgentAction =
  | { kind: "classify_transaction"; transactionId: string; category: string; confidence: number; reason: string }
  | { kind: "create_alert"; severity: "info" | "warning" | "critical"; title: string; message: string }
  | { kind: "suggest_budget"; category: string; recommendedLimitBRL: number; reason: string };

// ---------------------------------------------------------------------------
// Demo: dados sintéticos plausíveis (financeiro pessoal BR)
// ---------------------------------------------------------------------------

const DEMO_TRANSACTIONS: Transaction[] = [
  { id: "t-001", date: "2026-07-01", description: "Salário Empresa XYZ", amountBRL: 8500, type: "income", category: "Salário" },
  { id: "t-002", date: "2026-07-02", description: "IFood *Restaurante", amountBRL: -67.9, type: "expense" },
  { id: "t-003", date: "2026-07-03", description: "Posto Ipiranga Centro", amountBRL: -220, type: "expense" },
  { id: "t-004", date: "2026-07-05", description: "Uber *Viagem", amountBRL: -34.5, type: "expense" },
  { id: "t-005", date: "2026-07-07", description: "Aluguel Apto 302", amountBRL: -2100, type: "expense", category: "Moradia" },
  { id: "t-006", date: "2026-07-08", description: "Netflix.com", amountBRL: -55.9, type: "expense", category: "Assinaturas" },
  { id: "t-007", date: "2026-07-09", description: "PIX recebido Maria", amountBRL: 150, type: "income" },
  { id: "t-008", date: "2026-07-09", description: "Farmácia Drogasil", amountBRL: -89.3, type: "expense" },
  { id: "t-009", date: "2026-07-10", description: "Mercado Extra", amountBRL: -412.75, type: "expense" },
  { id: "t-010", date: "2026-07-11", description: "Spotify", amountBRL: -21.9, type: "expense", category: "Assinaturas" },
];

const DEMO_BUDGETS: BudgetStatus[] = [
  { category: "Alimentação", limitBRL: 1200, spentBRL: 1350.4, month: "2026-07" },
  { category: "Transporte", limitBRL: 600, spentBRL: 254.5, month: "2026-07" },
  { category: "Assinaturas", limitBRL: 100, spentBRL: 77.8, month: "2026-07" },
  { category: "Moradia", limitBRL: 2200, spentBRL: 2100, month: "2026-07" },
];

const DEMO_PORTFOLIO: PortfolioPosition[] = [
  { symbol: "PETR4", name: "Petrobras PN", quantity: 100, avgPriceBRL: 32.1, currentPriceBRL: 38.45 },
  { symbol: "VALE3", name: "Vale ON", quantity: 50, avgPriceBRL: 61.2, currentPriceBRL: 58.9 },
  { symbol: "ITUB4", name: "Itaú Unibanco PN", quantity: 200, avgPriceBRL: 28.4, currentPriceBRL: 33.1 },
  { symbol: "IVVB11", name: "iShares S&P 500", quantity: 80, avgPriceBRL: 310, currentPriceBRL: 342.7 },
];

export class DemoSource implements DataSource {
  name = "demo";

  async snapshot(): Promise<Snapshot> {
    return {
      generatedAt: new Date().toISOString(),
      source: this.name,
      transactions: DEMO_TRANSACTIONS,
      unclassified: DEMO_TRANSACTIONS.filter((t) => !t.category),
      budgets: DEMO_BUDGETS,
      portfolio: DEMO_PORTFOLIO,
    };
  }

  async applyAction(_action: AgentAction): Promise<void> {
    // demo: nothing to persist
  }
}

// ---------------------------------------------------------------------------
// API: fala com a API do Dinheiro (apps/api). Endpoints alinhados às rotas
// existentes: /transactions, /budget, /investment. Requer HARNESS_API_URL.
// ---------------------------------------------------------------------------

export class ApiSource implements DataSource {
  name = "api";
  private baseUrl: string;
  private token?: string;

  constructor(baseUrl: string, token?: string) {
    this.baseUrl = baseUrl;
    this.token = token;
  }

  private async get<T>(path: string): Promise<T> {
    const res = await fetch(`${this.baseUrl}${path}`, {
      headers: this.token ? { Authorization: `Bearer ${this.token}` } : {},
    });
    if (!res.ok) throw new Error(`API ${path} → HTTP ${res.status}`);
    return (await res.json()) as T;
  }

  async snapshot(): Promise<Snapshot> {
    // Formas de resposta tolerantes: array direto ou { data: [...] }
    const unwrap = <T>(v: unknown): T[] => (Array.isArray(v) ? (v as T[]) : ((v as { data?: T[] })?.data ?? []));
    const [txRaw, budgetRaw, invRaw] = await Promise.all([
      this.get<unknown>("/transactions?limit=100").catch(() => []),
      this.get<unknown>("/budget/status").catch(() => []),
      this.get<unknown>("/investment/positions").catch(() => []),
    ]);
    const transactions = unwrap<Transaction>(txRaw).map((t) => ({
      id: String(t.id ?? t._id ?? crypto.randomUUID()),
      date: t.date ?? t.occurredAt ?? new Date().toISOString(),
      description: t.description ?? t.description ?? "",
      amountBRL: Number(t.amountBRL ?? t.amount ?? 0),
      type: (t.type ?? (Number(t.amountBRL ?? t.amount ?? 0) < 0 ? "expense" : "income")) as Transaction["type"],
      category: t.category?.name ?? t.category ?? undefined,
    }));
    return {
      generatedAt: new Date().toISOString(),
      source: this.name,
      transactions,
      unclassified: transactions.filter((t) => !t.category),
      budgets: unwrap<BudgetStatus>(budgetRaw),
      portfolio: unwrap<PortfolioPosition>(invRaw),
    };
  }

  async applyAction(action: AgentAction): Promise<void> {
    if (action.kind === "classify_transaction") {
      const res = await fetch(`${this.baseUrl}/transactions/${action.transactionId}/category`, {
        method: "PATCH",
        headers: {
          "Content-Type": "application/json",
          ...(this.token ? { Authorization: `Bearer ${this.token}` } : {}),
        },
        body: JSON.stringify({ category: action.category, confidence: action.confidence, source: "harness" }),
      });
      if (!res.ok) throw new Error(`classify ${action.transactionId} → HTTP ${res.status}`);
    }
    // create_alert / suggest_budget: ficam como sugestões até existir endpoint dedicado
  }
}

export function createSource(cfg: { apiUrl?: string; apiToken?: string }): DataSource {
  return cfg.apiUrl ? new ApiSource(cfg.apiUrl, cfg.apiToken) : new DemoSource();
}
