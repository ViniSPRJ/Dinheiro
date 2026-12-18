# D08 · Importação segura no Mac e no iPad

**Escopo de teste.** Use dados fictícios nas prévias e nos ensaios autenticados. V2-02e permite enviar linhas de tabelas ao servidor. Em V2-02i e V2-02j, o PDF, as linhas e as decisões ficam no Mac. Dados reais permanecem sujeitos ao [PRD](../PRD.md) e ao [contrato de escrita](escrita.md).

## Capacidades verificadas no código

| Entrada | Implementação encontrada | Efeito |
|---|---|---|
| Foto ou PDF de recibo na web | [Formulário](../../../apps/web/src/components/features/TransactionModal.tsx), linhas 180–208 e 242–254. O seletor aceita `image/*` e `application/pdf`. | Selecionar envia o arquivo para extração. Valor, data e estabelecimento podem preencher campos. Salvar é uma ação separada. |
| Recibo na API | [Rotas](../../../apps/api/src/routes/transaction.routes.ts), linhas 7–17, e [controlador](../../../apps/api/src/controllers/transaction.controller.ts), linhas 508–538. `POST /api/transactions/extract-receipt` autenticado, um campo multipart `file` em memória, até 10 MiB. | A extração não cria transação. A API pode responder HTTP 200 com `available: false`. Manter entrada manual disponível. |
| Linhas normalizadas na API | [Controlador](../../../apps/api/src/controllers/bankImport.controller.ts) autenticado. | Prévia, confirmação e recibo V2-02e. |
| Arquivos no Mac | [Leitor isolado](../../../apps/ios/Dinheiro/Views/LocalStatement.swift) para CSV, OFX XML, XLSX, PDF, PNG e JPEG. | Prévia local sintética V2-02b. |

O [cliente de OCR](../../../apps/api/src/services/receiptService.ts) encaminha identificador do usuário, arquivo e nome ao serviço configurado. O [serviço](../../../apps/ml-service/app/main.py) tenta sugerir categoria e devolve também texto bruto. O [parser](../../../apps/ml-service/app/services/receipt_parser.py) rasteriza o PDF, lê imagens com Pillow e executa Tesseract em português. Procura estabelecimento, data e um total sem divergências entre as linhas reconhecidas. Um extrato de várias linhas ou um PDF com vários recibos exige outro fluxo. O parser da base convertia `12.34` em `1234`. A correção aceita casas decimais com ponto ou vírgula e recusa `1.234` isolado por ambiguidade. Com marcadores USD, US$ ou dólar avulso, inclusive em recibos mistos, a extração deixa o valor em branco enquanto o contrato não transportar a moeda. A correção também trata espaços de agrupamento e rejeita grupos malformados. Os [testes existentes](../../../apps/ml-service/app/services/test_receipt_parser.py) partem de texto, sem comprovar OCR de arquivos reais.

## Verificação local do leitor de recibos em 12/12/2026

Em `60ab4c5`, o leitor sugeria 100 para subtotal 100, desconto 15 e total 85. A busca encontrava TOTAL dentro de SUBTOTAL e escolhia o maior número. A correção considera linhas inteiras iniciadas por TOTAL, VALOR TOTAL ou VALOR. Se os candidatos reconhecidos divergirem ou um deles for inválido, deixa o valor em branco. O ano da data precisa ter dois ou quatro algarismos. Reproduzir os casos de texto com `cd apps/ml-service && PYTHONPATH=. python3 -B app/services/test_receipt_parser.py`.

Ensaio isolado com Python 3.11, Tesseract 5.5.5 em português, Poppler 26.12.0 e as versões de Pillow, pytesseract e pdf2image do serviço. Renderizei quatro recibos sintéticos em Arial 64 sobre fundo branco de 1250 × 640 pixels, cada um em PNG, JPEG e PDF de uma página a 200 dpi. Passei os bytes locais por `extract_text` e `parse_receipt_fields`, sem upload.

| Caso | Resultado nos três formatos |
|---|---|
| Total R$ 35,50 | 35,50, data e estabelecimento corretos |
| Total USD 35,50 | Valor em branco, data e estabelecimento corretos |
| Subtotal 100, desconto 15 e total 85 | 85 |
| Totais 90 e 20 | Valor em branco |

Em JPEG e PDF dos dois primeiros casos, o OCR leu 25,90 onde o item dizia 25,50. O total impresso permaneceu legível. Os 12 resultados de valor esperados não garantem a fidelidade do texto bruto. A conferência visual continua necessária. O ensaio não cobre API multipart, categorização, fotos reais, extratos nem seleção de arquivos no cliente Apple.

## V2-02a · Prévia CSV no Mac

Em **Lançamentos → Importação**, o [editor](../../../apps/ios/Dinheiro/Views/StatementCSVPreview.swift) abre o exemplo abaixo em memória. Usar apenas dados fictícios. O [leitor](../../../apps/ios/Dinheiro/Core/StatementCSV.swift) aceita o cabeçalho e o formato do exemplo, sem aspas ou campos multilinha. Limites da demonstração de texto em UTF-8 são 256 KiB, 1.000 registros e 2.048 bytes por linha. A prévia não acessa o histórico do usuário, não envia dados e não grava lançamentos.

