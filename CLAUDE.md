# Dinheiro no Claude Code

@AGENTS.md

As instruções compartilhadas estão em [AGENTS.md](AGENTS.md). O [README](README.md) contém o roteiro de instalação, a inicialização da API e o acesso pelo Mac. Use este guia para localizar o código antes de alterar um fluxo.

## Ao receber uma tarefa

- Se estiver como worker, confira o diretório e a branch indicados pelo coordenador. Trabalhe nos arquivos atribuídos e avise sobre dependências que exigiriam mudanças em outra área.
- Se estiver como revisor, leia o diff e os critérios de aceite. Para cada bloqueador, indique arquivo, linha, impacto e como reproduzir. Declare o que não foi executado.
- Se estiver como consultor externo, mantenha o papel consultivo. Solicite aos workers as evidências necessárias para o parecer.

## Mapa de investigação

| Pergunta | Onde começar |
| --- | --- |
| Como o Mac abre uma sessão e bloqueia os dados? | [ContentView](apps/ios/Dinheiro/ContentView.swift), [SessionStore](apps/ios/Dinheiro/SessionStore.swift), [API Swift](apps/ios/Dinheiro/Core/API.swift) e [FinanceRepository](apps/ios/Dinheiro/FinanceRepository.swift) |
| Como um documento chega à conferência? | [Leitor local](apps/ios/Dinheiro/Views/LocalStatement.swift), [prévia](apps/ios/Dinheiro/Views/StatementCSVPreview.swift), [revisão de recibos](apps/ios/Dinheiro/Core/ReceiptReview.swift) e [rotas de transações](apps/api/src/routes/transaction.routes.ts) |
| Como reproduzir um fechamento? | [Razão da API](apps/api/src/services/wealthLedger.ts), [validação no app](apps/ios/Dinheiro/Core/WealthLedger.swift), [conferência atual](apps/ios/Dinheiro/Core/LedgerProof.swift) e [decomposição cambial](apps/ios/Dinheiro/Core/ClosingChange.swift) |
| Onde fica uma tela web? | [Rotas React](apps/web/src/App.tsx), [páginas](apps/web/src/pages), [cliente HTTP](apps/web/src/services/api.ts) e [proxy Vite](apps/web/vite.config.ts) |
| Onde fica o contrato do banco? | [Schema Prisma](apps/api/prisma/schema.prisma) e [migrações](apps/api/prisma/migrations) |

## Alterações de contrato

O Express monta os roteadores em [src/index.ts](apps/api/src/index.ts). Confira o prefixo e o método em [routes](apps/api/src/routes), valide a entrada com Zod e mantenha o escopo do titular autenticado nas consultas. Ao mudar uma resposta, atualize os consumidores, os exemplos e os testes de contrato.

| Fluxo | Rotas relevantes |
| --- | --- |
| Sessão | `POST /api/auth/signup`, `POST /api/auth/login`, `POST /api/auth/refresh-token`, `POST /api/auth/logout`, `GET /api/users/me` |
| Painel e câmbio | `GET /api/analytics/dashboard`, `GET /api/analytics/cash-flow`, `GET /api/analytics/ptax/:start` |
| Conciliação | `GET /api/analytics/wealth-ledger`, `POST /api/analytics/wealth-ledger/preview` |
| Lotes bancários | `POST /api/transactions/import/preview`, `POST /api/transactions/import`, `POST /api/transactions/import/resolve`, `GET /api/transactions/import/:batchId` |

### Limites do fluxo de recibos

O PDF [Digitalizado.pdf](docs/apple/registros/recibos/Digitalizado.pdf) é reconhecido pelo hash dos bytes. A conferência começa com o exemplo em memória. A consulta opcional a `GET /api/analytics/receipt-test-history` exige ambiente de teste, titular explicitamente autorizado e domínio reservado. Se houver recusa, mantenha o erro visível. Não redirecione para o histórico pessoal nem para o serviço de extração remota.

## Validação e retorno

Ao alterar SwiftUI, execute o esquema Dinheiro. O pacote Swift cobre apenas [Core](apps/ios/Dinheiro/Core). Ao alterar a API, confira a [configuração](apps/api/src/config/index.ts) e os testes com base descartável descritos em [AGENTS.md](AGENTS.md). Para a web Vite, use o filtro `web`. O pacote `dinheiro-web` usa Next.js.

Retorne um resumo do comportamento observado, os arquivos alterados, os testes executados e qualquer pendência de validação. Preserve o escopo de commit, push e merge definido na tarefa.
