# B12 — Aceite da consulta em 12/12/2026

**Bloqueada para homologação.** A00–B11 cobrem a implementação local para macOS. A base é `49b116e7e6c091e7490be81611fe156655e074c8` em `feat/apple-native`, com alterações ainda sem commit no primeiro ensaio. O executável Release daquele ensaio tem SHA-256 `d5a1709b370c8880aa0789cd4338ad8666e9faf48be1e43323017068dd8326fe`. Repetir as verificações para qualquer nova revisão.

## B12 · Rodada 12 em 15/12/2026

**Bloqueada para liberação.** Base `195c52f`, macOS 27.2.1 arm64, Xcode 27.3 (27C47), simuladores iPhone 18 Pro e iPad Pro 13″ M5 com iOS 27.2. O código do app no início da rodada era igual ao de `f2724da`. Rodei `swift test --package-path apps/ios` com diretório temporário e os 517 testes passaram. Os três builds Release anteriores continuam registrados na rodada 10. Nesta rodada usei cópias Debug isoladas e servidor HTTP sintético em loopback. O servidor de teste ignora a senha.

### Mac · A09 e sessão

Na janela de teste com WindowGroup, ContentView e MacCommands, inseri dados fictícios nos editores em foco via NSTextView. Eventos locais de Tab mudaram os campos e Return enviou o formulário. Dois 401 provocaram uma renovação. ⌘2 mostrou R$ 100 e US$ 20 separados, ⌘3 mostrou a transferência de 10 com moeda não informada, ⌘4 preservou o CDB de R$ 90 diante do 503 da avaliação e ⌘1 voltou à visão geral. ⌘W fechou a janela e o servidor recebeu logout com resposta 200. A digitação física e a ativação do botão Sair por teclado seguem sem comprovação.

### Simuladores · A09, B05 e M1

O XCUITest temporário `R10/testMatrix` passou nos dois destinos em pt-BR com texto de acessibilidade M. O código das telas permaneceu intacto. A sequência cobriu entrada de A, saldo mensal 60, falha exclusiva de M1, recuperação, contas em moedas separadas, paginação com 29/02, rotação, saída e entrada de B com contas vazias. Cada servidor registrou uma consulta de investimentos e duas avaliações (503 e 200). As capturas de paisagem via app.screenshot() saíram recortadas nos dois destinos, apesar de a árvore conter o dia 29/02.

- **iPhone.** O gesto genérico de rolagem passou na verificação de interatividade, mas a imagem ainda mostrava o CDB sob o cabeçalho. Repeti o fluxo e arrastei dentro da Carteira após Tentar novamente. Em `dragout-topo2.png`, CDB Banco e R$ 90,00 aparecem inteiros. Em `dragout-meio.png`, também se leem o subtotal de R$ 120,00, as duas ausências e o aviso de que o valor é parcial. O corte inicial se recupera por gesto.
- **iPhone · rotação.** Em uma execução separada, a captura por XCUIScreen confirmou a página 2, a despesa de R$ 40 e o dia 29/02/2024 em paisagem e na volta ao retrato. A primeira tentativa falhou no seletor de saída. A repetição com o rótulo Sair passou e o servidor recebeu logout.
- **iPad.** A tela cheia mostrou o CDB, o subtotal e o aviso em `pad-topo.png`. Em um host de 390 × 790 pt e classe compacta, a rolagem por gesto após a recuperação mostrou a linha do CDB e o aviso inteiro em `compactout-meio.png`.
- **iPad · janela do sistema.** Arrastei a alça inferior de 1.032 × 1.376 para 375 × 910 pt após recuperar a avaliação. A primeira tentativa também falhou ao procurar a saída pelo identificador. Na repetição com alternativa pelo rótulo, a Carteira voltou a exibir CDB e subtotal após novas consultas de investimentos e avaliação. Os gestos alcançaram a seção fiscal e voltaram ao topo. A saída retornou ao formulário e gerou logout 200. As abas ainda cobrem parte do aviso na captura do topo. A janela flutuante não comprova Split View com outro app.

### A09 e B07 · regressão ao trocar de largura

Na base `195c52f`, o roteiro `back.swift` abriu Lançamentos na página 2 e reduziu a janela do iPad para 375 × 910 pt. A tela voltou à página 1 e o teste falhou ao procurar 29/02, antes da restauração. Ver `backout-pagina2.png` e `backout-janela.png`.

Na correção `c3efd48`, AppNavigation mantém em memória apenas o número da página na sessão iOS. Isso também preserva a página ao alternar seções. A tela reconstruída consulta o servidor de novo. No Mac o estado permanece local. O mesmo teste passou pelo ponto de falha com a despesa de R$ 40 em 29/02 na página 2. A tentativa seguinte de ampliar a janela pelo sistema de coordenadas do app não alterou a largura e a asserção de largura falhou.

Com coordenadas do sistema em `restore.swift`, a janela passou de 1.032 × 1.376 para 375 × 910 pt e voltou a 1.032 × 1.376 pt. O teste passou, reencontrou 29/02 na página 2 nos dois tamanhos e terminou com logout 200. No iPhone, `phonefix.swift` verificou a rotação na página 2, saiu de A e abriu o extrato de B na página 1 sem o lançamento de A. A captura `phonefixout-sessaoB.png` mostra a lista vazia.

Os 517 testes do núcleo passaram novamente. Os builds Release de macOS e simulador iOS genérico passaram com `CODE_SIGNING_ALLOWED=NO`. Os testes de interface usaram cópias Debug com identificadores próprios.

