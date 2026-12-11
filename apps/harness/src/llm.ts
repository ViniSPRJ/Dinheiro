import type { HarnessConfig } from "./config.ts";

export interface ChatMessage {
  role: "system" | "user" | "assistant";
  content: string;
}

/**
 * Cliente OpenAI-compatible mínimo (chat/completions).
 * Funciona com o servidor local do pi, Ollama, llama.cpp, LM Studio, vLLM.
 */
export async function chat(cfg: HarnessConfig, messages: ChatMessage[], opts: { json?: boolean } = {}): Promise<string> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), cfg.llmTimeoutMs);
  try {
    const res = await fetch(`${cfg.llmBaseUrl}/chat/completions`, {
      method: "POST",
      signal: controller.abort(),
      headers: {
        "Content-Type": "application/json",
        ...(cfg.llmApiKey ? { Authorization: `Bearer ${cfg.llmApiKey}` } : {}),
      },
      body: JSON.stringify({
        model: cfg.llmModel,
        messages,
        temperature: 0.2,
        ...(opts.json ? { response_format: { type: "json_object" } } : {}),
      }),
    });
    if (!res.ok) {
      const body = await res.text().catch(() => "");
      throw new Error(`LLM HTTP ${res.status}: ${body.slice(0, 300)}`);
    }
    const data = (await res.json()) as { choices?: { message?: { content?: string } }[] };
    const content = data.choices?.[0]?.message?.content;
    if (typeof content !== "string") throw new Error("Resposta LLM sem content");
    return content;
  } finally {
    clearTimeout(timer);
  }
}

/** Extrai JSON de uma resposta de modelo (tolerante a cercas de código e texto extra). */
export function extractJson<T>(text: string): T {
  const cleaned = text.trim().replace(/^```(?:json)?\s*/i, "").replace(/\s*```$/, "");
  try {
    return JSON.parse(cleaned) as T;
  } catch {
    // tenta achar o primeiro objeto/array balanceado
    const start = cleaned.search(/[[{]/);
    if (start === -1) throw new Error("Nenhum JSON na resposta do modelo");
    const open = cleaned[start];
    const close = open === "{" ? "}" : "]";
    let depth = 0;
    for (let i = start; i < cleaned.length; i++) {
      if (cleaned[i] === open) depth++;
      else if (cleaned[i] === close) {
        depth--;
        if (depth === 0) return JSON.parse(cleaned.slice(start, i + 1)) as T;
      }
    }
    throw new Error("JSON incompleto na resposta do modelo");
  }
}
