# Revisão integrada no Mac com dados fictícios

## Fechamentos e cobertura (V2-01, V2-03 e V2-04)

No painel semanal, **Consultar fechamentos** abre uma consulta separada do exemplo local. A rota `GET /api/analytics/weekly-test-history` exige sessão autenticada, `NODE_ENV=test`, titular definido em `DINHEIRO_WEEKLY_TEST_USER_ID` e e-mail de teste em `@example.invalid`. Não há consulta alternativa ao histórico pessoal.

Em um ambiente descartável, configure separadamente os objetos JSON `DINHEIRO_WEEKLY_TEST_HISTORY` e `DINHEIRO_WEEKLY_TEST_PROOFS`, cada qual com `before` e `after`. O [teste de integração](../../../apps/api/src/__tests__/weeklyHistory.integration.test.ts) mostra o formato e requer a flag `DINHEIRO_FX_DISPOSABLE_DB=true` após as migrações em banco descartável. A origem independente das referências precisa ser assegurada por quem prepara os dados.

- Confira titular, universo, data, validade e valores de cada fonte. Trocar a moeda de uma fonte ou compensar dois erros de saldo deve impedir a comparação.
- Com R$ 800 e US$ 100 a 5,00 no início e R$ 900 e US$ 100 a 5,20 no fim, espere R$ 100 de movimento e R$ 20 de câmbio. Em USD a variação é 13,08. Sem PTAX conferida, preserve os saldos nativos. Uma taxa enviada sem versão válida invalida a resposta.
- Informe na referência local R$ 110 de movimento, R$ 10 de câmbio, zero de ajuste e R$ 120 de variação. O total coincide, mas as diferenças de −R$ 10 e +R$ 10 impedem a concordância. O movimento agregado ainda não distingue aporte, rendimento e gasto no histórico autenticado.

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

Ainda faltam o calendário de publicações verificado, o histórico permanente, a capacidade com fluxo real conciliado e a continuidade dos alertas entre sessões. A homologação B12, a aprovação de persistência e o piloto de seis semanas seguem sujeitos aos critérios do [PRD](../PRD-2.0.md).