**Limites e reprodução.** O kit local `Dinheiro-B12-195c52f.zip` reúne roteiros, capturas sintéticas e registros HTTP sanitizados. As execuções locais não cobrem um servidor HTTPS de homologação com conta descartável, indisponível nesta rodada. Permanecem pendentes autenticação do proprietário e Keychain em dispositivo físico, VoiceOver falado, percurso pelo botão Sair no Mac e Split View. Não liberar o piloto.

## B12 · Rodada 11 em 15/12/2026

**Bloqueada para liberação.** Base `c4388b8`, macOS 27.2.1 arm64, Xcode 27.2 (27B52), simuladores iPhone 18 Pro e iPad Pro 13″ M5 com iOS 27.2. O diff de `f2724da` até esta base contém apenas este registro. A rodada 10 documenta os três builds Release e as suítes do Xcode, sem mudança de código desde então. Reexecutei o núcleo via SwiftPM com 517 testes aprovados. Nesta rodada compilei cópias Debug com identificadores próprios e entradas de teste temporárias. O app instalado ficou intacto.

### A06–A11 · Sessão HTTPS local

Usei as rotas originais de autenticação e contas, Express com TLS em 127.0.0.1 e PostgreSQL 17 descartável por socket Unix. Nenhum job ou servidor pessoal. O processo de teste usou a configuração de cookie de produção em ambiente isolado, com segredos efêmeros e usuários fictícios. Apenas um novo simulador descartável de iPhone confiou na autoridade local. O servidor, o banco e o simulador foram encerrados e o simulador descartável foi excluído.

- O login de A emitiu cookie Secure e HttpOnly. Após expirar o acesso de quatro segundos, duas consultas concorrentes a contas receberam 401. Uma única renovação recebeu o cookie anterior e devolveu outro, diferente, com ambos os atributos. As duas consultas e a leitura da tela responderam 200 com o novo cookie. A tela mostrou R$ 100 e US$ 20 separados.
- A saída usou o cookie novo. O login de B chegou sem cookie de A. A tela mostrou lista vazia. Após as duas saídas, a base tinha três registros de renovação e zero ativos. A entrada foi programática via SessionStore. Este teste local não comprova o servidor de homologação, a autenticação do proprietário ou o Keychain físico.

### Navegação, recuperação e texto ampliado

| Ensaio | Evidência e limites |
|---|---|
| Mac · A09, B05 e extrato | AppNavigation, CurrencyDisplay, FinanceViews e MacCommands em janela de teste com login e saída programáticos. O servidor HTTP fictício registrou uma renovação para dois 401. A tela inicial exibiu receitas 100, despesas 40 e saldo 60. Eventos de teclado enviados à própria janela abriram Contas (⌘2), Lançamentos (⌘3) e Carteira (⌘4). Contas separou 100 BRL e 20 USD sem PTAX. Cliques locais em Próxima e Anterior alternaram a transferência de 10 e a despesa de 29/02/2024. O lançamento de transferência indicou moeda não informada. Após a troca de sessão, ⌘2 mostrou a lista vazia de B. |
| Mac · M1 | Com a carteira dentro da navegação, falha 503 da avaliação preservou o CDB de R$ 90. O clique local em Tentar novamente trouxe subtotal de R$ 120 e duas posições sem marcação. Uma consulta de investimentos e duas avaliações. Peso e proposta ausentes na área inspecionada. |
| iPhone · CDB | O executor de XCUITest voltou a travar antes do login. Na cópia que inicia em Carteira, usei o ScrollView existente com deslocamentos programáticos e espera de 850 ms por posição, texto de acessibilidade M e resposta parcial desde a primeira consulta. A linha do CDB e R$ 90 aparecem inteiros no topo, o subtotal e o aviso completos na posição seguinte e o resumo fiscal no fim. Não observei truncamento permanente nessa sequência. Continua pendente repetir por gesto após a recuperação do erro. |
| iPad · A09 | Em um host de 900 pt de altura, alternar largura e classe de tamanho de 1.000 pt regular para 390 pt compacta e voltar preservou Carteira e o CDB de R$ 90. A avaliação fica parcialmente sob as abas na captura compacta. O ensaio não cobre Split View real nem a rolagem nessa largura. |

### Tempo de entrada e atualização

Dez pares por destino, um destino por vez. No Mac e nos dois simuladores, usei as mesmas rotas reais de login, resumo e fluxo em servidor descartável HTTP local, com PostgreSQL e dados fictícios. O painel usou 100 BRL e 20 USD, taxa fixa 5, receita 100 e despesa 40. Os 30 logins, 30 saídas, 60 consultas de resumo e 60 de fluxo responderam 200. Não houve consulta externa de PTAX.

| Destino | Entrada mediana / máxima (ms) | Atualização mediana / máxima (ms) |
|---|---:|---:|
| Mac | 94,24 / 109,98 | 26,20 / 33,99 |
| iPhone | 94,03 / 324,08 | 26,53 / 44,63 |
| iPad | 81,53 / 131,21 | 17,83 / 42,58 |

Relógio monotônico desde a chamada de signIn ou a troca de identidade de OverviewScreen até os dois eventos onAppear dos cartões e do gráfico. Inclui autenticação na entrada e consultas no loopback. Exclui digitação, navegação externa ao painel e apresentação física do quadro. Estes números Debug não são comparáveis aos de montagem isolada da rodada 10 nem definem meta de produção.

**Reprodução e pendências.** O kit local `Dinheiro-B12-c4388b8.zip` reúne os roteiros, amostras, capturas sintéticas e contagens sanitizadas. Seguem pendentes a validação no servidor HTTPS de homologação com conta descartável, biometria e Keychain em aparelho, VoiceOver falado, teclado desde o formulário até a saída, Split View real e verificações de rolagem indicadas acima. Não liberar o piloto.

