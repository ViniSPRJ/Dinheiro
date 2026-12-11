# @dinheiro/harness

> Protótipo independente. Para o fluxo integrado, veja [Dinheiro M1](../../docs/dinheiro-m1.md). Use esta CLI apenas com dados sintéticos; não aponte o daemon para a API real nem use `auto` em produção.

Harness autônomo do Dinheiro: um agente que **percebe → raciocina → age** sobre os dados
financeiros do usuário, usando um **modelo local** (OpenAI-compatible) acoplado.
Zero dependências — roda com o Node ≥ 23.6 (TypeScript nativo via type-stripping).

## Como funciona

```
┌──────────┐   snapshot    ┌──────────┐   JSON actions   ┌──────────┐
│  SOURCE  │ ────────────▶ │   LLM    │ ───────────────▶ │   AGENT  │
│ api/demo │               │ (local)  │                  │ guardrails│
└──────────┘               └──────────┘                  └────┬─────┘
                                                              │
                                                    apply / suggest
                                                              ▼
                                                      audit (JSONL)
```

1. **Perceive** — coleta um snapshot: transações (incl. sem categoria), orçamentos do mês, carteira.
2. **Reason** — o modelo local recebe o snapshot e devolve JSON com análise + ações propuestas.
3. **Act** — cada ação passa por guardrails conforme o modo; tudo é auditado em `.harness/cycles.jsonl`.

## Modos de autonomia

| Modo | Comportamento |
|---|---|
| `readonly` | Só analisa; nada além de sugestões no log |
| `suggest` (padrão) | Gera sugestões; nenhuma ação é aplicada sozinha |
| `auto` | Aplica classificação de transação com `confidence ≥ 0.85`; alertas e orçamentos **nunca** são aplicados silenciosamente |

Ações suportadas: `classify_transaction`, `create_alert`, `suggest_budget`.
O agente **nunca** sugere compra/venda ou movimentação de dinheiro (regra no system prompt + validação).

## Uso

```bash
# Um ciclo (padrão: modo suggest, fonte demo)
node src/index.ts cycle

# Daemon: ciclos agendados (HARNESS_INTERVAL_MINUTES, padrão 60)
node src/index.ts daemon

# Perguntar ao copiloto (com contexto financeiro injetado)
node src/index.ts ask "Estou estourando algum orçamento?"
```

## Configuração (env)

Copie `.env.example`. Principais variáveis:

- `HARNESS_LLM_BASE_URL` — endpoint OpenAI-compatible (padrão: `http://127.0.0.1:18084/v1`, servidor local do pi). Qualquer runtime serve: Ollama, llama.cpp, LM Studio, vLLM.
- `HARNESS_LLM_API_KEY` — chave do endpoint (se o servidor exigir).
- `HARNESS_LLM_MODEL` — ex.: `unsloth/Qwen4-35B-A3B-GGUF:UD-Q6_K_XL` (raciocínio) ou `unsloth/Inkling-2-Mini-GGUF:UD-Q8_K_XL` (rápido/barato para ciclos frequentes).
- `HARNESS_MODE` — `readonly|suggest|auto`.
- `HARNESS_API_URL` / `HARNESS_API_TOKEN` — quando definidos, a fonte passa a ser a API do Dinheiro (`/transactions`, `/budget/status`, `/investment/positions`); sem eles, dados demo.
- `HARNESS_MIN_CONFIDENCE_AUTO` — limiar de confiança para aplicação automática (padrão 0.85).

## Arquivos

- `src/config.ts` — carregamento de env
- `src/source.ts` — `DemoSource` (dados sintéticos) e `ApiSource` (HTTP)
- `src/llm.ts` — cliente OpenAI-compatible + extração tolerante de JSON
- `src/agent.ts` — ciclo perceive→reason→act, validação de ações, guardrails
- `src/audit.ts` — log append-only `.harness/cycles.jsonl`
- `src/index.ts` — CLI (`cycle` | `daemon` | `ask`)

## Roadmap

- [ ] Endpoints reais de `/budget/status` e `/investment/positions` na API (hoje o ApiSource tolera 404)
- [ ] Endpoint `PATCH /transactions/:id/category` na API para o modo auto persistir
- [ ] Notificações (push/email) para sugestões pendentes
- [ ] Tool calling nativo do modelo quando o runtime suportar (hoje: protocolo JSON)
- [ ] Testes (`node --test test/`)
