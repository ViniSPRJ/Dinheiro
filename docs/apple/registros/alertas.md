# V2-06 · Ensaio de alerta semanal no Mac

Abra **Visão geral → Painel semanal → Acompanhar alertas semanais** junto à meta de viagem. A data avança apenas pelo botão **Avançar**. Cada abertura cria uma sequência fictícia em memória para um titular, servidor, meta e regra fixos. Não há notificações de sistema, gravação, consulta de contas ou movimentação de dinheiro.

| Fechamento de 2026 | Evidência do exemplo | Resultado esperado |
|---|---|---|
| 31/01 | Reserva de R$ 400 e seis aportes de R$ 700 a R$ 1.000 | A faixa chega a R$ 6.400. Há incerteza e nenhum alerta financeiro |
| 07/02 | Aporte máximo passa a R$ 900 | Novo alerta. Mesmo no melhor cenário, faltam R$ 600 |
| 14/02 | Mesmo saldo e mesmas datas futuras | Persiste o mesmo alerta. Se adiado, reabre no vencimento. Se dispensado, permanece dispensado |
| 21/02 | Reserva sem confirmação | Suspender a avaliação e mostrar a última data válida, 14/02 |
| 28/02 | R$ 400 confirmados, cinco datas futuras | Reabrir pela mudança da falta mínima para R$ 1.500 |
| 07/03 | Reserva confirmada de R$ 2.900 | Resolver com nova evidência. Cinco aportes de R$ 700 já completam R$ 6.400 |

Em **Como calculamos**, confira a origem da insuficiência na faixa final. A base usa R$ 800 por mês. A capacidade de aumentar o aporte permanece desconhecida. Simular mais dois meses altera somente a hipótese e mantém o vencimento original e o alerta. A hipótese é descartada ao avançar.

No ensaio, qualquer mudança na falta mínima representa mudança material. Repita a sequência dispensando o alerta em 07/02. Depois adie em 14/02 em uma nova sequência e confira que a ausência da reserva em 21/02 tem precedência sobre o vencimento do adiamento. **Reiniciar ensaio** ou fechar e reabrir restaura 31/01.

A [regra de cobertura](../../../apps/ios/Dinheiro/Core/GoalAlertEvidence.swift) e a [sequência](../../../apps/ios/Dinheiro/Core/GoalAlertDemo.swift) têm [testes de cálculo](../../../apps/ios/Tests/GoalAlertEvidenceTests.swift) e [transições](../../../apps/ios/Tests/GoalAlertDemoTests.swift). O ensaio não conta como seis semanas de piloto. Permanecem pendentes a integração com fechamentos autenticados, o aceite de isolamento entre sessões e a política de persistência.