## B12 · Rodada 10 em 15/12/2026

**Bloqueada para liberação.** Código `f2724da`, macOS 27.2.1 arm64, Xcode 27.2 (27B52), iPhone 18 Pro e iPad Pro 13″ M5 simulados com iOS 27.2. Dados fictícios. Sem uso do servidor pessoal. Esta rodada não altera o aplicativo instalado.

### Compilação e testes

SwiftPM passou em 517 testes. Em Debug, o Xcode passou em 578 testes no Mac e 539 em cada simulador. Testes hospedados numa cópia de `git archive` com identificadores de pacote exclusivos para não substituir a instalação. Release compilou nos três destinos no checkout original, sem assinatura de distribuição. Com `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`, usar `swift test --package-path apps/ios` e repetir `xcodebuild -project apps/ios/Dinheiro.xcodeproj -scheme Dinheiro -destination "$DESTINO" -configuration Debug -parallel-testing-enabled NO test` e `-configuration Release CODE_SIGNING_ALLOWED=NO build` para cada destino, com DerivedData separado. O último comando substitui os parâmetros a partir de `-configuration`.

### Matriz de consulta

Nos dois simuladores, o XCUITest descartável `R10/testMatrix` percorreu o app em pt-BR com texto ampliado. Um servidor HTTP em 127.0.0.1 por destino respondeu com dados sintéticos. O servidor aceita login simulado e não verifica senha nem cookie Secure. Os testes finais passaram separadamente das medições, após interrupção inicial do executor no iPhone e uma tentativa no iPad que não passou do login. Não atribuí essas duas falhas ao produto.

| Cenário | Evidência e limite |
|---|---|
| A06–A11 · Sessão | Nos dois simuladores, painel e fluxo receberam 401, um único POST de renovação respondeu 200 e as duas consultas passaram. Após logout de A e entrada de B, Contas mostrou a lista vazia sem o saldo de 100. |
| B05 · Moedas | Nos dois simuladores, PTAX indisponível, contas de 100 BRL e 20 USD em grupos separados. O teste exigiu os dois valores e recusou 120 na tela de contas. |
| Resumo e transferência | Saldo de 60 na interface dos dois simuladores. A captura do iPad mostra o gráfico de receitas 100 e despesas 40. O servidor enviou saldo 60, mas o cliente calcula a diferença. Extrato com transferência de 10. |
| Extrato | Próxima abriu a página 2 com 29/02/2024. A data permaneceu na árvore de acessibilidade durante a rotação. Anterior voltou ao lançamento de 10. A captura durante a transição não comprova o layout estabilizado. |
| M1 parcial e recuperação | Uma consulta de investimentos e duas avaliações por simulador. O primeiro 503 da avaliação preservou o CDB de R$ 90. Tentar novamente trouxe subtotal de R$ 120 e duas ausências. O XCUITest verificou a ausência de 999,99 e de proposta. A ausência de peso na área visível da avaliação foi conferida apenas nas capturas. |
| M1 no Mac | O XCUITest do Mac expirou ao habilitar automação. Em NSHostingView 720 × 540 com PortfolioScreen e LoadStateView originais, o envio de eventos locais de mouse ao botão repetiu somente a avaliação. Uma carga de carteira e duas de avaliação. Capturas antes e depois confirmam CDB de R$ 90, falha seguida do subtotal de R$ 120 e duas ausências. O ensaio usa closures, sem detalhes adicionais da carteira ou sessão completa. |
| B05 e A11 · Rede e expiração | Após travamento do executor de UI em uma nova rodada, usei um host descartável com SessionStore, FinanceRepository e AccountsScreen originais em cada simulador. Depois da primeira consulta, o servidor fechou o socket de escuta por sete segundos. A tela mostrou falha e Tentar novamente. Após reabrir a porta, remontar a tela recuperou 100 BRL e 20 USD. Na consulta seguinte, 401 em contas e na renovação encerrou a sessão e o host exibiu o aviso de expiração sem saldos. Não houve clique de recuperação neste ensaio nem desligamento do Wi-Fi. |
| Acessibilidade | Texto ampliado `UICTContentSizeCategoryAccessibilityM` nos simuladores. Na captura `phone-recuperacao.png`, o cabeçalho encobre parcialmente a linha do CDB e os R$ 90,00. A presença do valor na árvore não comprova que ele fica inteiro ao rolar. Repetir com a rolagem estabilizada antes do aceite. Faltam VoiceOver falado, teclado de ponta a ponta no Mac e Split View no iPad. |

### Medições de apresentação do painel

Dez montagens e dez atualizações por destino em Release com testabilidade, usando a mesma massa em memória (100 BRL e 20 USD, taxa 5, receita 100 e despesa 40). Relógio monotônico da criação do host de OverviewScreen até os eventos onAppear dos cartões e do gráfico. Na atualização, troca de identidade como na barra do painel. O ensaio não mede login, rede, servidor ou a apresentação física do quadro. A rodada 8 partia do login e não é comparável.

| Destino | Montagem mediana / máxima (ms) | Atualização mediana / máxima (ms) |
|---|---:|---:|
| Mac | 28,35 / 34,99 | 24,81 / 29,59 |
| iPhone | 13,18 / 60,63 | 10,43 / 22,05 |
| iPad | 13,77 / 106,31 | 11,41 / 20,98 |

