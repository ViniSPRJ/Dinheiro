# Revisão integrada no Mac com dados fictícios

## Fechamentos e cobertura (V2-01, V2-03 e V2-04)

No painel semanal, **Consultar fechamentos** abre uma consulta separada do exemplo local. A rota `GET /api/analytics/weekly-test-history` exige sessão autenticada, `NODE_ENV=test`, titular definido em `DINHEIRO_WEEKLY_TEST_USER_ID` e e-mail de teste em `@example.invalid`. Não há consulta alternativa ao histórico pessoal.

Em um ambiente descartável, configure separadamente os objetos JSON `DINHEIRO_WEEKLY_TEST_HISTORY` e `DINHEIRO_WEEKLY_TEST_PROOFS`, cada qual com `before` e `after`. O [teste de integração](../../../apps/api/src/__tests__/weeklyHistory.integration.test.ts) mostra o formato e requer a flag `DINHEIRO_FX_DISPOSABLE_DB=true` após as migrações em banco descartável. A origem independente das referências precisa ser assegurada por quem prepara os dados.

- Confira titular, universo, data, validade e valores de cada fonte. Trocar a moeda de uma fonte ou compensar dois erros de saldo deve impedir a comparação.
- Com R$ 800 e US$ 100 a 5,00 no início e R$ 900 e US$ 100 a 5,20 no fim, espere R$ 100 de movimento e R$ 20 de câmbio. Em USD a variação é 13,08. Sem PTAX conferida, preserve os saldos nativos. Uma taxa enviada sem versão válida invalida a resposta.
- Informe na referência local R$ 110 de movimento, R$ 10 de câmbio, zero de ajuste e R$ 120 de variação. O total coincide, mas as diferenças de −R$ 10 e +R$ 10 impedem a concordância. Esse roteiro usa o histórico sem a lista de movimentos.

### Conferência detalhada por lançamento

Para separar as parcelas, inclua a lista `flows` tanto no histórico quanto na referência independente. O [teste da API](../../../apps/api/src/__tests__/weeklyHistory.integration.test.ts) contém os dois objetos. Cada linha traz `id`, `sourceId`, `owner`, `date`, `currency`, `kind`, `amount` e `version`. Use versões distintas, datas posteriores ao início até o fim inclusive e valores em texto com ponto e dois decimais. O servidor confere os dois conjuntos por ID e titular, omite o titular na resposta e confere o saldo de cada fonte.

- `inflow` registra aporte externo. `earnings` admite perda. `spending` registra o valor positivo de uma saída, subtraído no cálculo. A classificação vem das evidências fictícias. Nenhuma diferença vira rendimento automaticamente.
- `transfer` exige `destinationId` distinto e na mesma moeda. O principal pago de uma dívida reduz caixa e dívida. Juros devem aparecer como gasto separado.
- Quando ambas as listas estão ausentes, a consulta original continua disponível. Se faltar apenas uma ou os dados divergirem, a API rejeita a consulta. Sem PTAX válida, consulte os valores nativos.
- Em **Conferir parcelas da variação**, use aportes 150,00, rendimento 0,00, gastos 50,00, câmbio 20,00, ajuste 0,00 e total 120,00. Troque apenas aportes e gastos para 160,00 e 60,00. A conferência deve apontar as duas diferenças. Em USD, compare os valores arredondados por parcela à taxa final e o ajuste detalhado.

### Conversões entre contas próprias (V2-03 e V2-04)

Use uma linha `exchange` nas duas listas para vincular o débito `amount` da fonte `sourceId` ao crédito `destinationAmount` em `destinationId`. As duas fontes devem pertencer ao mesmo titular, ter moedas diferentes e ser ativos ou posições de carteira. Cada valor é positivo, na moeda da respectiva fonte. O histórico confere as duas pernas em uma só data. Operações liquidadas em dias distintos ficam fora deste exemplo.

Se houver tarifa comprovada na origem, `feeId` identifica uma única linha `spending` da mesma data e conta. Essa linha já integra gastos. Não reutilize a mesma tarifa nem atribua custo zero quando faltar o vínculo.

Em **Evidências por lançamento**, confira a taxa efetiva em BRL por USD sem tarifa. A referência é a PTAX de venda do fechamento final, que pode ser posterior à operação. A diferença inclui eventual mudança de cotação nesse intervalo. Para conferir o efeito da conversão na moeda escolhida, subtraia o valor debitado do valor recebido após trazer os dois à taxa final. A reavaliação do saldo inicial permanece na parcela de câmbio.

| Ensaio de 23 a 30/01/2026 | Resultado esperado |
| --- | --- |
| R$ 1.000 em caixa, R$ 200 de dívida e US$ 100 na corretora. PTAX de 5,00 a 5,20. Comprar US$ 100 por R$ 530 e pagar R$ 2 de tarifa | Fechar com R$ 468 em caixa e US$ 200 na corretora. Em reais, +20 de câmbio, −10 de conversão e −2 de gastos. O total passa de 1.300 para 1.308. Em USD, passa de 260 para 251,54 |
| Mesma abertura, vender US$ 20 por R$ 100 sem tarifa vinculada | Efeito da conversão de −R$ 4 e câmbio de +R$ 20. A variação registrada é +R$ 16 |
| Retirar a PTAX final | Preservar valores de origem e destino e suspender a decomposição convertida |
| Informar câmbio de 10 e conversões de 0 no primeiro exemplo | Recusar a conferência apesar do total de R$ 8 correto |

O ensaio usa somente o perfil de teste. A classificação das operações e os vínculos vêm das referências sintéticas. O app não emite ordens nem grava câmbio no histórico pessoal.

## Extrato (V2-02)

Com uma referência ativa, confirme a mesma origem e abra um segundo extrato com data 29/02/2026. A comparação deve ficar suspensa. Use **Corrigir linha**, ajuste a data para 28/02 e confira novamente a origem. Verifique a duplicidade antes de confirmar qualquer importação. A correção em memória preserva a conta e o identificador. O fluxo completo de documentos reais permanece pendente.

## Meta e alertas (V2-05 e V2-06)

Em **Consultar meta de teste**, simule aportes na moeda da meta. Para testar o orçamento, cole uma linha por data de aporte, com o cabeçalho abaixo e valores com vírgula e duas casas decimais.

```text
data;moeda;renda;essenciais;discricionarias;compromissos;reservas;livre
2026-07-31;BRL;2000,00;700,00;200,00;200,00;100,00;800,00
```

O orçamento é hipotético. A sobra de um mês não cobre automaticamente o seguinte. Para acompanhar uma meta, mantenha o prazo original e informe os dois limites. Apenas a insuficiência em toda a faixa gera alerta. Reconsulte após mudança da reserva, inclusive quando voltar ao valor inicial no mesmo dia. A consulta anterior não pode sobrescrever a mais recente. Fechar descarta o acompanhamento.

## Limites do ensaio

O [calendário de publicações](fechamentos.md) cobre fechamentos de 01/07/1994 a 31/12/2026. Ainda faltam o histórico permanente, a capacidade com fluxo real conciliado e a continuidade dos alertas entre sessões. A homologação B12, a aprovação de persistência e o piloto de seis semanas seguem sujeitos aos critérios do [PRD](../PRD-2.0.md).