1. Conferir os resultados do exemplo. Ativar a comparação com o reembolso fictício anterior. As duas ocorrências de a1 devem aparecer como repetidas. Resta apenas o débito de US$ 12,50 no total aceito.
2. Corrigir a data para 2026-02-28 e clicar em **Rever**. Conferir também o débito de R$ 5,00. Usar **Restaurar exemplo** para desfazer as alterações.
3. Fechar e reabrir a prévia. O exemplo inicial deve voltar sem a comparação. Os [testes do leitor](../../../apps/ios/Tests/StatementCSVTests.swift) cobrem a distinção entre repetição comprovada e coincidência sem identificador. O aceite interativo com sessão autenticada permanece pendente.

## V2-02b · Abrir arquivo no Mac

Em **Explorar sem conta → Importação** ou **Lançamentos → Importação**, escolher **Abrir arquivo**. Trabalhar apenas com exemplos fictícios. A prévia lê um arquivo regular de cada vez e não usa rede, IA generativa ou gravação de lançamentos. Fechar descarta o conteúdo. O leitor recebe um descritor aberto, executa em processo separado e tem prazo de 45 segundos após iniciar. A conta anterior fictícia para comparação fica restrita ao exemplo embutido.

| Perfil aceito | Conferência |
|---|---|
| CSV UTF-8 | Esquema da seção anterior ou mapeamento V2-02d. Editar e rever os totais por moeda. |
| OFX XML restrito | Um extrato de conta A/BRL ou C/USD. Somente CREDIT e DEBIT com sinal compatível, DTPOSTED de oito dígitos, TRNAMT com dois decimais, FITID e NAME. [Exemplo](../../../apps/ios/AppleTests/StatementOFXTests.swift). Sem SGML. |
| XLSX | Uma única aba visível com 3 a 12 colunas contíguas desde A e datas textuais. Células de texto simples ou quantia numérica. Arquivo até 5 MiB, até 40 entradas ZIP e 4 MiB expandidos. Recusar fórmulas de célula, macros, referências externas, abas ou linhas ocultas e formatos fora deste perfil. |
| PDF | De 1 a 12 páginas sem criptografia, até 5 MiB. A partir de V2-02c, a ausência de texto selecionável aciona OCR local. |
| PNG e JPEG | Uma imagem, até 5 MiB e 20 milhões de pixels. OCR local com Vision. |

CSV e OFX têm teto de 256 KiB. Tabelas convergem para a validação CSV e exibem linhas convertidas, até mil registros. PDF e imagem mostram até 50 mil caracteres para conferência manual. V2-02g permite conferir o layout Santander textual. A prévia não cria lançamentos. Ensaios em disco com seis arquivos sintéticos confirmaram a leitura, inclusive XLSX compactado e o valor 35,50 no PDF e nas duas imagens. Os testes de cancelamento incluem um leitor que ignora o encerramento normal.

## V2-02g · Extrato PDF multipágina no Mac

Em **Explorar sem conta → Importação → Abrir arquivo**, escolha um PDF de teste sem senha. Em arquivos com várias páginas, use **Anterior** e **Próxima**. A imagem, o texto e os lançamentos acompanham a página selecionada. Em página única, selecione **Extrato**. O fluxo de recibos permanece restrito a uma página. Fechar ou restaurar o exemplo descarta a prévia.

- **Leitura local.** O processo isolado aceita até 5 MiB e de 1 a 12 páginas. O conjunto tem limites de 45 segundos, 50 mil caracteres, 200 mil bytes de texto UTF-8 e 24 MiB de miniaturas PNG. Uma falha de leitura interrompe o arquivo inteiro. Páginas sem camada textual passam pelo Vision local. A presença de OCR em qualquer página desativa os totais automáticos.
- **Layout reconhecido.** O [leitor Santander](../../../apps/ios/Dinheiro/Core/SantanderStatement.swift) aceita extrato de conta em BRL com período, resumo de saldos e fluxos, tabela Data/Descrição/Valor/Saldo e rodapé numerado em cada página. Mantém a ordem impressa, da data mais recente à mais antiga. Reúne descrições quebradas na mesma página. Uma linha interrompida entre páginas exige revisão manual.
- **Conferência.** A partir do saldo final, desfaz cada movimento com sinal e confere o saldo indicado em cada linha, inclusive nas trocas de página. Exige datas civis no período, sequência de páginas completa, soma de entradas e saídas separadamente e saldo inicial exato. Em caso de divergência ou formato desconhecido, preserva imagem e texto para revisão sem publicar totais calculados.
- **Limite de uso.** O leitor não comprova origem bancária nem identifica o titular. Nenhum identificador de transação é inventado. Essa prévia não envia o PDF ou as linhas para o servidor, não executa IA generativa e não grava lançamentos. A conferência com o histórico e o recibo de lote de V2-02e continuam separados.
- **Regressão.** [Testes do núcleo](../../../apps/ios/Tests/SantanderStatementTests.swift) usam três páginas fictícias, inclusive movimentos no mesmo dia e resumos com erros compensados. [Testes do Mac](../../../apps/ios/AppleTests/MultipageTests.swift) geram PDFs em memória e verificam a leitura pelo subprocesso, ordem, miniaturas, limites de páginas, recusa de arquivo corrompido e suspensão de totais em documento misto. Não versionar extratos pessoais.

Em 16/12/2026, com Xcode 27.3, a cópia de teste do Mac abriu um PDF textual fictício de três páginas pelo leitor do app. Dois cliques em Próxima alternaram a imagem e os grupos de 13, 16 e 8 linhas, preservando o resumo. A abertura foi iniciada pelo teste, sem automatizar o seletor de arquivos. O teste de integração independente gera duas páginas em memória e valida a resposta do subprocesso.


