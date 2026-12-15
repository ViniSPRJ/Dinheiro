# V2-01 · Fechamentos e câmbio

O [serviço de revisão](../../../apps/api/src/services/wealthReview.ts) e a [decomposição cambial](../../../apps/api/src/services/wealthFX.ts) usam dados normalizados em memória e Decimal. O Mac consulta o histórico por [rota autenticada de teste](revisao-integrada.md). O cálculo usa as entradas do perfil fictício e não grava fechamentos.

## Entradas

- Cada titular, fonte e versão usa uma chave opaca de 1 a 128 caracteres ASCII. A origem deve validar titularidade e delimitar todas as fontes antes de chamar o serviço.
- Os fechamentos seguem datas civis ISO a partir de 01/07/1994. Exigir início anterior ao fim, uma a dez mil fontes por fechamento e identificadores únicos por titular em cada data.
- O valor é uma magnitude decimal textual até 13 dígitos inteiros e duas casas. Dívidas entram positivas e são subtraídas uma vez. Uma carteira parcial informa apenas o valor conhecido e quantas posições estão sem preço.
- A data de referência deve preceder ou coincidir com o fim da validade. Uma fonte futura, vencida ou sem política de validade fica fora da soma. Uma fonte parcial contribui com o subtotal conhecido. Qualquer uma dessas condições impede o total completo.
- A declaração de passivos exige ao menos uma dívida ou a confirmação explícita de ausência. Sem confirmação, mostrar ativos conhecidos e a lacuna. Uma dívida contradiz a declaração de ausência.
- Para converter, exigir a PTAX de venda da publicação prevista e a conferência independente da data e do valor. Uma lacuna na série não comprova feriado.

## Calendário BR-2026-v1

No histórico semanal, o [servidor](../../../apps/api/src/services/ptaxCalendar.ts) identifica a última publicação prevista até a data civil do fechamento. O [Mac](../../../apps/ios/Dinheiro/Core/PTAXCalendar.swift) refaz a verificação. Para uma publicação anterior, o app exige a versão do calendário e exibe a data efetiva. Fora dos fechamentos de 2026 continua valendo apenas a cotação exata. A simulação manual e os demais fluxos que exigem cotação exata permanecem inalterados.