**Evidência local.** O kit `Dinheiro-B12-f2724da.zip` reúne capturas sintéticas, amostras de tempo, resultados por destino e os roteiros temporários. Não contém extratos reais ou credenciais pessoais.

**Pendências de B12.** Homologação HTTPS com cookie Secure e conta descartável, autenticação do proprietário e Keychain em aparelho, matriz completa no Mac, acessibilidade, multitarefa do iPad e latência desde a entrada autenticada. Não liberar o piloto com estes resultados.

## B12 · Rodada 9 em 12/12/2026

### B05 · Conferência do valor por conta

Base `b9a758b`. Repeti o roteiro móvel da rodada 8 com texto ampliado (`UICTContentSizeCategoryAccessibilityM`). O fluxo até a expiração de B passou nos dois simuladores, mas a conferência das capturas revelou uma falha que a asserção do saldo consolidado não detectava. Após recuperar a PTAX, a lista manteve valores na moeda de origem apesar de mostrar o consolidado na moeda escolhida. Reproduzi também no Mac em NSHostingView.

A correção muda a identidade da pilha de contas na transição entre grupos por moeda e saldo consolidado. Assim as linhas anteriores não são reutilizadas no outro modo. O teste de regressão na cópia isolada passou a verificar o rótulo de acessibilidade completo de cada linha convertida, além do cartão e das capturas. Para repetir, começar em BRL com contas A de R$ 100 e B de US$ 20, sem PTAX, e atualizar para taxa 5.

| Ação | Resultado esperado e observado |
|---|---|
| Selecionar USD | Total US$ 40,00. A exibe US$ 20,00 com R$ 100,00 abaixo. |
| Voltar a BRL | Total R$ 200,00. B exibe R$ 100,00 com US$ 20,00 abaixo. |
| No Mac mudar a taxa de 5 para 4 em USD | Total US$ 45,00. A exibe US$ 25,00 e preserva R$ 100,00. |
| No Mac retirar a cotação | Voltam os dois grupos originais, sem consolidado. |

As duas primeiras verificações usaram XCUITest nos simuladores com texto ampliado e inspeção das capturas no Mac hospedado. No Mac a ordem foi BRL, USD, alteração e retirada da taxa. O teste móvel da correção terminou após conferir as linhas. A inspeção de texto ampliado cobre as telas capturadas, sem atestar VoiceOver ou todos os tamanhos de texto. B12 segue bloqueada pelos demais critérios da rodada 8.

## B12 · Rodada 8 em 12/12/2026

Base Apple `60ab4c5`. Xcode 27.2 (27B52), Mac M5 Max e mesmos simuladores da rodada 6. Os testes de interface e as medições usaram cópias descartáveis, identificadores locais de teste e dados sintéticos. Nenhuma requisição a produção.

### A09 · Saída na barra lateral

No iPad em largura regular, tocar em Sair no rodapé não devolveu o formulário nem gerou logout. Reproduzi no extrato após girar o dispositivo e também na tela inicial. Com o botão na barra superior da coluna lateral, um toque gerou POST de saída com resposta 200 e permitiu entrar como B. A alteração preserva o rodapé no Mac e o botão das abas no iPhone.

### Fluxo de consulta

Um XCUITest aprovado por simulador, `R8/testMatrix()`. No iPhone a execução inicial usou as abas da base. No iPad a execução final usou a correção A09. O servidor HTTP de teste em loopback não verifica credenciais. Os arquivos de teste não integram o alvo distribuído. Para repetir em uma cópia, criar alvo de UI com XCUIApplication em pt-BR e executar `xcodebuild -scheme Dinheiro -project Dinheiro.xcodeproj -destination "platform=iOS Simulator,id=$ID" -parallel-testing-enabled NO test` com o roteiro abaixo.

| Cenário | Evidência nos dois simuladores |
|---|---|
| Renovação | Resumo e fluxo retornaram 401, uma renovação respondeu 200 e ambas as leituras voltaram a responder 200. |
| Visão geral | A interface exibiu saldo 60 e a legenda do gráfico com receitas 100 e despesas 40. O app calcula o saldo pela diferença. A simulação não valida o cálculo no servidor. |
| Contas | Sem PTAX, saldos 100 BRL e 20 USD, aviso de separação e ausência de 120. Atualizar cotação trouxe taxa 5. A seleção BRL → USD → BRL exibiu 200 → 40 → 200. |
| Lançamentos | Transferência de 10 identificada. A segunda página retornou 503 e depois 200 pelo botão de repetição. Data 29/02/2024 em retrato e paisagem. Ao retornar a retrato, página 2. Anterior recuperou a linha original. O 503 não representa desconexão física. |
| Troca e expiração | Após sair de A e entrar em B, fluxo e contas vazios, sem os nomes de A na tela de contas. Atualização e renovação retornaram 401, com aviso de sessão expirada e formulário de entrada. |

### Medições locais do painel

Dez entradas e dez atualizações por destino, incluindo a primeira execução. Release com ENABLE_TESTABILITY=YES e marcadores temporários, antes do ajuste A09. Mesmo transporte em memória para os três destinos. Patrimônio 200 BRL, receita 100, despesa 40, um mês no gráfico e cotação 5. Teste hospedado com SessionStore, AppNavigation, CurrencyDisplay e FinanceViews. Cronômetro monotônico desde signIn ou a ação de atualização da barra até os dois eventos SwiftUI onAppear do patrimônio e do gráfico, verificados a cada 1 ms. No Mac a janela hospedada precisou de tamanho explícito de 900 × 680. O ensaio mede a apresentação lógica da tela e exclui digitação, trânsito de rede, servidor e confirmação do primeiro quadro na tela física.

