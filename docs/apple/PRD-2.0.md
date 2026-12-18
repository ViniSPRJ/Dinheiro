# Dinheiro 2.0 · Revisão patrimonial e planejamento pessoal

**Estado de entrega · 17/12/2026 · V2-02k e V2-02l integradas à `main` pelos PRs #30 e #31**

Em cinco minutos no Mac, quero entender o que mudou no meu patrimônio, quanto veio do câmbio e se meu plano continua viável. Se houver uma diferença, quero chegar à fonte. Se uma meta estiver em risco, quero testar uma alternativa sem alterar meus dados.

Esta proposta complementa o [PRD 1.2](PRD.md), que continua regendo a homologação. Na [fila original](fila.json), 23 cartões estão aprovados, B12 está bloqueado e 25 candidatos C–G estão em revisão. Os identificadores V2 abaixo são propostas separadas. Não liberam escrita, migração, uso de dados reais, inferência, conexão bancária, distribuição ou produção.

## Situação em 17/12/2026

O PR #28 (`754c346`) integrou à `main` a comparação com o histórico de teste (V2-02i), e o PR #29 (`6dabac7`) registra o aceite de V2-02j no Mac com dados sintéticos. O PR #30 (`7e93583`) integrou V2-02k à `main`; seus resultados permanecem registrados abaixo. O PR #31 (`a8f6205`) integrou V2-02l à `main`. Passaram 557 testes SwiftPM e 632 testes Xcode para Mac, incluindo PDF sintético de duas páginas gerado em memória com confirmação simulada, e o build Release para Mac concluiu sem assinatura. O ensaio integral AppKit de V2-02l está registrado em [importação](registros/importacao.md#ensaio-integral-v2-02l-no-mac), com limites por rodada. **O piloto ainda não começou.** Uma prévia com saldos conferidos indica consistência dentro do arquivo. A comparação com o histórico de teste só indica possíveis correspondências.

| Frente | O que funciona | O que falta para o aceite |
|---|---|---|
| B12 · Consulta Apple | [Rodada 12](registros/aceite-consulta.md) com teclado simulado no Mac, rolagem, rotação, recuperação de falhas e conservação da página do extrato no iPad | Servidor privado HTTPS com conta descartável, biometria e Keychain em aparelho, VoiceOver falado, botão Sair por teclado e Split View com outro app |
| V2-01 e 03 · Patrimônio | Conferência por fonte, saldos por moeda, dívidas, pares, PTAX histórica e decomposição com referências de teste. Calendário PTAX `BR-2027-v1` em paridade TypeScript e Swift até 31/12/2027 | Definir fontes e validade, persistir versões e comparar dois fechamentos reais com evidência independente e diferenças explicadas |
| V2-02 · Importação | CSV, OFX XML, XLSX, prévia de imagens, PDF de até 12 páginas, revisão Santander e comparação com histórico de teste. A importação integral do PR #31 foi exercitada no Mac com um [PDF fictício por HTTPS](registros/importacao.md#pdf-fictício-por-https-no-mac). | Validar outros layouts e OCR com conferência manual. O piloto e o uso de dados reais seguem pendentes. |
| V2-04 · Revisão semanal | Três visões em demonstração e consultas autenticadas de teste | Integrar patrimônio, meta e cobertura das fontes no mesmo período real, com explicação de lacunas e cotação por fechamento |
| V2-05 e 06 · Planejamento | Simulações de prazo e aporte, projeção de reserva de teste e alerta em memória | Cadastrar moeda e reserva sem uso duplicado, apurar capacidade no fluxo conciliado e recuperar alertas e adiamentos entre sessões |
| V2-07 · Piloto | [Proposta de persistência](registros/persistencia-piloto.md), ensaio sintético cifrado em memória no Mac e conferências sintéticas | Aprovar B12 e V2-01 a 06, implementar e validar armazenamento protegido, recuperação e descarte, obter consentimento específico e executar as seis semanas da seção 6 |
| V2-08 a 10 · Após o piloto | Há protótipos isolados de IA e MCP | Cenários de vida, pesquisa contextual e integração opcional do copiloto híbrido e MCP com a mesma camada de cálculo, permissões e auditoria |

**Conferência de 18/12/2026.** A suíte `MacConferenciaRoteirosTests` executou em macOS arm64 os fluxos autenticados de IRPF, liquidez e V2-07 contra o servidor privado HTTPS local de `scripts/private-https-hml.sh` (TLSv1.3 observado `0x0304` com CA efêmera, `/api/auth/signup` bloqueado com 403 e PostgreSQL 17.12 descartável em socket Unix) e os passos 1–7 de validade/perímetro em memória no mesmo processo. A API passou em 28/28 arquivos e 193/193 testes com PostgreSQL 17.12 descartável e as quatro flags habilitadas. O calendário PTAX `BR-2027-v1` entrou em paridade TypeScript e Swift até 31/12/2027. Isso valida automação e TLS real, sem substituir a GUI manual, a escuta do VoiceOver, o teste em iPhone e iPad físicos, as decisões de produto, a assinatura Apple Developer ou as seis semanas reais do piloto. Os bloqueios do piloto, da B12 em aparelho físico e das decisões em aberto da seção 6 permanecem.

**Fila original e distribuição.** Os 25 cartões C–G [em revisão](registros/candidatos.md) incluem cache, escrita manual, orçamentos, carteira, IA e extensões. Validar cada escopo antes de aprovar. A escrita manual ainda é simulação. Restam ambiente privado, ensaio de backup e migrações, privacidade, assinatura e [distribuição autorizada](registros/distribuicao.md). A consulta atual continua em teste nos três destinos. As novas telas de iPad exigem piloto aprovado e oito semanas efetivas de uso no Mac, incluindo as semanas válidas do piloto.

### Próxima fonte patrimonial · IRPF 2026

**Prévia sintética no Mac · V2-01 e V2-03.** O PR #33 integrou o núcleo em memória e o [PR #35](https://github.com/ViniSPRJ/Dinheiro/pull/35) integrou a revisão em **Carteira → IRPF de exemplo**. Após resolver as pendências, os itens novos somam R$ 700,00. Em **Conferir patrimônio**, a carteira fictícia contribui uma única vez com R$ 3.000,00. O patrimônio líquido do exemplo chega a R$ 3.700,00.

