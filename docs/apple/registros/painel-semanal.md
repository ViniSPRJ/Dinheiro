# V2-04 · Painel semanal no Mac

Em **Visão geral → Painel semanal**, a simulação usa [dados fictícios em memória](../../../apps/ios/Dinheiro/Core/WeeklyExample.swift). Fechar descarta as escolhas. O painel não consulta contas pessoais, não busca cotações nem grava fechamentos.

## Meta de teste autenticada

Escolha **Consultar meta de teste** para abrir a [reserva vinculada](meta-viagem.md) em uma janela separada. A consulta exige um perfil sintético autorizado. O período e a moeda do exemplo permanecem selecionados ao voltar. Os valores da consulta não entram no patrimônio, na cobertura ou no alerta da viagem fictícia.

## Conferência

1. Selecione **7 dias** e **BRL**. Entre 23 e 30 de janeiro de 2026, a conta passa de R$ 680 para R$ 780. A corretora mantém R$ 120 e US$ 100. As taxas ilustrativas passam de 5,00 para 5,20. O total passa de R$ 1.300 para R$ 1.420. A entrada de R$ 150 menos R$ 50 de gastos explica R$ 100. Os outros R$ 20 vêm do câmbio. O rendimento é zero.
2. Abra **Conferir saldos, fluxos e câmbio** e selecione **USD**. O início equivale a US$ 260,00 e o fim a US$ 273,08. Os fluxos usam a taxa final e o câmbio incide sobre o saldo inicial. O [cálculo](../../../apps/ios/Dinheiro/Core/WeeklyBreakdown.swift) exige movimentações em reais, saldo em dólares constante e igualdade ao centavo na origem. Um ajuste de arredondamento aparece separadamente quando necessário.
3. Troque para **14 dias**. A abertura passa a 16/01 e inclui o serviço de R$ 40 no período. O painel preserva a moeda e o detalhe aberto.
4. Selecione **Sem PTAX final**. Confira os saldos nativos e duas fontes válidas de três. A variação total fica suspensa. **Restaurar e recalcular** reaplica a cotação do exemplo. Repita e compare os resultados.
5. Selecione **Duas posições sem preço**. A corretora mantém o subtotal conhecido em reais de R$ 120 e o saldo em dólares. Confira os nomes das posições pendentes. O painel não calcula patrimônio total nem variação até restaurar os dados.
6. Nos dois casos parciais, a [viagem](meta-viagem.md) continua independente, com reserva de R$ 400 dentro da conta em reais. Confira no gráfico e na tabela a base de R$ 5.200 e a faixa de R$ 4.600 a R$ 6.400. A base fica R$ 1.200 abaixo da meta. O limite superior alcança o objetivo. Abra **Comparar aporte ou prazo** e feche sem salvar.

As datas de coleta e validade pertencem ao cenário de janeiro. A conferência de fontes reais, o calendário de publicações e os alertas semanais continuam pendentes.