| Destino | Entrada mediana / máxima (ms) | Atualização mediana / máxima (ms) |
|---|---:|---:|
| Mac | 88,9 / 148,0 | 35,2 / 40,3 |
| iPhone 18 Pro | 56,6 / 467,8 | 19,7 / 24,1 |
| iPad Pro 13″ M5 | 64,0 / 546,2 | 20,8 / 30,4 |

A primeira entrada teve o maior tempo em cada destino. Esses números não são diretamente comparáveis com a medição do Mac via TLS da rodada 5. Repetir com o servidor de homologação antes de estabelecer metas.

### Verificações integradas

Com a correção A09, o esquema Dinheiro compilou em Debug e Release nos três destinos. Em Debug, passaram 182 testes no Mac e 181 em cada simulador, nenhum ignorado. SwiftPM Release passou em 162. Para cada destino usar `xcodebuild -scheme Dinheiro -project apps/ios/Dinheiro.xcodeproj -configuration Debug -destination "$DESTINO" -parallel-testing-enabled NO test` e repetir com Release e build. Os resultados Release do Xcode registraram zero erros. O Mac ainda avisa sobre closures armazenadas em duas entradas de MacCommands.swift.

Na cópia isolada do backend, as migrações passaram em PostgreSQL 17 descartável, acessível exclusivamente por socket Unix. TypeScript sem diagnósticos e 55 testes em 14 arquivos aprovados com as três variáveis de integração da rodada 5 e `vitest run --no-file-parallelism`. O adaptador de teste limitou Supertest ao loopback. Na execução paralela, o teste de M1 observou duas transações da outra suíte quando esperava zero no banco inteiro. Não usar o mesmo banco para suítes paralelas que dependem de tabelas vazias.

B12 continua bloqueada. Ainda faltam servidor HTTPS de homologação, autenticação local pelo proprietário, VoiceOver falado, teclado completo e clique de recuperação do M1 no Mac, desconexão real nos simuladores e Split View no iPad.

## B12 · Rodada 7 em 12/12/2026

Base `69ba268`, Debug, Xcode 27.2 (27B52). Ensaio isolado de falha parcial da avaliação diária M1 com servidor HTTP sintético em loopback. O login simulado não verifica credenciais. As cópias de teste e o servidor ficaram fora do repositório.

| Destino | Evidência |
|---|---|
| iPhone 18 Pro e iPad Pro 13″ M5, simuladores iOS 27.2 da rodada 6 | Um XCUITest aprovado por destino em `R7/testM1()`. Entrada pelo formulário, abertura de Carteira, posição presente durante a falha, toque em Tentar novamente e conferência da posição, subtotal 120,00 e duas ausências. Sem o marcador da proposta nem o rótulo de total analisado. Posição e subtotal continuaram presentes em paisagem. O registro de atividades confirma a rotação para paisagem e o retorno a retrato. |
| Mac M5 Max | XCUITest não iniciou com a sessão do Mac bloqueada. No teste hospedado `Mac/testReview()`, a captura de PortfolioScreen em NSHostingView mostrou capital e posição de R$ 90,00 ao lado da falha. A segunda captura manteve ambos e mostrou subtotal de R$ 120,00, duas posições sem marcação válida e aviso de que o valor não é o total. Sem peso ou proposta. O teste usou uma cópia instrumentada de LoadStateView para invocar a ação do botão diretamente. Falta verificar o clique no aplicativo completo. |

Para repetir em cópia descartável, usar identificadores de teste e um alvo de UI nos simuladores. Executar `xcodebuild -project Dinheiro.xcodeproj -scheme Dinheiro -destination "platform=iOS Simulator,id=$ID" -parallel-testing-enabled NO test`. No Mac usar o alvo de testes hospedados com `-destination "platform=macOS,arch=arm64"`. Servir uma posição BRL de custo 90 em investments. Responder 503 somente na primeira chamada a advisor/daily-review. Na repetição devolver 200 com enabled verdadeiro, result.state complete e report.valuation incomplete em BRL com knownSubtotal 120 e missingCount 2. Incluir total, peso e proposta sentinelas na resposta parcial. Nas três execuções finais houve uma consulta de posições e duas de avaliação, sem novo login. O coletor de diagnóstico do iPad não encontrou simctl ao encerrar. O resultado xcresult registrou o teste aprovado.

B12 segue bloqueada. Faltam o ensaio interativo do M1 no Mac, HTTPS de homologação, autenticação do proprietário, VoiceOver falado, teclado completo e demais cenários e medições móveis. A rotação verificada cobre somente Carteira.

## B12 · Rodada 6 em 12/12/2026

Base `21d54e1` com a correção de seleção e recuperação. Xcode 27.2. A barra lateral usava um inicializador de List indisponível em iOS. A seleção opcional preserva a seção ativa ao receber valor vazio.

| Destino | Resultado do esquema Dinheiro |
|---|---|
| Mac M5 Max arm64 | Debug e Release compilados, 118 testes Debug aprovados |
| iPad Pro 13″ M5 simulado, iOS 27.2, AE140916-6553-44B4-B883-0FD61D93E1A3 | Debug compilado, 117 testes aprovados |
| iPhone 18 Pro simulado, iOS 27.2, F53B77A4-BED0-4DC2-88F5-07093A43B93B | Debug compilado, 117 testes aprovados |

Nenhum teste ignorado. O teste NSHostingView é exclusivo do Mac. Para reproduzir nos simuladores, usar `xcodebuild -project apps/ios/Dinheiro.xcodeproj -scheme Dinheiro -configuration Debug -destination "platform=iOS Simulator,id=$ID" -parallel-testing-enabled NO build test`.

