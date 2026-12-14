# V2-05 · Simulação de uma meta no Mac

Em **Planejamento → Simular meta de viagem**, o exemplo começa em 31/01/2026 com R$ 400 reservados dentro da conta, objetivo de R$ 6.400 e rendimento zero. O saldo reservado entra apenas uma vez. O simulador não lê contas, não altera metas e não envia instruções de pagamento.

## Roteiro de conferência

1. Confira seis aportes até 31/07. A R$ 800 por mês, o saldo chega a R$ 5.200. Faltam R$ 1.200. Entre R$ 700 e R$ 1.000 mensais, a faixa final vai de R$ 4.600 a R$ 6.400. O resultado é incerto. Os limites representam hipóteses informadas, sem estimativa de probabilidade.
2. Escolha **Tabela**. Compare os saldos e as datas com o gráfico. O dia 31 passa a 28 em fevereiro e volta a 31 em março. Desmarque a comparação para ver só a base.
3. Escolha **6 × R$ 1.000**. O aporte mensal cobre a lacuna de R$ 6.000 em seis meses. A capacidade de pagar continua desconhecida.
4. Escolha **8 × até R$ 800**. Oito parcelas integrais projetam R$ 6.800. Para parar exatamente na meta, bastam sete de R$ 800 e a última de R$ 400 em 30/09. Outra opção matemática é dividir R$ 6.000 em oito parcelas iguais de R$ 750.
5. Use **Restaurar** ou feche e reabra a simulação. A meta inicial permanece intacta.

## Limites e testes

O [calendário](../../../apps/ios/Dinheiro/Core/GoalSchedule.swift) exclui datas já pagas e aceita até 600 meses de distância. O [motor](../../../apps/ios/Dinheiro/Core/GoalSimulation.swift) espera que a reserva já inclua os valores realizados. Exige uma única meta vinculada à reserva e moedas coincidentes. Arredonda o aporte necessário para cima ao centavo e para quando a lacuna chega a zero.

Os testes de [datas](../../../apps/ios/Tests/GoalScheduleTests.swift) e [projeção](../../../apps/ios/Tests/GoalSimulationTests.swift) cobrem prazos vencidos, reserva compartilhada, ausência de moeda, capacidade desconhecida e ajuste de centavos. A ligação a metas autenticadas depende de comprovar a moeda, a reserva e a disponibilidade de caixa. O exemplo não substitui o cálculo atual da API e não emite alertas.
