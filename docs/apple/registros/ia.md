# F01 · Contrato da demonstração do copiloto

Candidato para revisão após B12, conforme [PRD §4.1](../PRD.md#41-copiloto-financeiro-no-mac). Os agentes usados para desenvolver o Dinheiro não participam da experiência do cliente. [AdvisorPreview](../../../apps/ios/Dinheiro/Views/AdvisorPreview.swift) começa desligado, cria um escopo fictício em memória e não recebe sessão financeira, documentos, credenciais ou dados da carteira. Fechar encerra a demonstração. Nenhum botão envia requisições.

O [M1](../../dinheiro-m1.md#dados-e-inferência) mantém o contrato próprio de [escolha do foco](../../../apps/api/src/services/portfolioHarness/providers.ts). O modelo privado usa loopback e a rota externa permite só uma pergunta genérica sobre carteira fictícia, com reserva prévia. A checagem opcional do OpenSwarm em loopback é separada. Os modos abaixo são uma proposta para o copiloto.

| Modo | Passo autorizado | Falha ou recusa |
|---|---|---|
| Local | Rever agregados e confirmar GLM ou Qwen em destino privado. | Exibir indisponibilidade e aguardar nova iniciativa local. |
| Nuvem | Rever a cada vez a finalidade, os campos e valores, o destino, o modelo, o preço máximo e ambos os saldos. Confirmar uma única análise simulada. | Cancelar não reserva nem registra. Timeout após aceite preserva a reserva. |
| Híbrido | Começar no Mac. Só oferecer segunda análise após explicação local válida e mediante nova confirmação. | Preservar a explicação local. Nenhuma falha aciona outro provedor. |

## Fronteiras e dados

O [contrato de demonstração](../../../apps/ios/Dinheiro/Core/AdvisorContext.swift) usa uma composição fixa de 12/12/2026. Somente os inteiros `rendaFixaPct = 60` e `acoesPct = 40` são projetados após aprovação. A data de corte fica na interface. A prévia pode existir em memória antes da confirmação. Os IDs efêmeros de usuário, servidor, sessão e revisão são controles internos. Não são enviados. Uma alteração de modo, modelo, destino ou cenário descarta a prévia. Uma sessão diferente descarta o contexto. Reabrir a folha reinicia a simulação, inclusive os saldos fictícios.

Para uma versão conectada, o backend deve validar a identidade e reconstituir a lista positiva de agregados, exigir cobertura completa e conferir a soma dos pesos. Rejeitar chaves extras, nomes, posições individuais, credenciais, documentos, transações, texto livre e divergência do conteúdo aprovado. Vincular a autorização descartável ao usuário, servidor, sessão, conteúdo, finalidade, destino, preço e modelo. Revogar na troca de contexto ou bloqueio. A saída permitida é uma explicação curta, sem ações, marcada com modelo, corte e limitações. Rejeitar conteúdo inválido, instruções de execução e respostas truncadas. Saldos, BRL/USD e cobertura continuam calculados pelo app.

## Rede futura e orçamento

- Mac com serviço no próprio dispositivo pode usar loopback autenticado. Para M5 ou M4 remoto, consultar o catálogo de destinos privados permitido pelo administrador. Exigir Tailscale com identidade e acesso restrito, HTTPS válido e validação do host e do modelo antes de liberar. Não aceitar redirecionamento nem endereço arbitrário do usuário.
- iPad e iPhone usam o servidor privado autenticado via HTTPS, com roteamento no backend para o Mac aprovado. Loopback nesses dispositivos aponta para o próprio dispositivo. Sem o Mac, preservar a consulta financeira e apresentar a indisponibilidade local. Nenhuma porta pública. Credenciais de nuvem ficam no backend.
- A demonstração usa centavos inteiros de USD, com exemplos de 6 diários, 10 mensais e 2 por chamada externa. Não representam tarifas ou limites aprovados. O histórico mostra apenas data, rota, modelo, estado e reserva. Limpá-lo preserva os saldos da simulação aberta.
- Antes de uso real, manter no backend um registro de reservas independente do histórico, isolado por usuário, servidor e período. Operação única em micros de USD com bloqueio dos dois saldos, verificação do preço máximo, consumo da autorização e reserva diária e mensal na mesma transação. Não aceitar preço ou limite ausente. No último saldo, só uma solicitação pode vencer. Após timeout não liberar a reserva nem repetir. Proposta de calendário civil em America/Sao_Paulo com data de aceite do servidor. Ao mudar o dia, iniciar novo saldo diário mantendo o mensal. Ao mudar o mês, iniciar ambos sem apagar registros anteriores.

**Decisão.** Manter simulação até validar destinos, consentimento, limites de preço e latência, fuso, retenção, cobertura, controles concorrentes e revisão de privacidade. A conexão com dados reais depende de autorização explícita. Ver [roteiro de ensaio](piloto-ia.md).