Na interface Debug do Mac com identificador de teste, API local HTTP em loopback e dados sintéticos, entrei por Tab e Return e naveguei com ⌘1–4. ⌘R em Contas repetiu a consulta. Em Lançamentos, ⌘→ abriu a página 2 e ⌘R preservou 29/02/2024. Parei o servidor e atualizei. A página 2 mostrou falha e o botão de recuperação identificado no painel de acessibilidade. Reiniciei a API e acionei o botão. A mesma página exibiu o lançamento de 29/02 sem novo login. ⌘← retornou à página 1.

Após sair, outra conta mostrou patrimônio zero e estados vazios em Contas, Lançamentos e Carteira. Invalidei a sessão sintética no servidor. Duas consultas 401 dispararam uma renovação 401 e o formulário voltou com aviso de sessão expirada. Os testes adicionais cobrem falha temporária na leitura, na renovação e expiração definitiva. O ajuste de seleção da barra lateral veio após o ensaio visual e passou pelos testes dos três destinos.

Permanecem pendentes servidor de homologação com HTTPS confiável, autenticação do proprietário, VoiceOver falado, fluxo completo sem mouse, falha exclusiva de M1 na interface e matriz visual e medições móveis. Ensaios de componentes posteriores podem avançar isoladamente. A aprovação de B12 continua bloqueada.

## B12 · Rodada 5 em 12/12/2026

Base `c4c1b01` com as correções desta rodada. Mac M5 Max arm64, macOS 27.2.1, Xcode 27.2. Esta seção atualiza as pendências dos ensaios anteriores. B12 permanece bloqueada para homologação.

### Sessão HTTPS local

API Express isolada em loopback, banco PostgreSQL 17 descartável e dados sintéticos. O processo local usou a configuração de cookie de produção. Um cliente Swift de ensaio usou o transporte injetável de API, validou identidade, porta e cadeia com uma CA temporária exclusiva da sessão e recusou redirecionamentos. A confiança do sistema e o app distribuível permaneceram intactos. Login, renovação imediata, leitura de contas e saída retornaram 200. Login e renovação enviaram cookie Secure e HttpOnly. Após os ensaios, 43 de 43 registros de renovação da cópia de teste estavam revogados.

- A06 · Antes da correção, renovar no mesmo segundo do login retornou 409 por colisão. O token de renovação agora inclui um identificador aleatório. Na disputa pelo mesmo cookie, apenas uma renovação vence e a outra recebe 401.
- A06 · A saída com o cookie anterior deixava o sucessor ativo. Agora saída e rotação usam transações serializadas por usuário e a saída revoga a cadeia de renovação da sessão, preservando outro dispositivo. O teste cobre registros novos e legados. O prazo de validade dos tokens de acesso já emitidos permanece o mesmo.
- Implantação futura exige aplicar também `20261212010000_refresh_session` e gerar o cliente Prisma antes de subir a API. Em banco vazio, todas as migrações passaram. TypeScript sem erros e 55 testes da API aprovados. Para reproduzir, seguir o comando da rodada de moedas abaixo e acrescentar `DINHEIRO_AUTH_DISPOSABLE_DB=true`.

### Tempos do painel

Dez sessões consecutivas no mesmo processo Swift otimizado, em janela de 1100 × 760, com a mesma conta sintética. Cópia temporária instrumentada com SessionStore, AppNavigation, CurrencyDisplay, FinanceViews e OverviewScreen. A medição de entrada começa na chamada a signIn. A atualização incrementa a mesma revisão usada pelo botão. Ambas terminam quando o cartão de patrimônio tem valor e o gráfico de seis meses aparece no SwiftUI. Relógio monotônico e verificação a cada 2 ms. URLCache desativado, 20 respostas 200 para o resumo, 20 para o fluxo e dez para a PTAX, sujeita ao cache do servidor. A medição exclui abertura do processo, digitação e latência física da tela. O ensaio usa instrumentação temporária fora do repositório.

| Operação | Mediana | Pior caso | Amostras em ms |
|---|---:|---:|---|
| Entrada | 234,6 ms | 393,2 ms | 393,2 · 238,1 · 238,6 · 232,4 · 236,0 · 234,5 · 232,3 · 234,6 · 234,3 · 233,9 |
| Atualização | 34,2 ms | 46,3 ms | 46,3 · 35,2 · 34,1 · 33,6 · 34,4 · 34,7 · 35,6 · 33,4 · 30,6 · 33,0 |

### Interface e limites

Debug e Release compilados. Xcode Debug aprovou 115 testes sem falhas ou omissões. O teste com NSHostingView confirma aumento da altura do cartão em largura de 215 pontos nos níveis de acessibilidade 1 e 5. SwiftPM aprovou 110 testes por configuração no núcleo sem mudanças. Contas recebeu ⌘R e a ausência de PTAX agora informa a limitação dos totais convertidos. O anúncio de acessibilidade omite saldos.

Ainda faltam o servidor de homologação com TLS confiável pelo app original, autenticação do proprietário no Mac, leitura real com VoiceOver, teclado completo incluindo o novo atalho, recuperação de falha na interface e destinos móveis. As medições locais não definem uma meta de produção.

## Atualização de 12/12 — moeda de exibição e M1

A partir de `c7ec8ec`, foram resolvidas localmente as limitações anteriores de moeda do painel e do gráfico para registros com origem conhecida. O [contrato atualizado](contrato.md) descreve os requisitos de implantação e os limites da conversão.

