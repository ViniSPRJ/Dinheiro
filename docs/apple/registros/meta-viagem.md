# V2-05 · Simulação de uma meta no Mac

Em **Planejamento → Simular meta de viagem**, o exemplo começa em 31/01/2026 com R$ 400 reservados dentro da conta, objetivo de R$ 6.400 e rendimento zero. O saldo reservado entra apenas uma vez. O simulador não lê contas, não altera metas e não envia instruções de pagamento.

## Roteiro de conferência

1. Confira seis aportes até 31/07. A R$ 800 por mês, o saldo chega a R$ 5.200. Faltam R$ 1.200. Entre R$ 700 e R$ 1.000 mensais, a faixa final vai de R$ 4.600 a R$ 6.400. O resultado é incerto. Os limites representam hipóteses informadas, sem estimativa de probabilidade.
2. Escolha **Tabela**. Compare os saldos e as datas com o gráfico. O dia 31 passa a 28 em fevereiro e volta a 31 em março. Desmarque a comparação para ver só a base.
3. Escolha **6 × R$ 1.000**. O aporte mensal cobre a lacuna de R$ 6.000 em seis meses. A capacidade pessoal permanece desconhecida. No orçamento fictício, o saldo livre de R$ 800 fica abaixo de R$ 1.000.
4. Escolha **8 × até R$ 800**. Oito parcelas integrais projetam R$ 6.800. Para parar exatamente na meta, bastam sete de R$ 800 e a última de R$ 400 em 30/09. Outra opção matemática é dividir R$ 6.000 em oito parcelas iguais de R$ 750.
5. Use **Restaurar** ou feche e reabra a simulação. A meta inicial permanece intacta.

## Limites e testes

O [calendário](../../../apps/ios/Dinheiro/Core/GoalSchedule.swift) exclui datas já pagas e aceita até 600 meses de distância. O [motor](../../../apps/ios/Dinheiro/Core/GoalSimulation.swift) espera que a reserva já inclua os valores realizados. Exige uma única meta vinculada à reserva e moedas coincidentes. Arredonda o aporte necessário para cima ao centavo e para quando a lacuna chega a zero.

Os testes de [datas](../../../apps/ios/Tests/GoalScheduleTests.swift) e [projeção](../../../apps/ios/Tests/GoalSimulationTests.swift) cobrem prazos vencidos, reserva compartilhada, ausência de moeda, capacidade desconhecida e ajuste de centavos. O exemplo local funciona sem autenticação adicional e permanece separado do fluxo de teste abaixo. O exemplo não substitui o cálculo atual da API e não emite alertas.

## V2-05c · Orçamento da viagem

Escolha **Orçamento** para comparar os dois planos com o [fluxo previsto do exemplo](../../../apps/ios/Dinheiro/Core/TripBudget.swift). De fevereiro a agosto de 2026, da renda líquida de R$ 5.000 saem R$ 2.800 de despesas essenciais, R$ 500 de discricionárias, R$ 700 de compromissos restantes e R$ 200 de outras reservas. Sobram R$ 800. Em setembro, os compromissos sobem a R$ 1.100 e sobram R$ 400. Cada categoria é distinta. Os R$ 400 iniciais da viagem já integram o saldo da meta.

- Com seis aportes de R$ 800, o orçamento comporta as parcelas, mas faltam R$ 1.200 para a viagem.
- Com oito aportes de até R$ 800, a última parcela de R$ 400 cabe. No plano uniforme, R$ 750 excedem o saldo livre de setembro. O exemplo não transfere sobras entre meses.
- Com nove ou dez datas, a projeção continua disponível e a capacidade fica desconhecida. **Restaurar** volta ao gráfico inicial.

O [cálculo](../../../apps/ios/Dinheiro/Core/GoalCashFlow.swift) compara cada parcela com a mesma data e moeda e suspende a análise se faltar cobertura ou houver resíduo. Os [testes da viagem](../../../apps/ios/Tests/TripBudgetTests.swift) exercitam os limites do exemplo. A tabela mostra previsões mensais agregadas. A conciliação de recorrências, despesas realizadas e compromissos de uma conta autenticada continua pendente.

