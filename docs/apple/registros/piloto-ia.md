# F04 · Roteiro isolado do copiloto

Proposta condicionada à revisão de F03 e ao [contrato F01](ia.md). Nenhuma inferência real. Usar dados fictícios, bloquear tráfego do ensaio e testar com respostas fixas. Uma conexão de saída ou uma alteração financeira interrompe o piloto. As medições devem conter somente cenário, duração e resultado, sem valores de carteira, prompts, identificadores ou respostas.

## Exercícios na prévia

Abrir a demonstração desligada, ativar e conferir data, limitações e modelo. Para cada cenário, verificar no Mac por teclado e VoiceOver que estado e botões são distinguíveis. Fechar deve devolver a navegação financeira. Os saldos de custo abaixo são fictícios.

| Entrada ou ação | Critério de passagem |
|---|---|
| Local, GLM, Mac indisponível | Mensagem de indisponibilidade e opção local de tentar de novo. Nenhuma troca de rota. |
| Dados incompletos | Mostrar a lacuna de cobertura sem confirmação nem reserva. |
| Nuvem, cancelar antes do aceite | Prévia com campos, destino, modelo, custo e dois saldos. Cancelar mantém histórico e saldos intactos. |
| Híbrido, análise local válida | Oferecer uma segunda análise. Cancelar mantém o texto local. Aceitar mostra o modelo externo e debita uma única reserva dos dois limites. |
| Troca de modelo durante a prévia | Ocultar a confirmação anterior e exigir nova revisão. A aprovação anterior não é reutilizável. |
| Resposta vazia ou ordem sugerida | Mostrar indisponibilidade ou recusa, sem ação financeira, ferramenta ou chamada adicional. |
| Tempo esgotado na nuvem | Exibir erro e manter a reserva de 2 centavos de USD. Sem repetição automática. |
| Três simulações externas seguidas | Saldo diário passa de normal para próximo do limite e esgotado. Limpar histórico não recupera orçamento. Análise local continua disponível. |

## Ensaios antes de conectar qualquer provedor

Executar com transporte falso e relógio controlado. Os cenários abaixo exigem infraestrutura adicional e não comprovam comportamento do backend atual.

| Entrada sintética | Critério de passagem |
|---|---|
| Mac em loopback, iPad ou iPhone com destino privado M5 ou M4 simulado | Somente o destino autorizado é selecionável. Identidade divergente, certificado inválido e redirecionamento são recusados. |
| Rede ausente, resposta interrompida ou inválida | Informar falha, manter consulta, não tentar outro modelo e não exibir texto parcial. |
| Provedor recusa ou entrada solicita execução de ordem | Mostrar recusa clara, sem executar, reenviar ou transformar instruções em comandos. |
| Troca de usuário, servidor ou sessão após a prévia | Bloquear aprovação antiga, não revelar resposta, histórico ou preferências anteriores. |
| Texto livre, campo extra ou limite de tamanho excedido por um byte | Rejeitar antes da reserva. Não registrar conteúdo. |
| Sem preço, sem teto, saldo diário ou mensal insuficiente | Zero envios externos e zero novas reservas. Local permanece utilizável. |
| Duas confirmações simultâneas com saldo para uma | Uma reserva atômica e uma chamada simulada. A tentativa concorrente recebe recusa. |
| Mudança de dia, depois de mês, no fuso aprovado | Reiniciar apenas o período vencido. Preservar reservas antigas e impedir reutilização de aprovação. |
| Atraso acima do limite acordado após reserva | Encerrar uma vez com mensagem, sem liberar a reserva ou repetir. |

**Verificação inicial.** A suíte de [F02](../../../apps/ios/Tests/AdvisorContextTests.swift) cobre os campos permitidos, consumo único, recusa, escopos, cobertura, falhas e limites isolados. O teste visual e as rotas remotas exigem evidência separada. Este roteiro não certifica a experiência com VoiceOver ou a concorrência de um serviço real.

**Decisão.** Bloquear inferência conectada. Definir limites de latência e de tamanho por rota, preço máximo, orçamento diário e mensal, calendário, proteção dos dados e destinos permitidos antes de decidir avançar. Não usar os exemplos visuais como tarifas.