- Na API local e com dados sintéticos, usei a PTAX de venda de 11/12/2026 recebida do BCB, 5,7407 reais por dólar. R$ 100 e US$ 20 resultaram em R$ 214,81 ou US$ 37,42 em Visão geral e Contas. O saldo mensal passou de R$ 117,41 a US$ 20,45. O gráfico acompanhou a seleção.
- Em Lançamentos, uma receita de US$ 10 apareceu como R$ 57,41, com o valor original preservado. A página 2 permaneceu selecionada ao trocar de moeda, com a data 29/02/2024 intacta. A preferência USD persistiu ao sair e entrar.
- Na carteira, o custo de R$ 120 e US$ 20 apareceu como R$ 234,81 ou US$ 40,90. Com M1 ativo e uma avaliação sintética processada pelo backend, o subtotal de R$ 120 foi convertido para US$ 20,90 e permaneceu parcial, com duas posições sem marcação. O relatório registrou `usedModel=false`.
- Após o ensaio de interface, o cliente deixou de decodificar o agregado legado da carteira e a API passou a impedir alteração de moeda de contas com histórico. A regressão desses dois casos foi verificada por testes automatizados.
- Xcode 27.2 em My Mac arm64, Debug e Release compilados, 114 testes em Debug. SwiftPM passou em 110 testes por configuração. PostgreSQL 17 descartável com todas as migrações, TypeScript sem erros e 53 testes da API aprovados. Para reproduzir estes últimos, usar banco vazio e exclusivo, com as duas variáveis de teste `DINHEIRO_M1_DISPOSABLE_DB=true` e `DINHEIRO_FX_DISPOSABLE_DB=true`, e rodar `vitest run --no-file-parallelism`.
- Permanecem pendentes homologação HTTPS com cookie Secure, biometria, VoiceOver, medições e destinos móveis. A produção permanece inalterada.

## Validação pelo Xcode no Mac

Em 12/12/2026, no commit `858d465204859724e1354e6309fe10a90baab9e7`, o Xcode 27.2 (27B52) com SDK macOS 27.2 reconheceu o esquema Dinheiro e os alvos Dinheiro e DinheiroTests. No destino My Mac arm64, os builds Debug e Release passaram. O relatório xcresult do teste em Debug confirmou **99 aprovados, zero falhas e zero ignorados**. Separadamente, os 95 testes do núcleo passaram em Debug e Release pelo SwiftPM sem configurar o plugin manualmente.

O botão Run do Xcode abriu o app Debug na tela de entrada. Nenhuma credencial foi inserida. A extração de metadados de App Intents foi ignorada por falta de dependência do framework. O console registrou falha de conexão com `com.apple.linkd.autoShortcut` (4097). Isso não impediu a abertura nem os testes. Integrações com Atalhos não foram validadas.

