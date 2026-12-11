export interface HarnessConfig {
  llmBaseUrl: string;
  llmApiKey?: string;
  llmModel: string;
  mode: "readonly" | "suggest" | "auto";
  apiUrl?: string;
  apiToken?: string;
  intervalMinutes: number;
  maxActionsPerCycle: number;
  minConfidenceAuto: number;
  auditDir: string;
  llmTimeoutMs: number;
}

export function loadConfig(env: NodeJS.ProcessEnv = process.env): HarnessConfig {
  const mode = (env.HARNESS_MODE ?? "suggest") as HarnessConfig["mode"];
  if (!["readonly", "suggest", "auto"].includes(mode)) {
    throw new Error(`HARNESS_MODE inválido: ${mode} (use readonly|suggest|auto)`);
  }
  const apiUrl = env.HARNESS_API_URL?.trim();
  return {
    llmBaseUrl: (env.HARNESS_LLM_BASE_URL ?? "http://127.0.0.1:18084/v1").replace(/\/$/, ""),
    llmApiKey: env.HARNESS_LLM_API_KEY?.trim() || undefined,
    llmModel: env.HARNESS_LLM_MODEL ?? "unsloth/Qwen4-35B-A3B-GGUF:UD-Q6_K_XL",
    mode,
    apiUrl: apiUrl || undefined,
    apiToken: env.HARNESS_API_TOKEN?.trim() || undefined,
    intervalMinutes: Number(env.HARNESS_INTERVAL_MINUTES ?? 60),
    maxActionsPerCycle: Number(env.HARNESS_MAX_ACTIONS_PER_CYCLE ?? 10),
    minConfidenceAuto: Number(env.HARNESS_MIN_CONFIDENCE_AUTO ?? 0.85),
    auditDir: env.HARNESS_AUDIT_DIR ?? ".harness",
    llmTimeoutMs: Number(env.HARNESS_LLM_TIMEOUT_MS ?? 180_000),
  };
}