A [conferência por fonte](registros/irpf.md#conferência-patrimonial-no-mac) suspende o total se uma avaliação estiver ausente, em outra moeda ou fora da data de 17/12/2026. Simular R$ 10,00 a mais na carteira e no saldo devedor gera duas divergências e bloqueia a conciliação mesmo com subtotal inalterado. A referência é sintética. A máscara de CPF só serve ao exemplo. A prévia não lê declarações reais nem altera a carteira.

**Critérios de referência.** Usar cada bem, direito ou dívida como referência histórica. Preservar exercício, data-base lida no documento, titular, moeda, valor declarado e página de origem. Manter avaliação atual, sua fonte e sua data em campos separados.

Antes de incorporar um item, mostrar as possíveis correspondências e pedir confirmação do vínculo. Uma posição já incluída na corretora entra uma vez no patrimônio. Reimportar a mesma declaração não cria outro bem. Uma retificação deve abrir comparação com a versão anterior. Se faltar avaliação atual ou cobertura de dívidas, mostrar o subtotal e as pendências. Uma mudança no conjunto de bens exige rever a comparabilidade entre fechamentos.

A entrega do arquivo para análise local não autoriza retenção, envio a modelos ou escrita no histórico.

A evolução seguinte no Mac acrescenta leitura local isolada de declarações sintéticas (`.txt` UTF-8 e `.pdf` textual, sem OCR) e conciliação somente leitura contra o razão autenticado de teste (`GET /api/analytics/irpf-test-history`, exigindo `NODE_ENV=test`, `DINHEIRO_IRPF_TEST_USER_ID` e titular `@example.invalid`), detalhada em [leitura local e conciliação autenticada](registros/irpf.md#leitura-local-e-conciliação-com-carteira-autenticada-no-mac). Moedas estrangeiras seguem isoladas do total em BRL, o documento é descartado em memória e todos os bloqueios do piloto permanecem.

## 1. A experiência semanal

A primeira pessoa atendida administra contas e investimentos em reais e dólares, tem compromissos futuros e quer decidir se precisa ajustar o plano. O piloto usa um único titular. Uma visão familiar futura exige autorização individual e regras para bens compartilhados.

1. **Definir o universo.** Selecionar as fontes, confirmar titularidade, moeda, dívidas ou ausência declarada delas, saldo reservado para uma meta, prazo e calendário de aportes. Informar renda e compromissos apenas quando necessários. Permitir pular e indicar quais respostas ficam pendentes.
2. **Abrir a semana.** Ver datas dos dois fechamentos, patrimônio líquido ou subtotal conhecido, variação explicada e pendências. Alternar entre BRL, USD e valores originais sem alterar o cadastro. Se o fechamento anterior faltar, mostrar o atual e explicar quando será possível comparar.
3. **Conferir.** Abrir uma variação, percorrer suas parcelas e chegar à conta, posição ou linha de documento. Resolver primeiro dados ausentes ou duplicados. Uma correção em prévia permanece separada dos valores oficiais.
4. **Decidir.** Ler o principal desvio confirmado, conferir a conta e comparar o plano com uma mudança de aporte ou prazo. Descartar a hipótese restaura a visão original. Uma semana sem desvio pode terminar sem ação.
5. **Revisitar.** Distinguir um alerta novo, um persistente e um resolvido. Explicar qual mudança encerrou o alerta. Uma fonte que deixou de responder suspende o diagnóstico e mantém a última data válida.

**Exemplo sintético da tela inicial**

> Seu patrimônio líquido passou de R$ 1.300 para R$ 1.420. Dos R$ 120 de aumento, R$ 100 vieram da economia da semana e R$ 20 da alta do dólar. As três fontes declaradas estão conciliadas.
>
> Para a viagem, faltam R$ 6.000 em seis aportes. Mantendo R$ 800 por mês, faltarão R$ 1.200. Compare aportar R$ 1.000 com estender o prazo em dois meses.

A meta nominal de R$ 6.400 tem R$ 400 reservados dentro da conta em reais. O exemplo considera rendimento zero. O valor reservado fica fora do dinheiro livre. A simulação compara possibilidades. A capacidade de fazer o aporte depende do fluxo disponível após obrigações.

## 2. Entregas propostas e aceite

### Ordem de produto

As fases organizam o trabalho. Os números dos cartões continuam estáveis. A condição de seis semanas vale para as **fases 3 a 5**. O cartão V2-03 pertence à fase 1.

| Fase | Entrega | Condição de avanço |
|---|---|---|
| 1 | Conciliar patrimônio, passivos, documentos e movimentos com procedência. Estabelecer o cálculo reversível básico de prazo e aporte | V2-01 a 03 e núcleo de V2-05 reproduzem os exemplos sem IA |
| 2 | Entregar as três visões fixas no Mac, com o alerta ligado à meta. Realizar o piloto | V2-04 a 07 aprovados, incluindo as seis semanas da seção 6 |
| 3 | Ampliar o mesmo motor de simulação para cenários de vida | V2-08 após aprovação do piloto |
| 4 | Avaliar um ativo no contexto da carteira e do plano | V2-09 após V2-08 |
| 5 | Usar os mesmos cálculos no copiloto interno e no MCP opcional | V2-10 após V2-09 e revisão de privacidade |

O protótipo sintético MCP-01 já existente fica como evidência técnica. O piloto de seis semanas precisa ser aprovado antes de iniciar qualquer implementação das fases 3 a 5, inclusive a integração do MCP com o app. O motor básico e a faixa inicial da meta fazem parte do piloto.

### Cartões e evidências

| ID | Entrega e dependência | Prova mínima |
|---|---|---|
| V2-01 | Definir contrato de fontes e dois fechamentos por moeda, incluindo passivos | Reproduzir o exemplo com dados sintéticos, identificar cada parcela e invalidar uma fonte sem contaminar as demais. Aplicar o teste M1 parcial da seção 2.1 |
| V2-02 | Prévia de documentos e entrada manual assistida após 01, seguindo D08 | Importar duas vezes o mesmo extrato, cruzar com lançamento existente, corrigir uma linha e cancelar sem gravação |
| V2-03 | Conciliar contas, carteira, dívidas e fluxo após 01 e 02 | Parear transferência e fatura, separar juros de principal, demonstrar saldo inicial e final em cada moeda e detectar conflito |
| V2-04 | Painel semanal no Mac após 03, integrado à meta de 05 | Alternar moeda, abrir a origem do câmbio e de um fluxo, corrigir falha de cotação e repetir o fechamento sem mudar resultados. Aplicar o teste M1 parcial da seção 2.1 |
| V2-05 | Uma meta e simulação de prazo ou aporte após 03 | Reproduzir a viagem, testar vencimento, saldo reservado em duplicidade e capacidade de aporte desconhecida |
| V2-06 | Um alerta de insuficiência e retorno semanal após 04 e 05 | Demonstrar alerta, adiamento, suspensão por dado incompleto e resolução após novo fechamento, sem duplicação |
| V2-07 | Piloto acompanhado após 06, B12 e liberação específica para dados e persistência | Seis fechamentos independentes conforme seção 6, com registro sanitizado por versão |
| V2-08 | Cenários de vida após V2-07 | Variar um parâmetro de uma hipótese de compra de imóvel, comparar com a base e descartar. Preservar os saldos e o plano originais |
| V2-09 | Pesquisa contextual após V2-08 | Comparar antes e depois de uma substituição hipotética com sobreposição conhecida. Identificar cobertura insuficiente sem inferir exposição zero |
| V2-10 | Copiloto e MCP opcionais após V2-09 | Com a mesma versão de fontes, moeda e período, comparar o resultado determinístico interno com a projeção autorizada entregue ao agente. Testar negativas e auditoria local |

O [contrato V2-01](registros/fechamentos.md) já tem implementação e testes com dados sintéticos no backend. As [prévias V2-02a a V2-02h](registros/importacao.md) permitem conferir CSV, OFX XML, XLSX, PDF textual ou digitalizado e imagens sintéticas no Mac. O Mac permite mapear colunas, comparar dois extratos fictícios e conferir o saldo do período. A prévia de recibos mostra a imagem e o texto lado a lado. V2-02f permite conferir o PDF de exemplo contra uma saída única no histórico sintético, sem persistir o vínculo. A [conferência V2-03](registros/conciliacao.md) compara contas por moeda e permite vincular movimentos, pagamentos e aquisições durante a revisão. O fechamento corrente no Mac exige saldos conferidos, valores de mercado informados e confirmação de cobertura de passivos. A conversão exige PTAX da data. O Mac permite simular a variação com uma base anterior manual, separando saldo, câmbio e ajuste de centavos. A comparação de dois fechamentos históricos reais verificados e o fluxo completo de documentos continuam pendentes. O primeiro resultado utilizável reúne 01–06 no Mac com dados sintéticos. V2-02e permite conferir linhas contra o histórico autenticado e confirmar a gravação em conta de teste com recibo por lote. As prévias locais e simulações usam memória temporária. Antes do piloto, validar retenção, recuperação entre sessões, autorização para dados reais e preferências sincronizadas.

A [prévia V2-04](registros/painel-semanal.md) reúne patrimônio, cobertura e trajetória da viagem no Mac. Os períodos, saldos, movimentos e cotações são fictícios. Em V2-04b, a ação **Consultar meta de teste** abre uma [projeção autenticada](registros/meta-viagem.md) com tabela e faixa opcional. Os dados do perfil de teste permanecem separados do exemplo. A [revisão integrada de V2-01 a V2-06](registros/revisao-integrada.md) acrescenta a consulta de dois fechamentos autenticados do perfil fictício, a correção de extratos, a conferência das parcelas da variação e o acompanhamento temporário da meta. Com movimentos e referências independentes no perfil de teste, o Mac separa aportes, rendimentos, gastos e câmbio. Transferências internas na mesma moeda ficam fora das parcelas externas. No histórico fictício, conversões BRL/USD vinculam os dois valores e separam o efeito da conversão à PTAX final, a reavaliação do saldo inicial e as tarifas documentadas.

O [simulador de viagem V2-05](registros/meta-viagem.md) reproduz o exemplo no Mac em memória, com calendário civil, faixa de aportes e tabela equivalente. A [prévia autenticada V2-05b](registros/meta-viagem.md) usa vínculos explícitos em um perfil sintético. A aba Orçamento de V2-05c compara os aportes escolhidos e os uniformes com previsões mensais fictícias da viagem. Permanecem pendentes o cadastro permanente de reservas e moedas e a apuração da capacidade com fluxo real conciliado.

O [ensaio de V2-06](registros/alertas.md) no painel semanal do Mac usa seis fechamentos fictícios na mesma sessão, com relógio controlado. Permite investigar, simular outro prazo, adiar, dispensar e observar a suspensão e a resolução de um único alerta. Ao reiniciar, sair ou trocar de servidor, descartar alertas, adiamentos e hipóteses temporários. Reconstruir o estado apenas a partir das entradas da nova sessão. A continuidade entre sessões depende de um cartão de persistência aprovado antes de V2-07.

### Painel mínimo do Mac

Três visões fixas, sem construtor de dashboards. Selecionar período e moeda preserva o contexto ao abrir evidências. Oferecer tabela acessível equivalente aos gráficos.

1. **Patrimônio líquido no tempo.** Exibir os saldos inicial e final e a contribuição de cada parcela. Aportes são entradas externas não classificadas como rendimento. Rendimentos incluem a variação de mercado comprovada, com perdas sinalizadas. Gastos são saídas externas, incluindo juros, tarifas e impostos sem dupla contagem. O câmbio segue a seção 2.2. No exemplo, R$ 150 de entrada + R$ 0 de rendimento + R$ 20 de câmbio − R$ 50 de gastos = R$ 120. Mostrar lacunas e resíduos separadamente. Não atribuí-los a rendimento.
2. **Trajetória da meta.** Mostrar saldo reservado, objetivo, prazo, trajetória base e faixa de resultados por aporte. Com R$ 400 iniciais, seis aportes de R$ 700 a R$ 1.000 e retorno zero, o intervalo final vai de R$ 4.600 a R$ 6.400. A base de R$ 800 chega a R$ 5.200. Como o limite superior alcança a meta, sinalizar incerteza e explicar a insuficiência da base sem alertar que o fracasso é certo. A faixa representa hipóteses informadas, sem probabilidade implícita. Sem limites definidos, mostrar somente a base e a lacuna.
3. **Cobertura e atualização.** Por fonte, mostrar data de referência, última coleta, validade, estado e motivo da pendência. Indicar quais cálculos dependem dela. Com duas fontes válidas de três, mostrar 2/3 em contagem de fontes. Não converter essa fração em percentual de patrimônio coberto.

#### Diagnósticos dentro das três visões

Na trajetória da meta, quando o objetivo for reserva, responder primeiro à pergunta “Por quantos meses consigo pagar as despesas essenciais?”. Usar uma frase curta, um indicador com valores atual e alvo, e a ação **Como calculamos** com valores de origem, janela, exclusões, cobertura, data e câmbio. A meta pertence ao usuário. A referência visual da Decade inspira a hierarquia, sem adotar uma faixa universal de meses. Usar títulos serifados, corpo de leitura simples, números alinhados, azul-violeta e fundo discreto em modos claro e escuro. Oferecer texto equivalente ao indicador e controles por teclado. Reutilizar esse padrão para concentração, exposição cambial, dívida e independência financeira quando os respectivos cálculos estiverem disponíveis. Toda frase deve ser reproduzível sem IA.

**Aceite da demonstração isolada no Mac.** Em Visão geral → Liquidez, testar com valores fictícios em memória. R$ 100 mil líquidos menos R$ 20 mil comprometidos com outra meta deixam R$ 80 mil. A média de despesas essenciais de três meses completos (R$ 38 mil, R$ 40 mil e R$ 42 mil) é R$ 40 mil. Excluir transferências internas e gastos não essenciais. A reserva cobre dois meses. Com a meta de seis meses, o objetivo é R$ 240 mil, faltam R$ 160 mil e o progresso é 33,3%. Trocar para USD com taxa ilustrativa de R$ 5 por dólar preserva os meses e o percentual. Ao reduzir a meta para dois meses a lacuna zera. Fechar descarta escolhas. Estes parâmetros são exemplos do protótipo.

Capturas da tela SwiftUI em teste isolado no Mac com estados iniciais simulados — [BRL](registros/liquidez/brl.png), [USD com cálculo aberto](registros/liquidez/usd.png) e [histórico incompleto](registros/liquidez/missing.png). O aceite com navegação autenticada continua pendente.

**Integração em V2-04/05 após V2-03.** Conciliar disponibilidade imediata e compromissos sem contar a reserva duas vezes. Somar despesas em centavos da moeda de origem e dividir pelo número de meses completos. Arredondar a média positiva uma única vez para cima ao centavo antes de calcular cobertura e meta, para não subestimar o orçamento. R$ 120.000,01 em três meses resulta em R$ 40.000,01 por mês. Dividir o disponível por esse orçamento mensal. Calcular a lacuna como o maior valor entre zero e a meta em dinheiro menos o disponível. Limitar a barra a 100% e preservar os meses efetivos. Com histórico incompleto, média nula ou fonte necessária inválida, explicar a pendência e suspender as conclusões afetadas. Câmbio ausente bloqueia a conversão e preserva o cálculo independente em moeda de origem. Manter a revisão de classificação prevista em Fluxo e reserva. A demonstração não libera o painel real nem o piloto. A [liquidez autenticada de teste no Mac](registros/liquidez.md) (`GET /api/analytics/liquidity-test-preview`) também não libera o painel real nem o piloto.

### 2.1. Patrimônio e fluxo

O [contrato atual](registros/contrato.md) permite comparação visual com uma PTAX única. O [schema](../../apps/api/prisma/schema.prisma) não garante moeda explícita em NetWorthSnapshot ou Goal. A [série histórica](../../apps/api/src/controllers/analytics.controller.ts) precisa de valores verificáveis por moeda. Proibir deduzir moeda pela preferência de tela ou preencher o passado com a cotação de hoje.

- **Teste M1 parcial para V2-01 e V2-04.** Com subtotal conhecido de R$ 120 e duas posições sem preço, mostrar esse subtotal e as duas ausências. Suspender o patrimônio líquido completo, pesos, variação total e qualquer projeção, alerta ou proposta que dependa deles. Preservar as consultas independentes. Restaurar somente após revalidar a cobertura.
- Cada saldo, posição, dívida e movimento identifica titular, origem, identificador estável, valor decimal original, moeda, data civil, instante de atualização, validade e versão. Registrar também vínculo com documento, conta e eventual substituição. Comparar fechamentos no mesmo perímetro em America/Sao_Paulo, do fim de D0 ao fim de D1, excluindo D0 dos fluxos.
- Exibir fontes válidas sobre declaradas, datas e pendências. Exigir critério documentado de validade por fonte. Sem critério, tratar a fonte como pendente. Inclusão de uma conta antiga é mudança de perímetro. Separar da variação econômica e bloquear comparação até reconstruir uma base comum. O [ensaio sintético de validade e perímetro no Mac](registros/validade-perimetro.md) usa prazos fictícios; a política definitiva por classe real continua aberta antes do piloto.
- Patrimônio líquido é a soma dos ativos menos o saldo devedor em aberto. Contar uma única vez caixa de corretora, posições e conta consolidada. Distinguir liquidez de valor de mercado. Não somar uma reserva de meta novamente. Sem confirmação de passivos, apresentar ativos conhecidos e lacuna.
- Transferência interna e compra de investimento trocam a composição. Pagamento de principal reduz caixa e dívida igualmente. Juros e tarifas são despesas. Compra no cartão gera despesa e passivo uma vez, pagamento da fatura liquida o passivo. Um par ambíguo exige conferência.
- Fluxo mensal separa realizado, previsto, recorrências, essenciais e discricionários. Mostrar renda líquida, despesas, compromissos restantes e saldo livre sem deduzir novamente uma despesa já paga. Sem dados suficientes, omitir a capacidade de aporte. Atribuir rendimentos, oscilação de mercado, impostos e custos somente com evidência. Toda diferença residual aparece como não conciliada e bloqueia conclusões dependentes.

**Testes de atribuição.** Uma entrada externa de R$ 100, uma despesa de R$ 40 e uma transferência de R$ 10 entre contas próprias aumentam o patrimônio em R$ 60. A transferência aparece no detalhe do fluxo e não altera o total. Se US$ 200 permanecerem constantes e a PTAX variar de 5,00 para 5,50, a alta de R$ 100 deve aparecer integralmente em câmbio e o rendimento deve ser zero.

### 2.2. Câmbio verificável

Para cada moeda de origem, usar saldo líquido inicial e final S0 e S1 e fatores de conversão F0 e F1 para a moeda escolhida. O fator da própria moeda é 1. A proposta para comparação histórica usa a PTAX de venda em BRL por USD de cada fechamento, inversa para USD. Em dia sem publicação prevista, usar a última publicação anterior identificada. Se a taxa esperada faltar, expirar ou for inválida, preservar os valores originais e suspender o consolidado.

**Variação = (S1 − S0) × F1 + S0 × (F1 − F0)**, somada entre moedas. A primeira parcela converte as mudanças dos saldos à taxa final. A segunda isola o câmbio sobre o saldo inicial. Mostrar a convenção na tela. Em conversão entre contas próprias, vincular as duas pernas e separar diferença entre taxa efetiva e referência de tarifas comprovadas. Não apresentar a variação como rentabilidade. Calcular em Decimal, arredondar ao exibir e identificar eventual ajuste de centavos.

| Fonte sintética | Início | Fim |
|---|---:|---:|
| Conta em reais | R$ 1.000 | R$ 1.100 |
| Conta em dólares | US$ 100 | US$ 100 |
| Dívida em reais | R$ 200 | R$ 200 |
| PTAX | 5,00 | 5,20 |
| Líquido em BRL | R$ 1.300 | R$ 1.420 |
| Líquido em USD | US$ 260,00 | US$ 273,08 |

O extrato contém uma entrada de R$ 150 e uma despesa de R$ 50. Em USD, a mudança dos saldos vale US$ 19,23 e o câmbio sobre os R$ 800 líquidos iniciais vale −US$ 6,15. Retirar a PTAX final deve ocultar ambos os totais finais convertidos. Nenhuma dessas taxas representa custo fiscal ou preço executável.

O primeiro incremento do [contrato de câmbio](registros/contrato.md) permite ao usuário consultar uma data no Mac. Diferenciar a cotação exata de uma publicação anterior. A consulta isolada não substitui a série de fechamentos patrimoniais de V2-01. O histórico semanal de teste usa o [calendário de julho de 1994 a dezembro de 2026](registros/fechamentos.md) e confere a publicação contra uma referência independente. Após 2026 exige a data exata. A atualização da agenda e a persistência versionada para o piloto continuam pendentes.

### 2.3. Documentos

**V2-02g no Mac.** A [prévia multipágina](registros/importacao.md#v2-02g--extrato-pdf-multipágina-no-mac) aceita até 12 páginas. No layout Santander textual em BRL, conferir cada saldo antes de exibir os totais. OCR, layout desconhecido ou divergência mantêm a revisão manual. O PDF não cria lançamentos no histórico.

**V2-02h no Mac.** A revisão local permite corrigir data e descrição, restaurar o original e conferir possíveis repetições entre páginas. Preservar valores, saldos e todas as linhas. Uma coincidência dentro do PDF não confirma duplicidade no histórico.

**V2-02i no Mac · somente teste.** A [conciliação do PDF](registros/importacao.md#v2-02i--conciliação-do-pdf-com-histórico-de-teste) compara as linhas revisadas com o histórico da conta corrente em BRL escolhida pelo usuário. O PDF e as linhas ficam no Mac. Além da simulação em memória, o Mac concluiu a consulta autenticada por HTTP em loopback com a API local e PostgreSQL descartável. Na base mínima, a interface exibiu um candidato único entre 37 linhas. Nenhum vínculo ou lançamento é gravado.

**V2-02j no Mac · verificado em dados sintéticos.** Nas [decisões manuais do PDF](registros/importacao.md#v2-02j--decisões-manuais-do-pdf), cada linha começa pendente. O usuário pode escolher um candidato da linha, inclusive em caso de ambiguidade ou descrição diferente. Cada lançamento só pode ser vinculado a uma linha por comparação. Acima de cinco candidatos por linha, exibir páginas de cinco e manter a indicação do candidato escolhido ao mudar de página. O botão **Fechar** fica fixo no rodapé durante a rolagem. Marcar uma linha sem vínculo, mesmo sem candidatos, não a classifica como nova. Permitir desfazer uma ou todas as decisões. Descartá-las com a comparação, sem persistir escolhas nem gravar lançamentos. O aceite interativo registrado para PR #29 (`6dabac7`) cobriu a escolha 6 de 6, desfazer e bloqueio entre linhas.

**V2-02k · confirmação de PDF somente no perfil de teste.** A etapa exige consentimento local explícito antes de enviar ao perfil de teste, prévia final e segundo consentimento antes da confirmação. `PDFImport.make(review:decisions:ledger:accountID:sourceIDs:)` ordena as chaves explícitas do dicionário por índice do documento e aceita de 1 a 200 índices válidos. Cada linha incluída exige comparação refeita, estados `.distinct` e `.noMatch`, ausência de coincidência interna em `review.possibleDuplicates`, data não posterior a `asOf`, valor assinado não zero como string decimal exata com ponto, duas casas e até 12 inteiros, descrição válida conforme `bankImport.controller`, ID explícito único no padrão `[a-zA-Z0-9_.:-]{1,100}`, `coverageReady == true`, conta corrente em BRL e ledger válido. As demais linhas são ignoradas e a prévia identifica o lote parcial. Erros de contrato retornam `APIError.invalidResponse`. A API omite versão e IDs de origem no payload do recibo, enquanto a tela do recibo, somente enquanto aberta, os apresenta a partir do rascunho local e distingue IDs de origem dos IDs internos de transação. A API guarda hash do pedido, versão e identificação. O timeout consulta o estado do pedido antes de repetir. A reversão é atômica para o lote: só pode ser acionada pela tela do recibo enquanto aberta e recusa o lote inteiro se qualquer linha criada não estiver intacta.

V2-02k passou 547 testes SwiftPM, 621 testes Xcode para Mac e 164 testes de API em PostgreSQL descartável; a compilação Release para macOS concluiu sem assinatura e a integração foi repetida cinco vezes. Em uma cópia Debug instrumentada, um rascunho sintético injetado no painel percorreu HTTP loopback, Express e PostgreSQL descartável: saldo de R$ 952,36 antes e R$ 940,01 após confirmar uma saída de R$ 12,35. Em uma execução sintética separada, a automação AppKit acionou o botão destrutivo na folha de confirmação; `POST /api/transactions/import/reverse` respondeu HTTP 200, a tela mostrou **Lote revertido** e, no banco descartável, restaram um lançamento ativo, um removido logicamente e um recibo revertido, com saldo restaurado a R$ 952,36. São verificações locais com dados sintéticos, sem homologação HTTPS, login manual ou seleção manual de arquivo, e não liberam o piloto. Não enviar PDF bruto nem usar documentos reais.

**V2-02l · importação integral de PDF no Mac · PR #31 integrado à `main` (`a8f6205`).** V2-02l é uma etapa separada do modo parcial V2-02k, já integrado pelo PR #30 (`7e93583`). `PDFCompleteImport.make(review:decisions:ledger:accountID:manifest:) throws -> BankImportDraft` exige que toda linha da revisão esteja manualmente `.linked` a um candidato ainda válido e exclusivo, ou declarada no manifesto como nova e `.noMatch`, inclusive se antes estava pendente ou `.distinct`. A comparação dos vínculos é refeita sobre a revisão atual. Para validação e ordenação, a função cria uma cópia de `PDFDecisions`, marca nela as linhas declaradas novas como `.distinct` e delega a `PDFImport.make`; as decisões exibidas na tela não são alteradas.

O manifesto tem no máximo 32768 bytes, sem cabeçalho, uma linha por movimento novo, separadores `;` e LF ou CRLF, com quebra final opcional. Cada linha contém índice 1-based, data ISO, valor assinado canônico e ID estável fornecido. Exemplo fictício: `2;2026-12-10;-47.64;ORIGEM-7WX` representa débito de R$ 47,64 na segunda linha da revisão; o ID não é derivado do índice. O índice, a data e o valor precisam coincidir exatamente com a revisão; nunca gerar IDs. Recusar espaços, zeros à esquerda, sinal `+`, ambiguidades, omissões, linhas excedentes, índices repetidos, linha vinculada no manifesto, duplicidade interna entre novas, conta inválida, mais de 200 novas ou nenhuma nova. Erros retornam `APIError.invalidResponse`.

Na interface do Mac, o seletor **Modo de importação** oferece **Parcial** e **Integral**. No modo integral, **Manifesto de novas linhas** recebe as linhas novas; **Preencher modelo de novas linhas** fornece índices, datas e valores conhecidos e deixa cada ID em branco para preenchimento. **Prévia integral** lista somente as linhas novas do manifesto e informa a quantidade de linhas vinculadas, sem exibir os detalhes das linhas vinculadas. Exigir dois consentimentos distintos, um antes do envio e outro antes da confirmação. Preservar dados fictícios. O PR #31 (`a8f6205`) integrou V2-02l à `main`.

V2-02l passou 557 testes SwiftPM e 632 testes Xcode para Mac, incluindo PDF sintético de duas páginas gerado em memória com confirmação simulada; o build Release para Mac concluiu sem assinatura. No ensaio Mac Debug AppKit, o leitor real abriu automaticamente um PDF textual fictício de três páginas, com 37 linhas: vínculo do candidato já registrado de −R$ 47,64 e 36 novas com IDs sintéticos fornecidos. ID duplicado bloqueou a prévia e a correção a reabilitou. Na primeira rodada, dois cancelamentos (antes do envio e na prévia assinada) mantiveram R$ 952,36 e não criaram recibo; os dois consentimentos foram separados. A prévia listou as 36 linhas novas do manifesto e a quantidade vinculada; confirmação e reversão transmitiram as mesmas 36 linhas JSON exatas por HTTP loopback a Express e PostgreSQL descartável, sem enviar o PDF. A conferência SQL por data, descrição, valor e multiplicidade não encontrou divergências; após confirmar havia 37 lançamentos ativos e saldo de R$ 3.360,94. Após reversão, havia um ativo, 36 removidos logicamente e saldo de R$ 952,36.

Uma segunda rodada repetiu o caminho de sucesso em banco novo com as fontes idênticas às de `950455d`, conferidas com `cmp`: a prévia listou as mesmas 36 linhas novas e informou a quantidade vinculada; gravação e reversão usaram as mesmas 36 linhas JSON exatas, com HTTP 200, mesmas contagens e saldos e zero divergências após gravar. A primeira rodada ocorreu antes da última mudança de texto e da guarda de 200 da interface; a segunda confirmou o caminho de sucesso com a versão final. O ensaio não incluiu HTTPS, login manual nem escolha manual do arquivo e não é evidência de produção.

Uma terceira rodada em outro banco novo, com as fontes de `950455d`, revalidou os dois cancelamentos na versão final. O login automatizado e o logout responderam HTTP 200. O primeiro cancelamento ocorreu antes de qualquer envio de linhas. Só o segundo teve um POST de prévia, com 36 linhas e HTTP 200. Não houve confirmação nem reversão. Após cada cancelamento, a conferência SQL mostrou um lançamento ativo, nenhum removido, nenhum recibo e saldo de R$ 952,36. Não houve escolha manual do arquivo nem homologação HTTPS.

Em 17/12/2026, o titular entrou por HTTPS na versão Release do Mac e escolheu manualmente o PDF fictício. A [homologação por HTTPS](registros/importacao.md#pdf-fictício-por-https-no-mac) distingue essa sessão dos testes automatizados. Em Debug instrumentado, os dois cancelamentos preservaram R$ 952,36. A confirmação das 36 linhas novas elevou o saldo a R$ 3.360,94 e a reversão pelo recibo aberto restaurou o saldo e o lançamento original.

Seguir a [especificação de importação](registros/importacao.md). Começar por CSV e OFX, depois XLSX, PDF textual, digitalização e fotos PNG/JPEG. A prévia mostra original ao lado da extração, página ou linha, moeda, data, sinal, confiança e motivo de rejeição. Diferenciar recibo de extrato. Um recibo pode comprovar uma compra já registrada.

Processar em ambiente privado, sem executar macros, fórmulas ou instruções do conteúdo. Limitar tamanho e páginas antes da extração. Tratar arquivo protegido, formato inválido, extração indisponível mesmo com HTTP 200, subtotal com desconto e moeda ambígua. Exigir confirmação humana de valores incertos. Conferir contagem, totais por moeda e saldos de abertura e encerramento quando disponíveis. Sem evidência suficiente, manter pendente. Descartar temporários ao cancelar ou sair. Nenhum arquivo segue para a IA.

Na escrita de teste consentida de V2-02k, exigir prévia final, consentimentos separados, identificador idempotente e consulta de estado após timeout. A repetição não pode duplicar lançamentos. Manter reversão auditável atômica, limitada à tela do recibo aberta e ao lote cujas linhas criadas estejam todas intactas. Qualquer expansão além do perfil de teste requer autorização e homologação próprias.

### 2.4. Metas e alertas

O [cálculo atual](../../apps/api/src/controllers/goal.controller.ts) aproxima meses por blocos de 30 dias. Para V2, contar datas civis de aporte futuras até o vencimento inclusive, ajustando dia inexistente para o último dia do mês. Excluir aportes já realizados. Usar a moeda da meta e uma reserva explicitamente vinculada. Sem moeda confirmada, pedir revisão. Uma reserva não financia duas metas simultaneamente.

No cenário nominal sem rendimento, dividir a diferença positiva entre objetivo e reserva pelos aportes restantes. Arredondar para cima ao centavo e ajustar o último aporte. Meta atingida dispensa aporte. Meta vencida ou sem datas úteis mostra a lacuna e oferece rever o prazo. Estender seis para oito aportes de R$ 800 cobre R$ 6.000 com último aporte de R$ 400.

Mostrar separadamente a insuficiência do plano e a capacidade de corrigi-la. Emitir alerta financeiro apenas se a insuficiência persistir em todas as hipóteses válidas, com cobertura completa dos dados necessários. Se a faixa atravessar o objetivo, indicar incerteza. Sem premissas verificáveis para conversão futura, suspender o diagnóstico entre moedas.

Cada alerta traz regra, impacto, período, evidência, incerteza e ação possível. Priorizar pendência de dados antes do alerta dependente. Permitir investigar, simular, adiar até uma data ou dispensar, sem alterar o plano. Identificar por titular, servidor, meta e regra. Reabrir após mudança material documentada ou fim do adiamento. Resolver apenas por nova evidência. Nunca emitir ordem ou fazer transferência.

## 3. Experiência Apple e privacidade

- **Mac primeiro.** Abrir em Revisão, com período e moeda persistindo durante a navegação. A barra lateral reúne Patrimônio, Fluxo, Investimentos, Planejamento e Documentos. Alertas aparecem junto à origem. O copiloto opcional abre no contexto selecionado. Garantir navegação por teclado, VoiceOver, redimensionamento e leitura sem depender de cor. Exibir carga, vazio, falha parcial, horário da última atualização e nova tentativa.
- **iPad e iPhone.** Preservar B12 nos três destinos. Iniciar as novas telas do iPad somente após aprovação do piloto e oito semanas de uso efetivo no Mac. Contar desde o início do piloto, incluindo as seis semanas se houver uso. Registrar localmente as semanas com uma revisão concluída. Semanas sem uso não contam. Testar lista e detalhe em Split View. Para o iPhone, prever resumo e evidências após o piloto. Manter testes, correções e homologação da consulta 1.2 nos três destinos desde já. Seguir o [plano de conexão privada](registros/conexao-ipad.md). Cada dispositivo autentica na API HTTPS privada, independente do Mac de uso diário, sem portas públicas ou acesso direto ao banco.
- **Sessão.** Aplicar isolamento por servidor e usuário a arquivos, alertas, simulações, cache e respostas tardias. Testar duas expirações simultâneas com uma renovação, saída offline, troca de usuário e troca de servidor. Exigir zero dados residuais na interface. Ocultar valores no alternador. Dados offline autorizados levam data e validade, sem gerar diagnóstico novo sobre dados vencidos.

## 4. Inteligência e planejamento ampliado

Evoluções condicionadas ao piloto. Patrimônio familiar, Open Finance e ampliações de fluxo continuam sem fase definida e não são pré-requisitos do piloto. Cada etapa exige contrato, exemplos adversos e decisão de liberação própria.

| Frente | Resultado esperado | Limite de aceite |
|---|---|---|
| Patrimônio global e familiar | Imóveis, participações privadas, previdência, cripto e exterior com fração de propriedade, dívida, liquidez e data de avaliação | Somar uma propriedade conjunta uma vez. Revogar acesso remove a visão compartilhada. Avaliação vencida suspende o total afetado |
| Open Finance | Conectar fontes mediante consentimento por instituição, escopo e prazo | Demonstrar revogação, falha parcial e reconciliação com documento manual sem duplicar movimentos |
| Estratégia e investimentos | Registrar objetivos, horizonte, liquidez e tolerância ao risco. Confirmar alocação alvo e comparar classe, emissor, indexador, moeda, custos, impostos e referência compatível | M1 incompleto mostra subtotal e quantidade sem preço. Bloquear pesos e proposta. Separar moeda de apresentação de exposição econômica |
| Fluxo e reserva | Identificar assinaturas, despesas atípicas e meses de despesas essenciais cobertos por recursos líquidos | Explicar janela e exclusões, permitir corrigir classificação e suprimir alerta se o histórico for insuficiente |
| Pesquisa contextual | Simular uma troca de ativos sem executar ordens. Mostrar mudança na concentração por emissor, sobreposição entre posições diretas e fundos, exposição econômica a moedas e efeito na meta | Obter dados genéricos de fonte externa com data e cobertura. Exibir componentes comuns uma só vez na decomposição de cada posição. Se faltarem dados de composição ou premissas da meta, suspender apenas as conclusões afetadas. Não criar catálogo genérico de mercado |
| Cenários de vida | Reutilizar o motor reversível de V2-05. Validar o cálculo antes da interface mínima de comparação. Comparar aposentadoria, imóvel ou amortização com o plano vigente. Variar inflação, despesas, impostos, câmbio e retorno | Começar com cenários determinísticos. Só admitir Monte Carlo após validar hipóteses, correlações, semente reproduzível e sensibilidade. Exibir intervalos e limites do modelo |
| Copiloto | Explicar uma parcela ou comparar duas hipóteses com referências aos cálculos | Reproduzir cada número sem IA e recusar explicação sem evidência. Falha do modelo preserva toda a consulta |

### Uma camada de cálculo

O painel, o copiloto e o MCP consultam as mesmas operações determinísticas versionadas. O Dinheiro calcula patrimônio por data, decompõe a variação por período e projeta a meta. Cada resultado financeiro inclui cobertura, datas de referência das fontes, moeda e premissas aplicáveis. Um agente interpreta o resultado pronto. Não delegar à IA soma de lançamentos, classificação de resíduos ou busca por similaridade para determinar valores.

Para testar paridade, fixar universo, versão, período, moeda e premissas. Comparar os valores exatos antes da redução de campos. A saída externa deve coincidir com a transformação autorizada do resultado interno, inclusive na faixa e nas datas. Uma lacuna bloqueante precisa produzir a mesma indisponibilidade nos dois canais.

### Contrato de IA

Manter [regras de IA do PRD 1.2](PRD.md#41-copiloto-financeiro-no-mac) e [piloto sintético](registros/piloto-ia.md). Começar desligado. A pessoa escolhe modo, modelo e provedor. Identificar a rota de cada resposta. Cálculos, conciliação e alertas são determinísticos. O modelo recebe fatos autorizados e só produz explicações. Validar números e referências antes de exibir. Rejeitar afirmações sem suporte e preservar a explicação aritmética.

1. Local exige consentimento e destino privado validado. Testar cotação ausente, resposta inventada e indisponibilidade. Exigir detecção de todas as divergências numéricas da bateria sintética antes de avaliar a nuvem.
2. Nuvem exige autorização específica por chamada e validação no backend. Mostrar finalidade, destino, modelo, agregados exatos, custo máximo e saldo dos limites diário e mensal. Excluir texto livre, documentos, transações, posições individuais, identificadores e segredos. Alterações invalidam a autorização. Reservar custo em USD atomicamente. Sem preço ou orçamento, bloquear. Timeout não autoriza repetição nem liberação automática.
3. Híbrido começa localmente. A segunda opinião externa sob pedido passa a ser um uso do MCP opcional na proposta 2.0. Retirar a entrega separada de segunda opinião na nuvem. Preservar o modo Nuvem do PRD 1.2 e seus controles. Sem cliente e destino validados, manter apenas a resposta local no modo híbrido. Cancelar mantém a análise local. Nenhuma falha dispara troca automática de provedor. Histórico apagável guarda somente metadados operacionais e preserva controles de gasto.

### Análise externa com MCP

O titular pode querer discutir a semana no Codex, Claude, Hermes ou Grok Bot. Um único [contrato MCP privado](registros/mcp.md) deve permitir selecionar cliente e finalidade e liberar uma cópia limitada, com prévia e autorização independentes. Na fase 5, a segunda opinião externa cobre somente patrimônio por data e decomposição da variação por período. A comparação de cenários permanece no copiloto interno. Compartilhar cenários exigiria novo contrato. O perfil padrão informa faixas e moeda, com direção para a variação, sem valores exatos. O modo de agregados exatos exige escolha explícita. Desidentificação não garante anonimato. O canal local não controla o destino posterior da conversa.

Para comparar opiniões, o titular pode entregar o mesmo resumo imutável a vários agentes. Exigir uma autorização por agente, com a mesma versão e os mesmos bytes. Alterar moeda, período, perfil ou campos invalida a comparação. A auditoria distingue os destinatários e cada envio aumenta o número de terceiros com acesso.

Incluir uma opção de leitura de lançamentos selecionados por agente, desligada por padrão e separada da comparação entre agentes. Exigir consentimento explícito por entrega e processamento local verificável. Proibir anexos brutos, identificadores de conta e escrita. A nuvem continua limitada aos agregados do PRD 1.2.

| Etapa | Dependência e aceite |
|---|---|
| MCP-01 · demonstração isolada | Usar só [dados fixos fictícios](../../apps/mcp-demo/README.md). Conferir descoberta, chamada e recusa de parâmetros por cliente. Distinguir CLI Grok de Grok Bot hospedado |
| MCP-02 · consentimento sintético no Mac | Na fase 5, após V2-09 e MCP-01, vincular prévia ao cliente e testar revogação, expiração, concorrência e prevenção de reconstrução por diferença entre clientes |
| MCP-03 · avaliação de uso real | Após MCP-02 e revisão de privacidade, exigir autorização específica, prova de destino e retenção e os controles do contrato. Continuar bloqueado se algum requisito faltar |
| MCP-04 · leitura opcional de lançamentos | Na fase 5, testar com dados fictícios a autorização independente por agente e a revogação. Dados reais dependem de MCP-03 e aprovação específica de privacidade. Exigir prova de que nenhuma linha sai para a nuvem |

## 5. Parecer independente e decisões editoriais

O parecer revisado de Fable 5.2, encaminhado pelo titular, substitui as recomendações de corte anteriores. Fable atua como consultor externo. A proposta retém a conciliação como prioridade, adota o painel fixo e mantém cenários, pesquisa contextual e MCP opcional na ordem da seção 2.

O titular confirmou a inclusão da leitura opcional por agente, da comparação sobre uma cópia idêntica e do prazo para novas telas do iPad. A confirmação é de escopo. A demonstração usa dados fictícios e a homologação do PRD 1.2 continua nos três destinos.

As referências de produto foram a [plataforma Decade](https://decade.com/platform/features), o [manifesto](https://decade.com/manifesto) e a [documentação MCP](https://decade.com/docs/mcp). A proposta não depende de integração com a Decade.

## 6. Validação e decisão de continuidade

**Antes do piloto**, exigir aprovação integral dos casos V2-01 a 06, incluindo falhas, acessibilidade, isolamento de sessão e restauração após cancelamento. Registrar versão, ambiente, entradas sintéticas, resultado esperado, observado e evidência sanitizada. Revisão independente pelo Codex Sol 6.2 com esforço médio ao final de cada etapa, seguida de reprodução pelo coordenador. Preservar os [bloqueios de B12](registros/aceite-consulta.md).

**Conferir cada fonte e cada parcela da variação separadamente**, além do total por moeda. Exigir igualdade ao centavo após ajustes documentados de arredondamento. Injetar R$ 10 a mais no caixa e R$ 10 a mais na dívida. O teste precisa detectar as duas divergências e reprovar o fechamento mesmo com líquido correto.

Na conferência sintética da planilha de contas no Mac, a diferença de cada total é comparada ao limite de 0,5% sobre o módulo da referência, sem arredondamento intermediário. Qualquer diferença por conta mantém o bloqueio. Esse indicador cobre somente os saldos das contas. A [proposta de persistência](registros/persistencia-piloto.md) aguarda aprovação.

**Durante seis semanas consecutivas**, comparar cada fechamento com uma planilha independente produzida a partir dos documentos originais, com o mesmo universo, datas e taxas. Não derivar a planilha da exportação do app. Registrar localmente, com consentimento, sem telemetria externa.

| Medida | Critério proposto |
|---|---|
| Exatidão | Seis de seis fechamentos reproduzíveis, diferença absoluta dividida pelo módulo da referência inferior a 0,5% por moeda, zero diferença sem causa. Para referência zero exigir igualdade ao centavo. Reconciliar qualquer diferença antes de avançar |
| Compreensão | Em pelo menos cinco semanas, identificar variação, principal causa e situação da meta em até cinco minutos sem ajuda |
| Utilidade | Registrar retorno espontâneo na quarta semana e ao menos uma decisão fundamentada ou simulação relevante no ciclo. Manter o plano é uma decisão válida |
| Segurança | Zero vazamento, ordem, gravação indevida ou envio externo não autorizado. Uma ocorrência interrompe o piloto |

Se a conciliação falhar, corrigir a origem e repetir o ensaio antes de ampliar escopo. Se os números fecharem e o uso não se sustentar, revisar a pergunta semanal com o titular. O piloto individual avalia utilidade pessoal e não demonstra adoção geral.

**Decisões ainda abertas** incluem fontes e política de validade por classe, homologação da convenção cambial, armazenamento e retenção de documentos, ambiente privado, consentimentos e início do piloto. Até essas decisões, limitar o desenho a exemplos sintéticos. Ficam fora do produto proposto ordens, movimentação de dinheiro, contratação de crédito e transmissão de obrigações fiscais.
