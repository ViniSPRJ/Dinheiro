# V2-07 · Persistência para o piloto

Proposta pendente de aprovação. Nada aqui está autorizado ou implementado para dados reais. Até a aprovação, usar somente dados fictícios e memória temporária. Base: [PRD 2.0, seção 6](../PRD-2.0.md) e a [continuidade de V2-06](alertas.md).

## Escopo mínimo

- Gravar apenas fechamentos sanitizados por versão, metas, premissas do titular e registros de revisão concluída.
- Não gravar extratos, documentos, recibos, prompts, respostas de IA nem valores de carteira fora dos fechamentos aprovados.
- Um titular e um ambiente privado. Persistência de documentos exige autorização própria.

## Isolamento e consentimento

- Registros separados por titular e por servidor. Trocar um deles não reaproveita nada.
- No Mac, manter o registro de acompanhamento local, cifrado e sem telemetria. Qualquer sincronização exige autorização separada.
- Alertas, adiamentos e hipóteses de V2-06 continuam temporários, salvo confirmação expressa.
- Aceite explícito e datado antes da primeira gravação, com a lista do que será gravado. Revogação imediata, sem uso para treinamento de modelos.

## Retenção, recuperação e descarte

- Prazo definido pelo titular. Até essa decisão, nenhum registro persiste além da sessão.
- Ao reabrir, reconstruir o estado só com entradas gravadas. Entrada incompleta ou de versão de fonte diferente fica marcada e não sustenta conclusão.
- Escrita com confirmação. Timeout não pode duplicar registro.
- Descarte total com confirmação, removendo os registros locais do piloto. Ao sair, limpar cache e memória temporária.
- Cópias de segurança: prazo e forma de eliminação definidos antes da aprovação.

## Critérios de teste (dados fictícios)

| Cenário | Critério de passagem |
|---|---|
| Gravação sem aceite | Recusada, nada persistido |
| Troca de titular ou servidor | Nenhum registro cruza a fronteira |
| Revogação | Novas gravações param |
| Reabertura após reinício | Estado igual ao gravado, sem alertas temporários |
| Timeout na escrita | Sem duplicata na repetição |
| Descarte | Nada restante no armazenamento local nem no cache |
| Requisição sem autenticação | Negada |

## Decisões pendentes

Validade por classe de fonte, prazo de retenção, ambiente privado, texto de consentimento e início do piloto. Sem essas decisões, esta proposta não libera gravação.

## Ensaio sintético cifrado em memória no Mac

**Entrada no Mac.** Em **Visão geral → Painel semanal → Ensaio de persistência** (`⇧⌘E`), o protótipo sintético exercita o contrato acima sobre um cofre cifrado **exclusivamente em memória (RAM)**, com AES-256-GCM e dados autenticados adicionais (AAD) vinculados a `(titular @example.invalid, servidor HTTPS)`. Nenhum arquivo é gravado em disco real e nada é enviado à rede. Fechar a folha, bloquear ou encerrar a sessão descarta o cofre em memória.

**Escopo restrito no ensaio.** O cofre sintético grava apenas fechamentos sanitizados por versão, metas/premissas e registros de revisão concluída. Rejeita CPF sem máscara e omite da serialização cifrada os alertas e hipóteses temporárias de V2-06.

**Roteiro dos 7 critérios no Mac.** Cada linha reproduz um cenário da tabela de critérios acima, com dados fictícios. A coluna `Resultado observado` registra a conferência automatizada de 18/12/2026 (AppKit sobre HTTPS privado); a interação manual pela GUI permanece pendente.

| Cenário | Ação no ensaio | Resultado esperado | Resultado observado |
|---|---|---|---|
| Gravação sem aceite | Tentar gravar sem aceite explícito e datado | Recusada, nada persistido no cofre | Recusada com a mensagem "Aceite explícito obrigatório. Nada foi gravado." (conferência AppKit/HTTPS privado em 18/12/2026). |
| Troca de titular ou servidor | Trocar o titular ou o servidor após uma gravação | Nenhum registro cruza a fronteira | Trocas de `owner` e `server` em `PilotPersistenceModel` mostraram partição isolada sem cruzamento (conferência AppKit/HTTPS privado em 18/12/2026); opacidade do ciphertext AES-256-GCM e AAD cobertas em `PilotStoreTests`. |
| Revogação | Revogar o consentimento e tentar nova gravação | Novas gravações param | `revokeConsent()` bloqueou gravação seguinte com "Consentimento revogado. Novas gravações bloqueadas." e manteve `discard()` funcional (conferência AppKit/HTTPS privado em 18/12/2026). |
| Reabertura após reinício simulado | Acionar "Simular reinício do app" para reabrir o cofre em memória (com ou sem nova versão de fonte e data futura) | Estado igual ao gravado, sem alertas temporários; versão obsoleta ou expirada marcada e sem sustentar conclusão | `restart()` restaurou 1 fechamento, 1 meta e 1 revisão com 0 alertas temporários; `staleSource = true` e `asOf = 2027-02-20` marcaram `sustainsConclusion == false` (conferência AppKit/HTTPS privado em 18/12/2026). Acionamento visual pendente. |
| Timeout na escrita | Simular timeout e repetir a escrita com o mesmo `requestID` | Sem duplicata na repetição | `timeoutRetry()` retornou `alreadyCommitted` mantendo 1 fechamento, sem duplicata (conferência AppKit/HTTPS privado em 18/12/2026). |
| Descarte total | Descartar com confirmação | Registros do piloto removidos, sem resíduo no cofre ou no cache, e outras partições preservadas | `discard()` limpou a partição de `titular-a` (`hasCiphertext == false`) e preservou a partição de `titular-b` (`hasCiphertext == true`, 1 meta) (conferência AppKit/HTTPS privado em 18/12/2026). Confirmação visual pendente. |
| Requisição sem autenticação | Enviar requisição sem credencial | Negada | `storeA.lock()` invalidou `repoA.isSessionActive`, ocultou imediatamente as coleções e negou `writeRecords()` com "Requisição negada: sessão não autenticada."; `storeA.signOut()` e `storeB.signOut()` expiraram a sessão HTTPS (conferência AppKit/HTTPS privado em 18/12/2026). |

