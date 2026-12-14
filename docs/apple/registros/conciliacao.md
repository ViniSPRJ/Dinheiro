# V2-03 · Conferência patrimonial no Mac

Em **Visão geral → Conciliação** ou **Contas → Conciliação**, o app apresenta [saldos e pendências](conciliacao-mac.png) do titular autenticado. O período vai do saldo inicial de cada conta até o dia atual em São Paulo. Use dados fictícios. Esta etapa confere saldos de contas e classifica movimentos. Não publica patrimônio consolidado nem rentabilidade.

## O que conferir

1. Compare o saldo final registrado com o esperado a partir do saldo inicial e dos movimentos realizados. A diferença por conta é o registrado menos o esperado. Uma diferença positiva em uma conta não elimina o aviso de diferença negativa em outra. Informe o saldo do extrato com sinal e vírgula para comparar com o registrado. O campo é temporário e é reiniciado ao recalcular.
2. Em **Parear manualmente**, selecione um débito e um crédito em contas distintas, na mesma moeda e data. Uma transferência já registrada com as duas contas não requer outro par. Compra no cartão gera despesa uma vez. Pagar a fatura reduz o passivo. Não se presume que um crédito de cartão ou empréstimo seja renda.
3. Para uma saída de R$ 100 e crédito de R$ 90 em empréstimo, confirme R$ 10 de juros somente com evidência dessa composição. O principal reduz o saldo devedor. Os juros entram nas despesas. Transferência avulsa para empréstimo fica sem composição.
4. Para investimentos, vincule uma saída ao custo de aquisição de mesma conta, moeda, data e valor. A aplicação reduz o caixa e fica fora do consumo. A posição não é adicionada aos saldos de contas. Confirmar que o saldo da corretora não inclui a posição e obter preços válidos são requisitos para consolidar o patrimônio.
5. Limpar vínculos ou fechar a tela descarta a simulação. Um histórico alterado requer nova conferência. O servidor não altera saldos nem lançamentos nesse fluxo.

## Contrato e limites

`GET /api/analytics/wealth-ledger` lê uma versão consistente das contas ativas, lançamentos e posições do titular. O limite é de 1.000 contas, 10.000 movimentos e 10.000 posições. Acima disso a consulta falha sem devolver totais truncados. Contas fora de BRL/USD, lançamentos futuros, pendentes ou sem vínculo válido e transferências entre moedas sem contravalor ficam fora do cálculo com aviso.

`POST /api/analytics/wealth-ledger/preview` recebe a versão, até 200 pares explícitos e até 200 compras. Reconsulta o titular, recusa versões antigas e uso repetido de qualquer linha. Nenhuma das rotas persiste a revisão. As duas usam sessão autenticada e proíbem cache. As diferenças em cada moeda seguem a identidade abaixo.

```text
final = inicial + entradas − despesas − compras de investimento
      + créditos pendentes − débitos pendentes + diferença
```

Os juros já estão nas despesas. Transferências internas, faturas e amortização do principal têm efeito líquido zero. Os avisos de cobertura bloqueiam conclusões patrimoniais. Um saldo aritmeticamente correto não comprova que todas as fontes foram declaradas.

## Ensaio com dados sintéticos

O cliente Swift consultou a API e o PostgreSQL isolados com uma conta de R$ 1.000, empréstimo de −R$ 90, cartão zerado e US$ 200. Seis movimentos representam compra de R$ 40 no cartão, pagamento da fatura em duas linhas, pagamento da dívida em duas linhas e compra de uma posição por R$ 20. Após os vínculos, o saldo em BRL passou de R$ 910 para R$ 840. As despesas foram de R$ 50 incluindo R$ 10 de juros. O investimento consumiu R$ 20 de caixa. Os US$ 200 não mudaram. As quatro contas fecharam sem diferenças. Nova consulta devolveu os seis movimentos originais na mesma versão.

Os [testes unitários](../../../apps/api/src/__tests__/wealthLedger.test.ts) verificam a atribuição. O [teste HTTP](../../../apps/api/src/__tests__/wealthLedger.integration.test.ts) requer PostgreSQL descartável e `DINHEIRO_FX_DISPOSABLE_DB=true`. Os [testes do cliente](../../../apps/ios/Tests/WealthLedgerTests.swift) verificam consistência, moeda, referências e centavos.

Faltam o vínculo persistente com evidências independentes, a integração dos dois fechamentos V2-01 com a carteira a mercado e a PTAX, a confirmação da cobertura de passivos e o tratamento de pares parciais, em dias diferentes ou com câmbio. O piloto permanece pendente.