Para reproduzir na raiz, usar em DESTINO o ID arm64 de My Mac listado por showdestinations.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
p=apps/ios/Dinheiro.xcodeproj
xcodebuild -project "$p" -scheme Dinheiro -showdestinations
out=$(mktemp -d)
xcodebuild -project "$p" -scheme Dinheiro -destination "platform=macOS,arch=arm64,id=${DESTINO:?}" -derivedDataPath "$out/Derived" -configuration Debug -resultBundlePath "$out/Debug.xcresult" build test
xcrun xcresulttool get test-results summary --path "$out/Debug.xcresult"
xcodebuild -project "$p" -scheme Dinheiro -destination "platform=macOS,arch=arm64,id=$DESTINO" -derivedDataPath "$out/Derived" -configuration Release build
```

## Navegação autenticada no Mac com a API local

Em 12/12/2026, a partir de `519a1b9`, o app Debug rodou pelo Xcode contra uma cópia de `apps/api` com os middlewares, controladores e rotas do repositório. A inicialização temporária restringiu o servidor ao loopback, omitiu os agendadores e usou PostgreSQL 17 isolado por socket privado. Foram criados dois usuários sintéticos, sem dados pessoais ou acesso a produção. M1 ficou desativado. Nenhum endereço ou segredo de teste foi incluído no app.

- A primeira sessão abriu Visão geral. Contas mostrou R$ 100 e US$ 20 separados. Lançamentos percorreu as páginas 1 → 2 → 1 de 52 registros e mostrou 29/02/2024 na segunda página. Carteira preservou a posição de custo 120 ao atualizar.
- O bloqueio retirou os dados da janela. Após sair pela tela bloqueada e entrar com o segundo usuário, só apareceu a conta de R$ 40. Extrato e carteira estavam vazios. Sair pela barra lateral devolveu o formulário limpo.
- Com o ícone azul-violeta integrado, a repetição usou um token de acesso de 12 segundos e os atalhos ⌘1 a ⌘4. Contas e lançamentos retornaram 401 em paralelo. Houve um único POST de renovação com resposta 200, seguido das duas consultas com 200. As seis rotas de leitura tiveram respostas 200. O logout retornou 200 e os quatro registros de renovação dos ensaios estavam revogados no PostgreSQL.
- Os builds macOS Debug e Release incluíram AppIcon.icns e Assets.car. O Xcode confirmou 99 testes aprovados em Debug. O ícone também apareceu no cabeçalho de entrada.

**Limites.** O servidor não identifica a moeda dos agregados e do custo de aquisição. A tela ocultou totais e gráfico e identificou o custo sem moeda. A rodada local usou HTTP em Debug. Permanecem pendentes HTTPS com cookie Secure, biometria, M1 ativo, acessibilidade completa, medições e os destinos móveis.

## Histórico da primeira validação com Command Line Tools

- macOS 27.2.1 arm64, Apple Swift 6.4.2, modo Swift 6, SDK macOS 26.5 das Command Line Tools, mínimo provisório macOS 14. O SDK padrão 27.2 não carregou SwiftUIMacros nesta instalação.
- Compilação direta dos 28 fontes do app em Debug e Release. O pacote local em `apps/ios/.build/macOS/Dinheiro.app` abriu no login e o executável confere com o binário otimizado. Sem distribuição.
- A02 — plutil e xmllint passaram. Os dois alvos do esquema correspondem aos grupos do projeto, com dez fontes em Tests e um em AppleTests. A checagem estática não comprova build pelo Xcode.
- A06/A07/B11 — 95 testes do núcleo passaram em cada configuração. Os quatro testes de AppleTests passaram em ambas em pacote temporário com Core, Security, SessionStore e FinanceRepository. Houve também verificação de tipos dos testes contra o módulo do app. Naquele ensaio ainda faltava a execução hospedada no Xcode, confirmada depois no Mac.
- Integration.swift, Server.swift e Acceptance.swift usaram transporte em memória. As saídas foram gravadas em sim.log, server.log e acceptance.log. teclado.txt transcreve a árvore de acessibilidade observada manualmente.
- Um ensaio adicional em Debug (Loop.swift, loop.py e loop.log) executou URLSession em HTTP exclusivamente em 127.0.0.1 com porta temporária. Duas contas sintéticas consecutivas fizeram duas consultas concorrentes cada. O servidor verificou uma renovação por sessão, rotação do cookie HttpOnly restrito ao caminho de autenticação, envio no logout e ausência de cookie no próximo login. O servidor foi encerrado. Não houve validação de TLS, cookie Secure ou backend real. Evidências locais descartáveis em `apps/ios/.build/macOS/evidencias/` incluem logs, cenários Swift e imagens sintéticas dos componentes. Os registros por cartão estão em `../fila.json`.

## Matriz do PRD no Mac

| Cartões | Verificação local | Pendência |
|---|---|---|
| A06, A07, A11, B11 | APITests cobre renovação concorrente única e expiração. Integration.swift cobriu troca de conta e bloqueio. SessionSecurityTests confirmou descarte após sair ou bloquear. O Sol reproduziu a falha de B11 e verificou a correção após a troca. | Validar cookie HttpOnly rotativo, logout e autenticação do dispositivo em homologação. Sessão efêmera exige novo login ao reiniciar. |
| B04–B05 | Acceptance.swift confirmou saldos separados de BRL 100 e USD 20. A prévia também cobriu valor negativo e nome longo. | Conferir sessão autenticada na interface. |
| B01–B03, B06–B07 | Acceptance.swift recebeu receita 100, despesa 40, saldo 60 e transferência 10 entre moedas distintas, sem atribuir moeda à transferência. Prévia do gráfico com barras separadas. | Os agregados da API não confirmam moeda. O app oculta valores sem comprovação. Falta validar o gráfico e o saldo reais com moeda comprovada. |
| A04, B06–B07 | Acceptance.swift verificou páginas 1 → 2 → 1, IDs estáveis e 29/02/2024. CivilDateTests cobre a data civil. | Repetir no fluxo visual completo. |
| B08–B10 | ReviewTests e prévia de M1 parcial com subtotal 120 e duas ausências, sem pesos ou proposta. | Validar dados de homologação. |
| A08, B11 | Erros e respostas vazias nos testes de núcleo e prévias. Server.swift simulou falhas de contas, gráfico e M1 sem perder extrato, painel e posições. | Repetir recuperação após perda real de conexão, vazio e expiração na interface. |
| A09–A11, B12 | Na janela Release, Tab avançou do endereço ao e-mail e à senha protegida. Entrar ficou desabilitado com os campos vazios. | Testar fluxo completo com teclado, texto ampliado e VoiceOver. O protótipo mantém tema escuro. |

## Reprodução da primeira validação com Command Line Tools

```sh
sdk=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
plugin=/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
for config in debug release; do
  swift test --package-path apps/ios --disable-xctest -Xswiftc -plugin-path -Xswiftc "$plugin" -c "$config" || exit 1
done
out=$(mktemp -d)
swiftc -sdk "$sdk" -swift-version 6 -target arm64-apple-macosx14.0 -parse-as-library -D DEBUG -module-name Dinheiro $(find apps/ios/Dinheiro -name '*.swift') -o "$out/Dinheiro-debug"
swiftc -sdk "$sdk" -swift-version 6 -target arm64-apple-macosx14.0 -parse-as-library -O -module-name Dinheiro $(find apps/ios/Dinheiro -name '*.swift') -o "$out/Dinheiro-release"
xcodebuild -version
xcodebuild -list -project apps/ios/Dinheiro.xcodeproj
xcodebuild -project apps/ios/Dinheiro.xcodeproj -scheme Dinheiro -showdestinations
```

O teste padrão precisou do caminho explícito do plugin Testing. Os comandos xcodebuild exigem Xcode completo. Na primeira validação, o diretório ativo era `/Library/Developer/CommandLineTools`. Sem destinos listados, não houve build nem test do esquema no Mac, iPhone ou iPad. Os simuladores móveis ficam fora do recorte atual.

Para concluir B12, executar build e test em iPhone e iPad pelos IDs reais conforme SUPERVISOR.md, repetir a matriz nos três destinos com conta descartável e medir dez entradas e atualizações por destino, com mediana e pior caso. Essas medições ainda não foram feitas. Manter C–G pendentes até decisão explícita.