**Bloqueio mantido.** O ensaio em memória não grava em disco, não usa dados reais e **não** libera a persistência do piloto nem o piloto de seis semanas. Enquanto as decisões pendentes listadas acima (validade por classe de fonte, prazo de retenção, ambiente privado, texto de consentimento e início do piloto) não forem tomadas, esta proposta não autoriza gravação de dados reais.

### Resultados automatizados no Mac em 18/12/2026

- **SwiftPM (`swift test --package-path apps/ios`)**: 684 testes em 23 suítes aprovados (incluindo os 10 casos de `PilotStoreTests.swift` cobrindo recusa sem aceite, isolamento por `(titular, servidor)` e AAD AES-256-GCM, revogação e categorias consentidas, reabertura sem alertas temporários, timeout idempotente e conflito de `requestID`, descarte total preservando outras partições, negação sem autenticação, saúde de fechamentos incompletos/expirados/obsoletos e rejeição de CPF sem máscara).
- **Xcode macOS (`xcodebuild -scheme Dinheiro -destination 'platform=macOS' test`)**: 786 testes em 30 suítes aprovados (incluindo os 4 testes de `PilotPersistenceSessionTests` exercitando `PilotPersistenceModel` com `SessionStore` real — bloqueio imediato, logout/limpeza, fluxo ponta a ponta dos 7 critérios e layout de `PilotPersistencePanel` e `WeeklyPanel` em `NSHostingView` 800×680).
- **Build Release macOS (`CODE_SIGNING_ALLOWED=NO`)**: concluído com sucesso (`** BUILD SUCCEEDED **`).
- **Pendente fora desta verificação automatizada**: execução manual dos 7 critérios pela GUI (`⇧⌘E`), conferência interativa com VoiceOver, decisões pendentes do piloto (validade real por fonte, prazo de retenção, ambiente privado, texto de consentimento, política de backup) e aprovação para gravar dados reais ou iniciar o piloto de seis semanas.

### Conferência com servidor privado HTTPS em 18/12/2026

Os sete critérios rodaram diretamente em `MacConferenciaRoteirosTests` sobre `PilotPersistenceModel` ligado a `FinanceRepository(session: storeA)` autenticado no servidor privado HTTPS local de `scripts/private-https-hml.sh` (TLSv1.3 observado `0x0304`, CA efêmera, `/api/auth/signup` bloqueado com 403 e PostgreSQL 17.12 descartável em socket Unix). A opacidade do ciphertext AES-256-GCM e o layout `NSHostingView` seguem cobertos por `PilotStoreTests` e `PilotPersistenceSessionTests`. O cofre permaneceu apenas em memória; nenhuma gravação em disco real foi feita.

**Validado:** automação AppKit dos sete critérios sobre `PilotPersistenceModel` vinculado à sessão TLSv1.3 real (recusa sem aceite, isolamento titular/servidor, revogação, `restart()` sem alertas e com `staleSource`/retenção expirada, `timeoutRetry()` idempotente, descarte preservando outra partição e bloqueio imediato no `storeA.lock()`).

**Pendente:** interação manual pela GUI (`⇧⌘E`), escuta do VoiceOver falado, decisões do piloto (validade real por fonte, prazo de retenção, ambiente privado, texto de consentimento, política de backup e início do piloto), persistência em disco real, iPhone e iPad em aparelho físico, decisões de produto, assinatura Apple Developer e as seis semanas reais de piloto. Esta nota não autoriza gravação de dados reais nem o piloto (ver [PRD 2.0, seção 6](../PRD-2.0.md#6-validação-e-decisão-de-continuidade)).