## V2-05b · Reserva autenticada em ambiente de teste

Em **Planejamento → Conferir reserva de teste**, o Mac consulta `GET /api/goals/reserve-preview`. O operador configura um perfil fictício em banco descartável com `NODE_ENV=test`, e-mail no domínio `example.invalid` e `DINHEIRO_GOAL_TEST_USER_ID` igual ao identificador do titular. Configure `DINHEIRO_GOAL_TEST_LINKS` com uma lista JSON como esta, substituindo os identificadores pelos da base sintética.

```json
[{"goalID":"meta-exemplo","accountID":"conta-exemplo","currency":"BRL","day":20}]
```

O vínculo declara a moeda e o dia de aporte. Cada uma das 1 a 100 metas usa uma conta corrente ou poupança distinta do mesmo titular. A rota rejeita vínculos incompatíveis, contas inativas ou arquivadas, saldos insuficientes e movimentos futuros ou pendentes na conta. Uma pendência em qualquer vínculo bloqueia a prévia inteira. A resposta usa a data civil de São Paulo e uma versão dos valores consultados.

1. Selecione uma meta. Para uma conta com R$ 900 e uma reserva de R$ 400, a projeção começa em R$ 400. Os aportes registrados já estão incluídos na reserva. A soma deles pode ser menor que a reserva por causa do saldo inicial.
2. Informe o aporte mensal com vírgula e dois decimais. Experimente um prazo futuro em formato AAAA-MM-DD ou mantenha o vencimento cadastrado. Ao simular, o Mac consulta novamente a versão e pede nova conferência se os dados mudaram.
3. Abra as parcelas por data. Use **Rever hipótese** para testar outro prazo ou valor. Fechar descarta a projeção. Não há alteração do cadastro ou da conta.

## V2-04b · Trajetória autenticada

Abra **Visão geral → Painel semanal → Consultar meta de teste** ou use a mesma consulta em Planejamento. A data de referência e a moeda vêm da resposta autenticada. Os limites mensais são hipóteses temporárias. Deixe ambos vazios para ver a base ou informe mínimo e máximo incluindo o aporte escolhido. O gráfico e a tabela usam os mesmos pontos.

A [segunda leitura](../../../apps/ios/Dinheiro/Core/ReviewedGoal.swift) valida os dois conjuntos de dados, confere a versão, a data civil e os campos da meta selecionada, incluindo o saldo e o vínculo da conta. Se houver alteração, selecione a meta de novo. Uma falha de consulta descarta o resultado. Fechar ou recarregar limpa as hipóteses. Os [testes](../../../apps/ios/Tests/ReviewedGoalTests.swift) incluem mudança de saldo com a mesma versão, troca de moeda, prazo alternativo e faixa incompleta.

No ensaio local de 14/12/2026, com banco descartável, o cliente Swift autenticou um perfil fictício. Com reserva de R$ 400, objetivo de R$ 6.400, sete datas até 30/06/2027 e aporte de R$ 800, a tela exibiu R$ 6.000 na base e de R$ 5.300 a R$ 7.400 para aportes de R$ 700 a R$ 1.000. A mudança do saldo da conta de R$ 900 para R$ 950 invalidou a versão anterior. O segundo perfil recebeu acesso negado. A janela foi renderizada isoladamente com os campos preenchidos pelo ensaio. A navegação completa com VoiceOver segue pendente.

A aprovação dessa prévia não comprova capacidade mensal, conciliação independente da conta ou exclusividade de reservas fora da configuração de teste. O [teste de integração](../../../apps/api/src/__tests__/goalReserve.integration.test.ts) usa `DINHEIRO_FX_DISPOSABLE_DB=true` em PostgreSQL descartável migrado.