## V2-02h · Revisão local do extrato Santander

1. Abra um PDF textual reconhecido, escolha **Revisar** e compare a linha com o original. Edite a data civil no período, respeitando as linhas vizinhas, e a descrição em uma linha de até 200 caracteres. Um erro preserva a prévia anterior. Cancelar descarta a edição em curso.
2. Aplique a mudança e troque de página. A [revisão](../../../apps/ios/Dinheiro/Core/SantanderReview.swift) mantém a página, o valor assinado e o saldo originais. A contagem de coincidências inclui todas as linhas com a mesma data e valor assinado, mesmo em páginas diferentes. Revise cada uma. Nenhuma é excluída.
3. Restaure a linha se a ordem permitir ou desfaça todas as edições. Fechar a prévia ou abrir outro documento descarta a revisão. O índice da linha só vale nesta prévia. A comparação com o histórico de teste é uma etapa separada (V2-02i).

[Testes sintéticos](../../../apps/ios/Tests/SantanderReviewTests.swift) cobrem edições inválidas, mudança de coincidências, preservação dos saldos e restauração.

## V2-02i · Conciliação do PDF com histórico de teste

**Implementado somente para teste.** Use uma base isolada e um extrato Santander textual fictício em BRL. O Mac consulta apenas `GET /api/analytics/pdf-test-history`. A [rota](../../../apps/api/src/routes/analytics.routes.ts) exige `NODE_ENV=test`, sessão autenticada, titular indicado em `DINHEIRO_PDF_TEST_USER_ID` e e-mail terminado em `@example.invalid`. A autorização para recibos é independente. Em caso de recusa ou erro, o Mac interrompe a conferência sem recorrer a outra rota ou ao histórico pessoal.

1. Revise a data e a descrição de uma linha em V2-02h. Consulte o histórico de teste e escolha explicitamente uma conta corrente (`CHECKING`) em BRL. Confirme que a conta corresponde à origem do extrato. O app não comprova a titularidade do PDF.
2. Ao comparar, o [painel](../../../apps/ios/Dinheiro/Views/PDFReconciliationPanel.swift) consulta novamente o histórico. A [validação](../../../apps/ios/Dinheiro/Core/PDFReconciliation.swift) exige um hash de versão com 64 caracteres hexadecimais minúsculos e uma data civil válida em `asOf` (`AAAA-MM-DD`). Mudança de versão, data de referência ou conta, perda de cobertura e resposta inválida impedem a comparação. Trocar de conta exige nova confirmação de origem.
3. Confira cada linha pela data civil e pelo valor decimal exato com sinal na conta escolhida. Nas transferências, compare o débito integral na origem e o crédito líquido de juros no destino.

**Mac com transporte simulado.** Uma cópia instrumentada do app abriu automaticamente um PDF fictício de 37 linhas, com o painel de conciliação intacto. A automação acionou o menu nativo do seletor de conta por código e usou cliques via AppKit. O transporte autenticado simulado em memória recebeu duas requisições GET. O arquivo, o texto e as linhas ficaram no Mac.

| Situação no histórico consultado | Resultado | Linhas |
|---|---|---:|
| Um movimento exclusivo para a linha e descrição coincidente | Candidato único | 1 |
| Um movimento exclusivo para a linha e descrição divergente | Descrição diferente | 1 |
| Vários movimentos possíveis ou mais de uma linha disputando o mesmo movimento | Ambígua | 1 |
| Nenhum movimento com a mesma data e valor assinado na conta escolhida | Sem correspondência no histórico consultado | 34 |

Em cenários separados, a mudança de versão bloqueou o resultado e a reabertura após cancelamento não exibiu dados residuais. Dois PDFs fictícios espelhados permitiram conferir a transferência nos dois sentidos.

**Mac com HTTP real em loopback.** A cópia Debug instrumentada acessou um servidor Express temporário com as rotas compiladas de autenticação e de análise (`analytics`) e PostgreSQL descartável com as migrações aplicadas. O login, as duas consultas `GET /api/analytics/pdf-test-history` e o logout retornaram HTTP 200. A automação selecionou a conta pelo menu nativo e confirmou a origem. Com a base sintética mínima, a interface mostrou 1 candidato único e 36 linhas sem correspondência. Ao expandir o candidato, foi possível conferir o débito de R$ 47,64. Os serviços temporários foram encerrados após o ensaio.

**Verificações da rodada.** Passaram 531 testes no SwiftPM, 600 no Xcode para Mac e 163 na API. A compilação Release foi concluída sem assinatura. A [integração da API](../../../apps/api/src/__tests__/wealthLedger.integration.test.ts) usou PostgreSQL descartável com as migrações aplicadas e verificou o isolamento da rota e a preservação das contas e transações.

**Limites e pendências.** As indicações não comprovam duplicidade nem ausência definitiva. A prévia mantém todas as linhas, sem inventar identificadores de transação ou persistir resultados. Faltam a homologação por HTTPS, o login manual e a seleção manual do arquivo e da conta. Contas de uso pessoal estão fora do escopo. A confirmação consentida de lote e a reversão auditável são especificadas em V2-02k; homologação e expansão além do perfil de teste permanecem pendentes.

## V2-02j · Decisões manuais do PDF

**Roteiro de aceite verificado no Mac com dados sintéticos para PR #29 (`6dabac7`).** Use a comparação de V2-02i com dados sintéticos. Prepare uma linha com seis candidatos e duas linhas em páginas diferentes do PDF que disputem o mesmo lançamento. Confira as [regras de decisão](../../../apps/ios/Dinheiro/Core/PDFDecisions.swift), os [casos de teste](../../../apps/ios/Tests/PDFDecisionsTests.swift) e o [painel no Mac](../../../apps/ios/Dinheiro/Views/PDFReconciliationPanel.swift).