A agenda exclui fins de semana e as datas da [lista de feriados nacionais da ANBIMA de 2026](https://www.anbima.com.br/feriados/fer_nacionais/2026.asp). O [Comunicado BCB 44.603](https://www.bcb.gov.br/estabilidadefinanceira/exibenormativo?numero=44603&tipo=Comunicado) trata dos horários especiais. Quarta-feira de Cinzas e os dias 24 e 31 de dezembro seguem com publicação prevista. Uma data futura no calendário não comprova que a publicação ocorreu.

**Virada do ano.** A [consulta diária do BCB de 31/12/2025](https://olinda.bcb.gov.br/olinda/servico/PTAX/versao/v1/odata/CotacaoDolarDia%28dataCotacao=@dataCotacao%29?@dataCotacao=%2712-31-2025%27&%24format=json) retornou `dataHoraCotacao` igual a `2025-12-31 10:06:24.183` e venda de 5,50240. Essa data é a publicação prevista para o fechamento de 01/01/2026. A taxa não está embutida no aplicativo.

**Como reproduzir.** A [consulta pública do BCB](https://olinda.bcb.gov.br/olinda/servico/PTAX/versao/v1/odata/CotacaoDolarPeriodo%28dataInicial=@dataInicial,dataFinalCotacao=@dataFinalCotacao%29?@dataInicial=%2712-31-2025%27&@dataFinalCotacao=%2712-11-2026%27&%24format=json&%24select=dataHoraCotacao) trouxe 237 datas de 31/12/2025 a 11/12/2026 inclusive. Para repetir o [teste de regressão](../../../apps/api/src/__tests__/ptaxCalendar.test.ts), ordene os dez primeiros caracteres de cada `dataHoraCotacao` e calcule SHA-256 em UTF-8 com LF após cada data, inclusive a última. Resultado observado em 14/12/2026.

`c363c5c129ceedaad3e57c52f5ea32f74c8601cbbca0e34e16504e6a3e50f40e`

A última data publicada coincidiu com a esperada em cada um dos 345 dias de 2026 até esse corte. Servidor e Swift coincidiram nos 365 dias. O período após o corte representa a agenda prevista. Não há extrapolação automática para outro ano.

**Falhas.** Domingo 01/02 aceita sexta 30/01. Segunda 02/02 sem confirmação própria fica sem conversão. Se o mesmo boletim tiver taxas conflitantes nos dois fechamentos, suspender a conversão e preservar os saldos nativos. Distinguir a versão do calendário da versão da cotação.

## Exemplo sintético (PRD 2.0, seção 2.2)

```json
{"owner":"demo","currency":"BRL",
 "before":{"date":"2026-06-30","version":"fech-d0","liabilities":"declared","ptax":{"date":"2026-06-30","version":"ptax-d0","rate":"5.00"},"sources":[
  {"id":"conta-brl","owner":"demo","version":"v1","kind":"asset","currency":"BRL","amount":"1000.00","asOf":"2026-06-30","validThrough":"2026-06-30","missingCount":0},
  {"id":"conta-usd","owner":"demo","version":"v1","kind":"asset","currency":"USD","amount":"100.00","asOf":"2026-06-30","validThrough":"2026-06-30","missingCount":0},
  {"id":"divida-brl","owner":"demo","version":"v1","kind":"debt","currency":"BRL","amount":"200.00","asOf":"2026-06-30","validThrough":"2026-06-30","missingCount":0}]},
 "after":{"date":"2026-07-31","version":"fech-d1","liabilities":"declared","ptax":{"date":"2026-07-31","version":"ptax-d1","rate":"5.20"},"sources":[
  {"id":"conta-brl","owner":"demo","version":"v1","kind":"asset","currency":"BRL","amount":"1100.00","asOf":"2026-07-31","validThrough":"2026-07-31","missingCount":0},
  {"id":"conta-usd","owner":"demo","version":"v1","kind":"asset","currency":"USD","amount":"100.00","asOf":"2026-07-31","validThrough":"2026-07-31","missingCount":0},
  {"id":"divida-brl","owner":"demo","version":"v1","kind":"debt","currency":"BRL","amount":"200.00","asOf":"2026-07-31","validThrough":"2026-07-31","missingCount":0}]}}
```

## Saídas em BRL e USD

| Fechamento | Antes (30/06) | Depois (31/07) |
|---|---|---|
| `native` BRL / USD | 800.00 / 100.00 | 900.00 / 100.00 |
| `total` em BRL | 1300.00 | 1420.00 |
| `total` em USD | 260.00 | 273.08 |

No exemplo em BRL, a variação de R$ 120,00 inclui R$ 100,00 de mudança de saldo e R$ 20,00 de câmbio. Em USD, a variação de US$ 13,08 inclui US$ 19,23 e −US$ 6,15. Usar a taxa final nas mudanças de saldo e o saldo inicial para o efeito cambial. A diferença entre os dois totais exibidos define a variação exibida. Registrar como ajuste de centavos o resíduo entre essa variação e as duas parcelas arredondadas.

## Cobertura e evidência

A função `reviewWealth` calcula cobertura e resultados pelos dados declarados. A comparação exige dois fechamentos completos com os mesmos identificadores, tipos e moedas. Os resultados individuais continuam visíveis quando muda o perímetro. Cobertura completa não comprova conciliação externa.

Usar `reviewReconciledWealth` para conferir os dois fechamentos contra referências independentes. Cada referência traz date, version e sources com id, owner, kind, currency e amount. Se houver conversão, incluir ptax com data, versão e taxa. A validação confere a data e a taxa, preservando a versão de cada fechamento. A origem independente precisa ser garantida pelo chamador.

A função `reconcileSources` compara os saldos por fonte na moeda original. Uma divergência de caixa e outra de dívida com mesmo valor impedem a comparação mesmo quando o líquido coincide. Falta de confirmação cambial preserva saldos nativos comprovados. Carteira parcial confirmada conserva subtotal e quantidade sem preço. Não inferir causas de movimento a partir desses saldos. Atribuição de gastos, aportes e rendimentos exige os movimentos de V2-03.

## Simulação temporária no Mac

Em Conciliação, escolha “Conferir patrimônio líquido…” e conclua a conferência atual. Em Resultado, abra “Simular com fechamento anterior…”. Escolha a data civil de São Paulo, informe os saldos por conta e as posições de fora da corretora e confirme que as fontes e moedas coincidem. A troca de data limpa os valores. Fechar a simulação descarta a base manual.

O app usa as fontes atuais como modelo. A existência delas na data inicial não foi verificada. Esta simulação não vale como evidência do piloto. Sem PTAX exata para as duas datas, confira os saldos nativos e tente novamente. O calendário de 2026 se aplica apenas ao histórico conferido, fora desta simulação manual.

O teste sintético em Swift reproduz os dois resultados acima e verifica que a mudança de saldo, o efeito cambial e o ajuste de arredondamento somam a variação exibida.
