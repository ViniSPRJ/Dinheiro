import type { HarnessConfig } from "./config.ts";
import type { AgentAction, DataSource, Snapshot } from "./source.ts";
import { chat, extractJson, type ChatMessage } from "./llm.ts";

export interface AgentSuggestion {
  action: AgentAction;
  applied: boolean;
  rationale: string;
}

export interface CycleResult {
  ok: boolean;
  startedAt: string;
  finishedAt?: string;
  analysis?: string;
  suggestions: AgentSuggestion[];
  error?: string;
}

const SYSTEM_PROMPT = `Você é o copiloto financeiro autônomo do app Dinheiro (finanças pessoais brasileiras).
Você recebe um retrato do usuário (transações, orçamentos, carteira) e deve:
1. Analisar gastos, orçamentos estourados, anomalias e oportunidades.
2. Propor ações concretas e seguras.

Responda SOMENTE com JSON válido neste formato:
{
  "analysis": "resumo curto da situação em português (2-4 frases)",
  "actions": [
    { "kind": "classify_transaction", "transactionId": "...", "category": "...", "confidence": 0.0, "reason": "..." },
    { "kind": "create_alert", "severity": "info|warning|critical", "title": "...", "message": "..." },
    { "kind": "suggest_budget", "category": "...", "recommendedLimitBRL": 0, "reason": "..." }
  ]
}
Regras:
- Categorias em português (Alimentação, Transporte, Moradia, Assinaturas, Lazer, Saúde, Renda, Outros).
- confidence entre 0 e 1; só classifique com segurança.
- Máximo de ${'{maxActions}'} ações.
- Nunca sugira investir/desinvestir ou mover dinheiro; apenas analisar e organizar.`;

export function buildUserPrompt(snapshot: Snapshot, maxActions: number): string {
  const tx = snapshot.transactions
    .map((t) => `${t.id} | ${t.date} | ${t.description} | R$ ${t.amountBRL.toFixed(2)}${t.category ? ` | cat=${t.category}` : " | SEM CATEGORIA"}`)
    .join("\n");
  const budgets = snapshot.budgets
    .map((b) => `${b.category}: gasto R$ ${b.spentBRL.toFixed(2)} de limite R$ ${b.limitBRL.toFixed(2)} (${((b.spentBRL / b.limitBRL) * 100).toFixed(0)}%)`)
    .join("\n");
  const portfolio = snapshot.portfolio
    .map((p) => `${p.symbol}: ${p.quantity}un, médio R$ ${p.avgPriceBRL.toFixed(2)}, atual R$ ${p.currentPriceBRL.toFixed(2)} (${(((p.currentPriceBRL - p.avgPriceBRL) / p.avgPriceBRL) * 100).toFixed(1)}%)`)
    .join("\n");
  const maxLine = maxActions > 0 ? ` Máximo de ${maxActions} ações.` : "";
  return `Dados (${snapshot.source}, gerado em ${snapshot.generatedAt}).${maxLine}

TRANSAÇÕES:
${tx || "(nenhuma)"}

ORÇAMENTOS DO MÊS:
${budgets || "(nenhum)"}

CARTEIRA:
${portfolio || "(vazia)"}

Analise${maxActions > 0 ? " e proponha ações" : " e responda"}.`;
}

function validateAction(raw: unknown, validTxIds: Set<string>): AgentAction | null {
  if (typeof raw !== "object" || raw === null) return null;
  const a = raw as Record<string, unknown>;
  const kind = a.kind;
  if (kind === "classify_transaction") {
    const id = String(a.transactionId ?? "");
    const category = String(a.category ?? "").trim();
    const confidence = Number(a.confidence);
    if (!validTxIds.has(id) || !category || !Number.isFinite(confidence)) return null;
    return { kind, transactionId: id, category, confidence: Math.min(1, Math.max(0, confidence)), reason: String(a.reason ?? "") };
  }
  if (kind === "create_alert") {
    const severity = ["info", "warning", "critical"].includes(String(a.severity)) ? (a.severity as "info") : "info";
    const title = String(a.title ?? "").trim();
    const message = String(a.message ?? "").trim();
    if (!title || !message) return null;
    return { kind, severity, title, message };
  }
  if (kind === "suggest_budget") {
    const category = String(a.category ?? "").trim();
    const recommendedLimitBRL = Number(a.recommendedLimitBRL);
    if (!category || !Number.isFinite(recommendedLimitBRL) || recommendedLimitBRL <= 0) return null;
    return { kind, category, recommendedLimitBRL, reason: String(a.reason ?? "") };
  }
  return null;
}

/** Decide se uma ação pode ser aplicada sozinha conforme o modo. */
export function canAutoApply(cfg: HarnessConfig, action: AgentAction): boolean {
  if (cfg.mode !== "auto") return false;
  if (action.kind === "classify_transaction") return action.confidence >= cfg.minConfidenceAuto;
  return false; // alertas e orçamentos nunca são aplicados silenciosamente
}

/** Um ciclo completo: perceive → reason → act. */
export async function runCycle(cfg: HarnessConfig, source: DataSource): Promise<CycleResult> {
  const startedAt = new Date().toISOString();
  const result: CycleResult = { ok: false, startedAt, suggestions: [] };
  try {
    // 1. PERCEIVE
    const snapshot = await source.snapshot();

    // 2. REASON
    const messages: ChatMessage[] = [
      { role: "system", content: SYSTEM_PROMPT.replace("{maxActions}", String(cfg.maxActionsPerCycle)) },
      { role: "user", content: buildUserPrompt(snapshot, cfg.maxActionsPerCycle) },
    ];
    const raw = await chat(cfg, messages, { json: true });
    const parsed = extractJson<{ analysis?: string; actions?: unknown[] }>(raw);
    result.analysis = parsed.analysis ?? "";

    // 3. ACT (com guardrails)
    const validTxIds = new Set(snapshot.transactions.map((t) => t.id));
    const actions = (parsed.actions ?? []).slice(0, cfg.maxActionsPerCycle);
    for (const rawAction of actions) {
      const action = validateAction(rawAction, validTxIds);
      if (!action) continue;
      if (cfg.mode === "readonly") continue;
      const applied = canAutoApply(cfg, action);
      if (applied && source.applyAction) {
        await source.applyAction(action);
      }
      result.suggestions.push({
        action,
        applied,
        rationale: "reason" in action ? action.reason : "message" in action ? action.message : action.reason,
      });
    }
    result.ok = true;
    result.finishedAt = new Date().toISOString();
    return result;
  } catch (err) {
    result.error = err instanceof Error ? err.message : String(err);
    result.finishedAt = new Date().toISOString();
    return result;
  }
}