1. Ao abrir o resultado, confira que todas as linhas estão pendentes, inclusive a que tem candidato único e descrição idêntica. A soma de pendentes, vinculadas e sem vínculo deve permanecer igual ao total de linhas após cada ação.
2. Escolha um dos candidatos de uma linha ambígua. Em outra linha, selecione o candidato com descrição diferente. Verifique se cada linha mostra a escolha feita.
3. Até cinco candidatos por linha, confira que todos aparecem sem paginação. Na linha com seis, confira **Candidatos 1 a 5 de 6**. Clique em **Próximos**, escolha o sexto candidato e volte com **Anteriores**. A linha deve continuar **vinculada ao candidato 6 de 6**, sem alteração nas contagens ao voltar.
4. Vincule o lançamento disputado à primeira linha e tente escolhê-lo na segunda. A primeira deve manter o vínculo e a segunda deve continuar pendente. Desfaça apenas a primeira decisão e confira que a segunda linha pode usar o lançamento liberado. As demais escolhas devem permanecer intactas.
5. Marque uma linha com candidatos e outra sem candidatos como **sem vínculo**. Ambas devem sair das pendências. Essa escolha não confirma que a transação seja nova nem autoriza sua inclusão.
6. Desfaça todas as decisões. Confira que todas as linhas voltam a ficar pendentes e os candidatos ficam disponíveis novamente.
7. Role a lista até o fim e confira que **Fechar** permanece fixo no rodapé. Faça novas escolhas antes de cada cenário de descarte. Repita a comparação, troque de conta, use **Fechar** e reabra o painel ou feche e reabra a prévia. Nenhuma escolha anterior deve reaparecer no próximo resultado.

As decisões valem apenas na memória da comparação atual. Confira que decidir e desfazer não enviam dados ao servidor nem alteram o histórico. Mesmo com zero pendências, não há persistência de vínculos, criação de lançamentos ou confirmação de lote.

**Verificações de V2-02j.** Passaram 540 testes no SwiftPM e 609 no Xcode para Mac. A compilação Release foi concluída sem assinatura. No Mac com dados sintéticos, foi verificada a seleção **6 de 6**, a ação de desfazer e o bloqueio de reutilização do mesmo lançamento por outra linha. Esse resultado é do aceite de PR #29 (`6dabac7`); não é homologação HTTPS nem evidência de uso de dados reais.

## V2-02l · Importação integral de PDF no Mac

**V2-02k foi integrado pelo PR #30 (`7e93583`). O PR #31 (`a8f6205`) integrou V2-02l à `main`.** O modo integral é separado do modo parcial de V2-02k: toda linha do PDF deve estar manualmente vinculada (`.linked`) a candidato ainda válido e exclusivo ou declarada nova no manifesto e em `.noMatch`. A declaração explícita também classifica como nova uma linha que estivesse pendente ou `.distinct`. Recomparar os vínculos contra a revisão atual. O construtor cria uma cópia de `PDFDecisions`, marca as linhas do manifesto como `.distinct` nessa cópia e usa `PDFImport.make(review:decisions:ledger:accountID:sourceIDs:)` para as validações e a ordem já definidas em V2-02k. As decisões da tela não são mutadas.

O contrato do núcleo é `PDFCompleteImport.make(review: SantanderReview, decisions: PDFDecisions, ledger: WealthLedger, accountID: String, manifest: String) throws -> BankImportDraft`. O manifesto aceita até 32768 bytes, sem cabeçalho, uma linha por lançamento novo, separadores `;`, terminações LF ou CRLF e quebra final opcional. Cada linha contém índice 1-based, data ISO, valor assinado canônico e ID estável fornecido. Exemplo fictício: `2;2026-12-10;-47.64;ORIGEM-7WX` representa débito de R$ 47,64 na segunda linha da revisão; o ID é independente do índice. O índice, a data e o valor precisam coincidir exatamente com os dados da revisão; IDs não são gerados. Rejeitar espaços, zeros à esquerda, sinal `+`, valores ou datas ambíguos, omissão ou sobra de linhas, repetição de índice, linha vinculada presente no manifesto, duplicidade interna entre novas, conta inválida, mais de 200 novas ou zero novas. Todos os erros do contrato são `APIError.invalidResponse`.

Na interface, o seletor **Modo de importação** oferece **Parcial** e **Integral**. No modo integral, **Manifesto de novas linhas** recebe as linhas novas e **Preencher modelo de novas linhas** fornece os campos conhecidos e deixa IDs vazios. A **Prévia integral** lista apenas as linhas novas do manifesto e informa a quantidade de linhas vinculadas, sem mostrar seus detalhes. Ela só é liberada quando todas as linhas estão classificadas conforme o contrato. Exigir dois consentimentos distintos, antes do envio e da confirmação. Manter dados fictícios.

### Roteiro de validação V2-02l

