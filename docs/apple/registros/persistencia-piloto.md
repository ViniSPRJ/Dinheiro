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

**Roteiro dos 7 critérios no Mac.** Cada linha reproduz um cenário da tabela de critérios acima, com dados fictícios. A coluna `Resultado observado` fica em branco até o coordenador conferir o ensaio.

| Cenário | Ação no ensaio | Resultado esperado | Resultado observado |
|---|---|---|---|
| Gravação sem aceite | Tentar gravar sem aceite explícito e datado | Recusada, nada persistido no cofre | |
| Troca de titular ou servidor | Trocar o titular ou o servidor após uma gravação | Nenhum registro cruza a fronteira | |
| Revogação | Revogar o consentimento e tentar nova gravação | Novas gravações param | |
| Reabertura após reinício simulado | Acionar "Simular reinício do app" para reabrir o cofre em memória (com ou sem nova versão de fonte e data futura) | Estado igual ao gravado, sem alertas temporários; versão obsoleta ou expirada marcada e sem sustentar conclusão | |
| Timeout na escrita | Simular timeout e repetir a escrita com o mesmo `requestID` | Sem duplicata na repetição | |
| Descarte total | Descartar com confirmação | Registros do piloto removidos, sem resíduo no cofre ou no cache, e outras partições preservadas | |
| Requisição sem autenticação | Enviar requisição sem credencial | Negada | |

**Bloqueio mantido.** O ensaio em memória não grava em disco, não usa dados reais e **não** libera a persistência do piloto nem o piloto de seis semanas. Enquanto as decisões pendentes listadas acima (validade por classe de fonte, prazo de retenção, ambiente privado, texto de consentimento e início do piloto) não forem tomadas, esta proposta não autoriza gravação de dados reais.

### Resultados automatizados no Mac em 18/12/2026

- **SwiftPM (`swift test --package-path apps/ios`)**: 684 testes em 23 suítes aprovados (incluindo os 10 casos de `PilotStoreTests.swift` cobrindo recusa sem aceite, isolamento por `(titular, servidor)` e AAD AES-256-GCM, revogação e categorias consentidas, reabertura sem alertas temporários, timeout idempotente e conflito de `requestID`, descarte total preservando outras partições, negação sem autenticação, saúde de fechamentos incompletos/expirados/obsoletos e rejeição de CPF sem máscara).
- **Xcode macOS (`xcodebuild -scheme Dinheiro -destination 'platform=macOS' test`)**: 786 testes em 30 suítes aprovados (incluindo os 4 testes de `PilotPersistenceSessionTests` exercitando `PilotPersistenceModel` com `SessionStore` real — bloqueio imediato, logout/limpeza, fluxo ponta a ponta dos 7 critérios e layout de `PilotPersistencePanel` e `WeeklyPanel` em `NSHostingView` 800×680).
- **Build Release macOS (`CODE_SIGNING_ALLOWED=NO`)**: concluído com sucesso (`** BUILD SUCCEEDED **`).
- **Pendente fora desta verificação automatizada**: execução manual dos 7 critérios no Mac com preenchimento da coluna `Resultado observado`, conferência interativa com VoiceOver, decisões pendentes do piloto (validade real por fonte, prazo de retenção, ambiente privado, texto de consentimento, política de backup) e aprovação para gravar dados reais ou iniciar o piloto de seis semanas.
