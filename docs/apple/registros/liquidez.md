# V2-04 e V2-05 · Liquidez e reserva autenticada de teste no Mac

## Entrada no Mac

Em **Visão geral → Liquidez → Liquidez autenticada** (`⇧⌘L`), a folha consulta `GET /api/analytics/liquidity-test-preview` em modo somente leitura. A consulta exige `NODE_ENV=test`, `DINHEIRO_LIQUIDITY_TEST_USER_ID`, titular `@example.invalid` e `DINHEIRO_LIQUIDITY_TEST_SNAPSHOT`. A demonstração isolada continua disponível separadamente, com valores fictícios em memória.

Fechar, bloquear ou sair descarta tudo. Nada é gravado no servidor.

## Regras do cálculo

- **Disponibilidade imediata** = soma das contas líquidas (`CHECKING`, `SAVINGS`, `CASH`) na moeda de origem, menos as reservas comprometidas com outras metas. Cada reserva é validada por conta, para nunca exceder o saldo nem contar a mesma reserva duas vezes.
- **Despesas essenciais** são somadas em centavos inteiros da moeda de origem, excluindo transferências internas e gastos não essenciais.
- **Média mensal**: a média positiva é arredondada **uma única vez para cima ao centavo**, por divisão inteira exata, antes de calcular cobertura e meta. Exemplo: R$ 120.000,01 em 3 meses → R$ 40.000,01/mês.
- **Barra**: limitada a 100%, preservando os meses efetivos.
- **Lacuna** = `max(0, meta − disponível)`.
- **Revisão de classificação** em memória: cada entrada alterna entre `Essencial`, `Não essencial` e `Transferência interna`, e pode ser restaurada ao original. Nada é enviado ao servidor.
- **Pendências**: histórico incompleto (mês pendente), média nula, `coverageReady == false` ou `issues` suspendem o diagnóstico e explicam a pendência.
- **Câmbio**: PTAX ausente ou fora da data `asOf` bloqueia apenas a conversão de exibição. O cálculo independente na moeda de origem é preservado.

## Roteiro de verificação no Mac

| Ação | Resultado esperado | Resultado observado |
|---|---|---|
| 1. Abrir Liquidez autenticada (`⇧⌘L`) com o ambiente de teste válido | Consulta somente leitura concluída; disponível, média e cobertura aparecem na moeda de origem | |
| 2. Cancelar a consulta e tentar novamente | O cancelamento não grava nada; a nova tentativa refaz a leitura | |
| 3. Conferir a reserva disponível | Disponível = contas líquidas menos reservas por conta, sem contar reserva duas vezes e sem exceder o saldo | |
| 4. Conferir o arredondamento: R$ 120.000,01 ÷ 3 meses | Orçamento mensal de R$ 40.000,01, arredondado uma única vez para cima ao centavo | |
| 5. Abrir **Como calculamos** | Valores de origem, janela, exclusões, cobertura, data e câmbio são exibidos | |
| 6. Revisar a classificação de uma entrada e restaurar | Alternância entre `Essencial`, `Não essencial` e `Transferência interna` recalcula em memória; restaurar volta ao original | |
| 7. Reduzir a meta | Barra limitada a 100% com meses efetivos preservados; lacuna = `max(0, meta − disponível)` | |
| 8. Testar com PTAX ausente ou fora da data `asOf` | Bloqueia apenas a conversão; a moeda de origem e o cálculo independente são mantidos | |
| 9. Testar histórico incompleto (mês pendente) ou média nula | Diagnóstico suspenso e pendência explicada; conclusões dependentes não aparecem | |
| 10. Bloquear ou encerrar a sessão, e simular HTTP 403 | Sessão expirada gera `APIError.expired`; acesso negado gera `APIError.forbidden`; escolhas descartadas, nada gravado | |

## Limites preservados

- Somente perfil sintético de teste, com titular `@example.invalid`.
- Memória temporária, sem gravação nem persistência.
- Sem ensaio manual de VoiceOver.
- Pendentes: B12 e o piloto de seis semanas do [PRD 2.0](../PRD-2.0.md#6-validação-e-decisão-de-continuidade).
- A demonstração e o ensaio autenticado de teste não liberam o painel real nem o piloto.

## Resultados automatizados no Mac em 18/12/2026

Sobre a base `84ba123`, passaram **674 testes SwiftPM em 23 suítes** (incluindo 27 casos novos em duas suítes de `LiquiditySnapshotTests.swift`: `Validação da Liquidez autenticada` e `Cálculo e revisão de Liquidez`), **772 testes no Xcode para Mac arm64 em 29 suítes** (incluindo 8 casos em `LiquiditySessionTests.swift` cobrindo sessão autenticada, isolamento, PTAX ausente, reclassificação e renderização em `NSHostingView`) e a compilação **Release arm64 sem assinatura** (`CODE_SIGNING_ALLOWED=NO`). Na API, `lint` e `build` passaram sem erros, e `test` aprovou **171 testes em 20 arquivos** (incluindo 15 casos em `liquidityPreview.test.ts`; 8 arquivos / 11 testes de integração com PostgreSQL descartável permaneceram ignorados sem as flags de banco descartável).

Os testes automatizados cobriram a rota exclusiva `GET /api/analytics/liquidity-test-preview` (401 sem token com `Cache-Control: no-store`, 403 sem `DINHEIRO_LIQUIDITY_TEST_USER_ID`, produção ou domínio inválido, 409 em snapshot inválido ou mês corrente marcado como completo antes do último dia civil, 200 com `Cache-Control: no-store`, versão SHA-256 e `owner` omitido), a validação estrita no cliente (`LiquiditySnapshot.validated()`), o arredondamento uma única vez para cima ao centavo (`R$ 120.000,01 ÷ 3 = R$ 40.000,01`), dedução de compromissos por conta sem dupla contagem, barra limitada a 100% preservando meses efetivos, reclassificação em memória com restauração, PTAX ausente ou fora da data `asOf` bloqueando apenas a conversão e preservando o cálculo na moeda de origem (com evidências de **Como calculamos** sempre na moeda de origem), suspensão por mês incompleto ou média nula, teto `2^46` com erro explícito de overflow, isolamento ao bloquear/sair (`APIError.expired`) e HTTP 403 (`APIError.forbidden`).

A coluna **Resultado observado** do roteiro acima permanece vazia para conferência manual interativa no Mac (abertura pelo atalho `⇧⌘L`, cancelamento visual, alternância de classificação na GUI e escuta do VoiceOver). Não houve servidor real, gravação nem início do piloto.