As três rodadas locais em Debug com AppKit precederam o [ensaio por HTTPS](#pdf-fictício-por-https-no-mac). A primeira cobriu os cancelamentos antes da última mudança de texto e da guarda de 200 da interface. A segunda repetiu o caminho de sucesso na versão final em banco novo. A terceira revalidou os cancelamentos na versão final em banco novo.

1. Confirmar que o modo parcial continua independente. No integral, deixar cada linha pendente, vinculada a candidato exclusivo válido, ou declarada nova por manifesto; nenhum estado incompleto deve liberar a prévia.
2. Validar manifesto vazio, só com espaços, acima de 32768 bytes, com cabeçalho, formato de separador inválido, LF e CRLF, com e sem quebra final. Aceitar apenas a sintaxe definida.
3. Para cada linha, conferir índice 1-based, data ISO, valor assinado com duas casas e ID estável fornecido. Rejeitar divergência da revisão, espaços, zeros à esquerda, `+`, ambiguidade e ID ausente.
4. Cobrir omissões, linhas excedentes, índice repetido, linha vinculada listada como nova e duplicidade entre novas; todos devem resultar em `APIError.invalidResponse`. Rejeitar zero novas e 201 novas; aceitar até 200 quando as demais linhas estiverem vinculadas.
5. Invalidar ou disputar um candidato após a decisão e confirmar que a recomparação bloqueia o vínculo. Verificar que manifestar uma linha pendente ou `.distinct` a marca `.distinct` somente na cópia usada pelo construtor e que nenhuma decisão visível da tela muda.
6. Usar conta inválida e ledger inválido e confirmar recusa. Conferir que o `PDFImport.make` mantém suas verificações de V2-02k, incluindo ordem documental, dados da linha e exclusividade dos vínculos.
7. Conferir os controles **Manifesto de novas linhas**, **Preencher modelo de novas linhas** e **Prévia integral**. O modelo deve deixar IDs em branco. A prévia lista as linhas novas e informa a quantidade vinculada, sem exibir detalhes destas. Cancelar antes de cada consentimento e confirmar que nenhuma escrita ocorre; após consentir, revisar as linhas novas e exigir o consentimento separado de confirmação.
8. Fechar ou descartar a revisão e confirmar que manifesto, prévia e escolhas temporárias não reaparecem. Registrar ambiente, entradas sintéticas, esperado, observado e evidência sanitizada quando o ensaio ocorrer.

### Ensaio integral V2-02l no Mac

**Rodada 1 · antes da última mudança de texto e da guarda de 200 na interface.** Em Mac Debug com AppKit, o leitor real abriu automaticamente um PDF textual fictício de três páginas e 37 linhas. Uma linha foi vinculada ao candidato existente de −R$ 47,64; as outras 36 foram declaradas novas com IDs sintéticos fornecidos. Um ID duplicado bloqueou a prévia; corrigir o ID reabilitou-a. Houve dois consentimentos distintos. Cancelar antes do envio e cancelar na prévia assinada manteve o saldo de R$ 952,36 e não criou recibo.

Na mesma rodada, a prévia exibiu somente as 36 linhas novas e a quantidade vinculada. Confirmar e reverter enviou as mesmas 36 linhas JSON exatas, sem enviar o PDF, por Express em HTTP loopback e PostgreSQL descartável; ambas as operações responderam HTTP 200. A conferência SQL por data, descrição, valor e multiplicidade encontrou zero divergências. Após confirmar, havia 37 lançamentos ativos e saldo de R$ 3.360,94. Após reverter, havia um lançamento ativo, 36 removidos logicamente e saldo de R$ 952,36.

**Rodada 2 · caminho de sucesso da versão final.** Em banco descartável novo, as fontes conferidas com `cmp` eram idênticas às de `950455d`. A prévia listou as mesmas 36 linhas novas e informou a quantidade vinculada; gravação e reversão usaram as mesmas 36 linhas JSON exatas e responderam HTTP 200. Contagens e saldos coincidiram com a primeira rodada, com zero divergências após gravar. Esta rodada não repetiu os dois cancelamentos, cobertos somente na primeira. O login foi automatizado em loopback; não houve HTTPS, login manual, escolha manual do arquivo nem produção.

**Rodada 3 · cancelamentos na versão final.** Em outro banco novo com as fontes de `950455d`, o login automatizado e o logout responderam HTTP 200. O primeiro cancelamento ocorreu antes de qualquer envio de linhas. Só o segundo teve um POST de prévia, com 36 linhas e HTTP 200. Não houve confirmação nem reversão. Após cada cancelamento, a conferência SQL mostrou um lançamento ativo, zero removidos, zero recibos e saldo de R$ 952,36. Não houve login manual, escolha manual do arquivo nem HTTPS.

### PDF fictício por HTTPS no Mac

Em 17/12/2026, a versão Release de `a8f6205` usou a API de teste pela rede privada. O servidor restringia as rotas disponíveis. As consultas de resumo e fluxo de caixa retornaram 404 nesse ambiente.

**Sessão manual.** O titular entrou por HTTPS (HTTP 200, cookie com Secure, HttpOnly e SameSite) e escolheu o PDF textual fictício. A prévia local exibiu três páginas, 37 lançamentos, saldo inicial de R$ 1.000,00, 18 entradas de R$ 3.098,52 e 19 saídas de R$ 737,58. O saldo final de R$ 3.360,94 confere com esses totais. A sessão terminou com logout HTTP 200 antes da conciliação.

**Sessão automatizada em base nova.** A automação externa da Release não conseguiu habilitar o botão Entrar. Em uma cópia Debug instrumentada, o teste autenticou via `SessionStore`, abriu o PDF pelo leitor local e usou eventos AppKit para operar os painéis. A seleção manual do arquivo pertence à sessão anterior. As tentativas de ajustar os cliques terminaram antes de enviar o lote.

A conta de teste já continha a saída de R$ 47,64 de 20/01/2026. O teste vinculou essa linha ao candidato existente e usou o manifesto para as outras 36. A prévia integral mostrou 36 novas e uma vinculada. Os créditos somaram R$ 3.098,52 e os débitos novos R$ 689,94, com acréscimo líquido de R$ 2.408,58.

| Etapa | Ativos | Removidos logicamente | Recibos confirmados | Recibos revertidos | Saldo |
|---|---:|---:|---:|---:|---:|
| Início | 1 | 0 | 0 | 0 | R$ 952,36 |
| Cancelar antes do envio | 1 | 0 | 0 | 0 | R$ 952,36 |
| Cancelar na prévia assinada | 1 | 0 | 0 | 0 | R$ 952,36 |
| Confirmar após os dois consentimentos | 37 | 0 | 1 | 0 | R$ 3.360,94 |
| Reverter pelo recibo aberto | 1 | 36 | 1 | 1 | R$ 952,36 |

O primeiro cancelamento não enviou linhas. O segundo gerou apenas um POST de prévia, com resposta 200. Os dois devolveram a tela à consulta inicial e preservaram o saldo no PostgreSQL descartável.

Na terceira passagem pelo painel, a prévia, a confirmação e a reversão responderam 200 por HTTPS. A API registrou JSON com 36 linhas, conta esperada e versão do PDF em cada requisição. A conferência por data, descrição, valor assinado e multiplicidade encontrou zero diferenças nos 37 lançamentos ativos após a gravação. O recibo exibiu 36 importados. A automação acionou **Reverter lote** na folha de confirmação e a tela exibiu **Lote revertido**. É o mesmo recibo, agora com reversão registrada.

Depois da reversão, uma conferência independente recalculou as 36 chaves de origem do manifesto e verificou titular, conta, datas, descrições, valores e remoções lógicas. Somente o movimento já vinculado permaneceu ativo. Na primeira execução, a busca interna por acessibilidade não localizou **Sair**.

Uma segunda base descartável reproduziu a tabela e a conferência das 36 chaves. Nas duas execuções, a automação do lote terminou com erro ao tentar acionar **Sair** e a rotina de encerramento fez logout. Em outra sessão Debug, sem repetir a importação, um clique por acessibilidade no botão **Sair** da barra lateral acionou o callback registrado no app. A sessão mudou para `signedOut` e o POST de logout retornou 200 por HTTPS.

Estas verificações cobrem o cenário sintético em sessões separadas. Não houve execução contínua de ponta a ponta na Release, teste em iPhone ou iPad, uso de declaração real ou liberação do piloto.

## V2-02k · Confirmação de lote PDF no perfil de teste

**Contrato de construção do lote.** O núcleo expõe `PDFImport.make(review:decisions:ledger:accountID:sourceIDs:) throws -> BankImportDraft`. A comparação deve ser refeita no momento da construção. Exigir `coverageReady == true`, ledger válido e conta corrente (`CHECKING`) em BRL. `sourceIDs` é a seleção explícita: aceitar de 1 a 200 chaves válidas de revisão; a função ordena as chaves do dicionário por índice no documento. Cada linha selecionada precisa estar simultaneamente como `.distinct` e `.noMatch` no resultado refeito, sem coincidência interna em `review.possibleDuplicates`. As linhas não selecionadas ficam de fora e o lote deve ser apresentado como parcial; nenhuma seleção ou identidade é inferida.

Para cada linha incluída, exigir data civil válida não posterior a `asOf`, valor não zero validado como `Decimal` exato em string assinada com ponto, duas casas decimais e até 12 dígitos inteiros, e descrição válida segundo `bankImport.controller`. Cada ID de origem deve ser fornecido explicitamente, ser único e obedecer a `[a-zA-Z0-9_.:-]{1,100}`. Erro de entrada ou divergência resulta em `APIError.invalidResponse`. O rascunho leva `source = "santander-pdf-test"` e `pdfVersion` igual a `ledger.version`; a versão é metadado de revisão, não prova de identidade do documento.

**Fluxo e limites.** Antes de qualquer requisição de escrita, apresentar consentimento local específico para enviar as linhas selecionadas ao perfil de teste. Depois da resposta, mostrar a prévia final com conta, versão, quantidade, linhas e indicação de lote parcial; exigir segundo consentimento explícito para confirmar. Persistir apenas no perfil descartável/autorizado de teste. Se a confirmação sofrer timeout, consultar o estado pelo identificador idempotente do pedido e mostrar o resultado conhecido; não repetir às cegas. O payload do recibo da API omite versão e IDs de origem. Enquanto o recibo estiver aberto, a interface apresenta versão e IDs a partir do rascunho local, distinguindo IDs de origem do extrato dos IDs internos de transação. A API guarda hash do pedido junto com versão e identificação. A reversão auditável é atômica para o lote inteiro, só pode ser iniciada na tela do recibo enquanto ela estiver aberta e recusa a operação completa se qualquer linha criada não estiver intacta.

### Roteiro de aceite V2-02k

Executar com PDF e ledger sintéticos e perfil/base de teste descartáveis. O PDF permanece no Mac; enviar apenas as linhas consentidas, nunca o arquivo bruto. Não usar conta pessoal nem alegar homologação.

1. Antes do primeiro consentimento, inspecionar a prévia local: nenhum tráfego de escrita deve ocorrer. Cancelar e sair descartam decisões e rascunho temporário.
2. Consentir o envio ao perfil de teste. Confirmar que a prévia contém somente as chaves escolhidas, na ordem do documento, identifica o lote parcial e aguarda o segundo consentimento. Cancelar nessa tela não grava lançamentos.
3. Testar limites: nenhuma seleção, 201 seleções, índice ausente/fora de faixa, ID ausente, duplicado, inferido ou fora do padrão; confirmar `APIError.invalidResponse` e ausência de gravação. Fornecer as chaves fora de ordem e confirmar que o construtor ordena os índices pelo documento.
4. Para linhas selecionadas, testar cada bloqueio: cobertura não pronta, conta que não seja corrente ou BRL, ledger inválido, estado que não seja `.distinct` e `.noMatch`, coincidência em `possibleDuplicates`, data posterior a `asOf`, valor zero, string decimal com forma inválida ou precisão excedente e descrição inválida. Recalcular a comparação antes de montar e confirmar que qualquer mudança de versão/estado bloqueia o lote.
5. Confirmar o lote com o segundo consentimento e verificar source `santander-pdf-test`, resposta do recibo da API sem IDs/versão em claro e hash do pedido associado à versão e identificação no registro da API. Enquanto a tela do recibo estiver aberta, conferir versão e IDs mostrados a partir do rascunho local e a distinção entre IDs de origem e IDs internos de transação. Confirmar que linhas omitidas não foram gravadas.
6. Simular timeout após envio e consultar estado do mesmo lote. Reabrir/consultar não deve criar duplicatas nem iniciar nova confirmação automaticamente.
7. Com o recibo aberto, reverter o lote e conferir auditoria. Alterar uma linha criada e tentar reverter: a reversão deve recusar atomicamente o lote inteiro, preservando também as linhas intactas. Confirmar que não há ação de reversão fora da tela do recibo aberta.
8. Sair/trocar titular ou servidor e confirmar descarte do estado temporário e isolamento do perfil de teste.

**Verificações executadas de V2-02k.** Passaram 547 testes SwiftPM, 621 testes Xcode para Mac e 164 testes de API em PostgreSQL descartável. A compilação Release para macOS concluiu sem assinatura e a integração de API foi repetida cinco vezes. Resultados locais com dados sintéticos; não comprovam homologação HTTPS com login e seleção manual, início do piloto, autorização para dados reais ou implantação.

**Ensaio Mac de confirmação, sem reversão.** Em uma cópia Debug instrumentada do app, foi injetado no painel um rascunho sintético. A execução usou HTTP loopback, Express e PostgreSQL descartável. O saldo sintético era R$ 952,36 antes e R$ 940,01 após confirmar uma saída de R$ 12,35. A tela exibiu versão e IDs a partir do rascunho local, distinguindo IDs de origem dos IDs internos de transação, embora a API omita esses campos no payload do recibo.

**Nova execução Mac de confirmação e reversão.** Com dados sintéticos, a automação AppKit acionou o botão destrutivo na folha de confirmação. `POST /api/transactions/import/reverse` respondeu HTTP 200 e a interface exibiu **Lote revertido**. No PostgreSQL descartável, após a reversão havia um lançamento ativo, um removido logicamente e um recibo revertido; o saldo foi restaurado a R$ 952,36. Esta é evidência de execução local do fluxo com base descartável, não homologação HTTPS, login manual, seleção manual de arquivo ou uso de dados reais.

## V2-02c · Conferência de recibos no Mac

Em **Importação → Abrir arquivo**, selecione o [PDF digitalizado fictício](recibos/Digitalizado.pdf). O leitor isolado renderiza uma imagem de até 1.800 pixels no maior lado e mostra o texto ao lado. Para PDF, tenta primeiro a camada textual. Se ela estiver vazia, usa Vision na imagem, como em fotos. Use **Ampliar** para conferir o original. PDFs com texto parcial ou invisível podem divergir da imagem. Uma leitura correta do total não garante que o OCR preservou as linhas e colunas.

Em página única, a escolha inicial é **A identificar**. Selecione **Recibo** para ver o [exemplo de conferência](recibos/conferencia.png). A sugestão exige a linha “Recibo fictício” no texto e um único TOTAL com moeda explícita e duas casas decimais. O marcador serve para demonstração e não comprova a origem do documento. No exemplo, o total impresso é R$ 35,50 após o desconto de R$ 4,50. O app lê a linha de total sem somar os itens. Rótulos concorrentes, incompatibilidade de moedas reconhecidas e ausência de valor claro deixam a sugestão pendente. Escolher **Extrato** suprime a sugestão. A sugestão por si só não vincula nem grava lançamentos.

## V2-02d · Planilhas bancárias e conferência de saldos no Mac

1. Em **Importação → Abrir arquivo**, abra a referência fictícia em [XLSX](planilhas/01%20-%20Referência.xlsx) ou [CSV](planilhas/01%20-%20Referência.csv).
2. Confira o [mapeamento](planilhas/mapeamento.png). Selecione **A · BRL**, datas DD/MM/AAAA e valores 1.234,56. Prepare a prévia e escolha **Usar como referência**.
3. Abra o segundo extrato em [XLSX](planilhas/02%20-%20Extrato.xlsx) ou [CSV](planilhas/02%20-%20Extrato.csv). Repita o mapeamento e confirme a mesma origem e conta. Salário e Livro já constam na referência. Só Café entra como débito novo de R$ 10,00.
4. Em **Conferir saldos**, informe 10,00 e 1222,00. O [saldo calculado](planilhas/saldos.png) inclui o extrato inteiro, com R$ 1.234,50 de crédito e R$ 22,50 de débitos. Troque o final para 1221,99 para ver uma diferença de −R$ 0,01. O saldo pode fechar mesmo com conflitos de identificador entre os arquivos. Revise cada pendência separadamente.

O mapeamento aceita de 3 a 12 colunas, com data textual DD/MM/AAAA ou AAAA-MM-DD, descrição e valor com sinal e duas casas decimais. Também aceita o padrão 1,234.56 e a conta fictícia C em USD. Preserve o identificador quando reconhecido. Use uma conta e uma moeda por arquivo, sem colunas separadas de débito e crédito. No CSV, use UTF-8 e ponto e vírgula, sem aspas. O app descarta a referência ao fechar a prévia. A comparação é local entre dois arquivos e não consulta o histórico do servidor.

## V2-02e · Conciliação autenticada e importação

Em **Lançamentos → Importação**, abra o primeiro XLSX de V2-02d, mapeie as colunas e selecione **Conciliar com histórico**. Use o extrato inteiro, sem referência local. Se ainda não houver conta ativa em BRL, crie uma conta corrente de teste com saldo inicial 10,00. Essa ação exige confirmação própria e persiste mesmo se fechar a importação. Escolha a conta e indique o código do emissor, por exemplo `banco-a`. Mantenha o código nas próximas importações.

Revise as linhas e selecione **Enviar para prévia**. O servidor recebe conta, moeda, origem e de 1 a 200 linhas normalizadas com identificador obrigatório. O arquivo permanece no Mac. Fechar ou editar antes de confirmar não cria lançamentos. Marque a confirmação e clique em **Importar**. Repita com o segundo XLSX. Espere dois movimentos conhecidos, um novo e saldo final de R$ 1.222,00. Repetir o arquivo inteiro deve deixar a confirmação indisponível.

- `POST /api/transactions/import/preview` consulta a conta do usuário e o histórico. Um identificador conhecido com conteúdo divergente bloqueia o lote. Outra linha na mesma conta com data, sinal e valor iguais exige conferência, inclusive em transferências. Esse critério conservador pode bloquear movimentos legítimos. A criação manual também recusa colisões com lançamentos bancários.
- `POST /api/transactions/import` exige a prévia assinada e o mesmo conteúdo. Sob bloqueio da conta, revalida o histórico, grava os lançamentos novos, atualiza o saldo e emite o recibo na mesma transação. A identidade considera usuário, conta, emissor e identificador de origem. Repetir a confirmação devolve o mesmo recibo.
- `GET /api/transactions/import/:batchId` lê um recibo do usuário. Em caso de resposta perdida, **Consultar recibo** usa `POST /api/transactions/import/resolve`. Se o lote não foi gravado, a operação registra seu cancelamento sob o mesmo bloqueio e impede confirmação tardia. Se foi gravado, retorna o recibo existente. A pendência fica em memória ao fechar a janela na mesma sessão. Sair ou encerrar o app descarta a referência local. O app nunca repete a confirmação automaticamente.

Aplicar a migração `20261214000000_bank_import` e regenerar o Prisma Client antes de usar. O [teste de integração](../../../apps/api/src/__tests__/bankImport.integration.test.ts) exige PostgreSQL descartável e `DINHEIRO_IMPORT_DISPOSABLE_DB=true`. Cobre BRL e USD, isolamento, alteração após prévia, concorrência e falha antes ou depois da gravação. No ensaio do cliente Swift com API local isolada, dois XLSX, perda simulada da resposta e consulta do recibo produziram três movimentos e saldo final de R$ 1.222,00.

Faltam a validação interativa autenticada e de acessibilidade, o tratamento explícito de colisões legítimas, a retomada após encerrar a sessão, a seleção de aba e intervalo e a vinculação persistente de documentos ao histórico. A prévia de recibos continua local.

## V2-02f · Conferência de recibo no Mac

Abra [Digitalizado.pdf](recibos/Digitalizado.pdf) em Importação e selecione **Recibo → Conferir com histórico de exemplo**. O leitor verifica o SHA-256 dos bytes originais. Uma cópia alterada ou outro arquivo com o mesmo texto não habilita a conferência.

1. Confira na página 1 a data de 13/12/2026 e o total de R$ 35,50 após o desconto. A prévia deixa a data para digitação quando há mais de uma data com barras ou o dia pode ser confundido com o mês.
2. Escolha **Conta de exemplo**. Altere para 35,51 e verifique que o candidato desaparece. Restaure 35,50 e confira a descrição da papelaria. Apenas uma saída ou compra no cartão pode ser selecionada. Transferências, juros, pendências e correspondências múltiplas impedem a confirmação.
3. Marque a conferência e clique em **Conferir este lançamento**. O app volta a verificar a versão e o candidato. Desfaça a conferência ou feche a folha. Ao reabrir, nenhuma seleção deve permanecer.

O exemplo local funciona em memória. Em uma sessão de teste, a opção **Usar perfil de teste autorizado** consulta apenas `GET /api/analytics/receipt-test-history`. A API exige autenticação, ambiente `test`, titular fixado por `DINHEIRO_RECEIPT_TEST_USER_ID` e e-mail no domínio reservado `example.invalid`. Use somente uma base sintética. Sem autorização não há consulta alternativa ao razão pessoal. A rota recebe apenas a requisição de leitura, sem o arquivo, OCR ou filtros. Fechar a folha descarta o resultado. O vínculo persistente e a homologação com documentos reais continuam fora do piloto.
