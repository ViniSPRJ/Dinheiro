import { appendFile, mkdir } from "node:fs/promises";
import { join } from "node:path";
import type { CycleResult } from "./agent.ts";

/** Log de auditoria append-only: todo ciclo do agente fica registrado. */
export async function auditCycle(auditDir: string, result: CycleResult, meta: { mode: string; model: string; source: string }): Promise<string> {
  await mkdir(auditDir, { recursive: true });
  const file = join(auditDir, "cycles.jsonl");
  const entry = {
    ts: new Date().toISOString(),
    mode: meta.mode,
    model: meta.model,
    source: meta.source,
    ok: result.ok,
    analysis: result.analysis,
    suggestions: result.suggestions.map((s) => ({ ...s.action, applied: s.applied })),
    error: result.error,
  };
  await appendFile(file, JSON.stringify(entry) + "\n", "utf8");
  return file;
}
