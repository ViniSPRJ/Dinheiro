# V2-03 · Conferência patrimonial no Mac

Em **Visão geral → Conciliação** ou **Contas → Conciliação**, o app apresenta [saldos e pendências](conciliacao-mac.png) do titular autenticado. O período vai do saldo inicial de cada conta até o dia atual em São Paulo. Use dados fictícios. Esta etapa confere saldos, classifica movimentos e permite calcular o patrimônio corrente com evidência manual. Não calcula rentabilidade.

## O que conferir

1. Compare o saldo final registrado com o esperado a partir do saldo inicial e dos movimentos realizados. A diferença por conta é o registrado menos o esperado. Uma diferença positiva em uma conta não elimina o aviso de diferença negativa em outra. Informe o saldo do extrato com sinal e vírgula para comparar com o registrado. O campo é temporário e é reiniciado ao recalcular.
2. Em **Parear manualmente**, selecione um débito e um crédito em contas distintas, na mesma moeda e data. Uma transferência já registrada com as duas contas não requer outro par. Compra no cartão gera despesa uma vez. Pagar a fatura reduz o passivo. Não se presume que um crédito de cartão ou empréstimo seja renda.
3. Para uma saída de R$ 100 e crédito de R$ 90 em empréstimo, confirme R$ 10 de juros somente com evidência dessa composição. O principal reduz o saldo devedor. Os juros entram nas despesas. Transferência avulsa para empréstimo fica sem composição.
4. Para investimentos, vincule uma saída ao custo de aquisição de mesma conta, moeda, data e valor. A aplicação reduz o caixa e fica fora do consumo. A posição não é adicionada aos saldos de contas. Confirmar que o saldo da corretora não inclui a posição e obter preços válidos são requisitos para consolidar o patrimônio.
5. Limpar vínculos ou fechar a tela descarta a simulação. Um histórico alterado requer nova conferência. O servidor não altera saldos nem lançamentos nesse fluxo.

## Conferir uma planilha independente no Mac

Em **Conciliação → Conferir planilha independente**, use um perfil de teste e referências fictícias apuradas fora do app. Cole quatro colunas com o cabeçalho abaixo. Separe por tabulações ou ponto e vírgula, sem aspas nem separador de milhar. O limite é 256 KiB. Inclua uma linha por conta ativa, com nome exato e único, moeda de origem e data do razão. Use sinal negativo para dívidas.

```text
data;conta;moeda;saldo
2026-06-30;Caixa;BRL;990,00
2026-06-30;Dívida;BRL;-190,00
```

Para um razão com R$ 1.000 no caixa e −R$ 200 na dívida, os dois totais são R$ 800. **Conferir saldos** deve bloquear a conferência e apontar +R$ 10 e −R$ 10. Nesta tabela a diferença é sistema menos planilha. Corrija a referência apenas se a fonte independente justificar a mudança.

Cada tentativa reconsulta o razão com os vínculos atuais. Mudanças de versão, cobertura ou data impedem a comparação. Cancelar a consulta mantém o texto para revisão. Fechar descarta a prévia. A planilha não segue para a API e não preenche os campos do fechamento. A igualdade por conta não comprova o valor das posições, a cobertura dos passivos ou a origem independente das entradas.

## Fechamento corrente no Mac

Quando as diferenças e pendências estiverem resolvidas, abra **Conferir patrimônio líquido**. Digite o saldo assinado de cada extrato na data indicada, com vírgula e dois decimais. Uma conta inativa ou arquivada com saldo bloqueia o fechamento. A igualdade do total não compensa erros em contas individuais.

Para cada posição, informe moeda e valor de mercado do dia. Só confirme que uma posição já integra o saldo quando a corretora vinculada realmente a incluir. Confirme também que todos os ativos e passivos constam do fechamento. Se algo faltar, corrija a origem antes de confirmar. Nada do que foi digitado nesta folha é gravado.

**Consultar PTAX** usa a taxa de venda apenas se a data coincidir exatamente com a do fechamento. Sem taxa válida, o app mantém os valores nas moedas de origem. No teste com R$ 1.000 em conta, dívida de R$ 200, posição de R$ 50 e US$ 100, o resultado nativo é R$ 850 e US$ 100. Com PTAX de 5,00, o equivalente é R$ 1.350 ou US$ 270. Não some os dois equivalentes.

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

Faltam o vínculo persistente com evidências independentes, a comparação de dois fechamentos versionados V2-01 com preços e taxas históricos, a verificação independente dos passivos e o tratamento de pares parciais, em dias diferentes ou com câmbio. O piloto permanece pendente.
