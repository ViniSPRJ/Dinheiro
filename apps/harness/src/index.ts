import { loadConfig } from "./config.ts";
import { createSource, type DataSource } from "./source.ts";
import { runCycle, buildUserPrompt, type CycleResult } from "./agent.ts";
import { auditCycle } from "./audit.ts";
import { chat, type ChatMessage } from "./llm.ts";

function printCycle(cfg: ReturnType<typeof loadConfig>, source: DataSource, result: CycleResult): void {
  console.log(`\n=== Ciclo ${result.ok ? "OK" : "FALHOU"} · modo=${cfg.mode} · fonte=${source.name} · modelo=${cfg.llmModel} ===`);
  if (result.error) {
    console.error(`erro: ${result.error}`);
    return;
  }
  if (result.analysis) console.log(`\nAnálise: ${result.analysis}`);
  if (result.suggestions.length === 0) {
    console.log("Nenhuma ação proposta.");
    return;
  }
  console.log(`\n${result.suggestions.length} sugestão(ões):`);
  for (const s of result.suggestions) {
    const tag = s.applied ? "[aplicada]" : cfg.mode === "readonly" ? "[somente-leitura]" : "[aguardando aprovação]";
    if (s.action.kind === "classify_transaction") {
      console.log(`  ${tag} classificar ${s.action.transactionId} → ${s.action.category} (confiança ${s.action.confidence.toFixed(2)}) — ${s.action.reason}`);
    } else if (s.action.kind === "create_alert") {
      console.log(`  ${tag} alerta ${s.action.severity}: ${s.action.title} — ${s.action.message}`);
    } else {
      console.log(`  ${tag} orçamento ${s.action.category}: sugerido R$ ${s.action.recommendedLimitBRL.toFixed(2)} — ${s.action.reason}`);
    }
  }
}

async function askOnce(question: string): Promise<void> {
  const cfg = loadConfig();
  const source = createSource(cfg);
  const snapshot = await source.snapshot();
  const context = buildUserPrompt(snapshot, 0);
  const messages: ChatMessage[] = [
    { role: "system", content: "Você é o copiloto financeiro do app Dinheiro. Responda em português, de forma útil e concisa, usando os dados fornecidos. Nunca execute operações financeiras." },
    { role: "user", content: `${context}\n\nPergunta do usuário: ${question}` },
  ];
  const answer = await chat(cfg, messages);
  console.log(answer);
}

async function main(): Promise<void> {
  const [command, ...rest] = process.argv.slice(2);
  const cfg = loadConfig();
  const source = createSource(cfg);

  if (command === "cycle" || command === undefined) {
    const result = await runCycle(cfg, source);
    printCycle(cfg, source, result);
    const file = await auditCycle(cfg.auditDir, result, { mode: cfg.mode, model: cfg.llmModel, source: source.name });
    console.log(`\nAuditado em: ${file}`);
    process.exitCode = result.ok ? 0 : 1;
    return;
  }

  if (command === "daemon") {
    const intervalMs = Math.max(1, cfg.intervalMinutes) * 60_000;
    console.log(`Daemon do harness: ciclo a cada ${cfg.intervalMinutes} min · modo=${cfg.mode} · fonte=${source.name}`);
    const tick = async () => {
      const result = await runCycle(cfg, source);
      printCycle(cfg, source, result);
      await auditCycle(cfg.auditDir, result, { mode: cfg.mode, model: cfg.llmModel, source: source.name });
    };
    await tick();
    setInterval(() => void tick(), intervalMs);
    return; // mantém o processo vivo
  }

  if (command === "ask") {
    const question = rest.join(" ").trim();
    if (!question) {
      console.error('Uso: node src/index.ts ask "sua pergunta"');
      process.exitCode = 2;
      return;
    }
    await askOnce(question);
    return;
  }

  console.error(`Comando desconhecido: ${command}\nUso: node src/index.ts [cycle|daemon|ask "pergunta"]`);
  process.exitCode = 2;
}

main().catch((err) => {
  console.error(err instanceof Error ? err.message : err);
  process.exitCode = 1;
});
