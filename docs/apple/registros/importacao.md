# D08 · Importação segura no Mac e no iPad

**Proposta para revisão após B12 e [D01](escrita.md).** Base `21d54e1`. Esta etapa especifica o fluxo. Nenhum arquivo foi enviado e nenhum lançamento foi criado. A liberação de importação real exige novos cartões conforme o [PRD](../PRD.md).

## Capacidades verificadas no código

| Entrada | Implementação encontrada | Efeito |
|---|---|---|
| Foto ou PDF de recibo na web | [Formulário](../../../apps/web/src/components/features/TransactionModal.tsx), linhas 180–208 e 242–254. O seletor aceita `image/*` e `application/pdf`. | Selecionar envia o arquivo para extração. Valor, data e estabelecimento podem preencher campos. Salvar é uma ação separada. |
| Recibo na API | [Rotas](../../../apps/api/src/routes/transaction.routes.ts), linhas 7–17, e [controlador](../../../apps/api/src/controllers/transaction.controller.ts), linhas 508–538. `POST /api/transactions/extract-receipt` autenticado, um campo multipart `file` em memória, até 10 MiB. | A extração não cria transação. A API pode responder HTTP 200 com `available: false`. Manter entrada manual disponível. |
| CSV e OFX na API | [Controlador](../../../apps/api/src/controllers/transaction.controller.ts), linhas 500–506. `POST /api/transactions/import` responde HTTP 501. | Não interpreta nem grava linhas. |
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
| PDF | Uma página sem criptografia, até 5 MiB. A partir de V2-02c, a ausência de texto selecionável aciona OCR local. |
| PNG e JPEG | Uma imagem, até 5 MiB e 20 milhões de pixels. OCR local com Vision. |

CSV e OFX têm teto de 256 KiB. Tabelas convergem para a validação CSV e exibem linhas convertidas, até mil registros. PDF e imagem mostram até 50 mil caracteres para conferência manual. Não interpretar o texto como lançamento nem presumir que o total está correto. Ensaios em disco com seis arquivos sintéticos confirmaram a leitura, inclusive XLSX compactado e o valor 35,50 no PDF e nas duas imagens. Os testes de cancelamento incluem um leitor que ignora o encerramento normal.

## V2-02c · Conferência de recibos no Mac

Em **Importação → Abrir arquivo**, selecione o [PDF digitalizado fictício](recibos/Digitalizado.pdf). O leitor isolado renderiza uma imagem de até 1.800 pixels no maior lado e mostra o texto ao lado. Para PDF, tenta primeiro a camada textual. Se ela estiver vazia, usa Vision na imagem, como em fotos. Use **Ampliar** para conferir o original. PDFs com texto parcial ou invisível podem divergir da imagem. Uma leitura correta do total não garante que o OCR preservou as linhas e colunas.

A escolha inicial é **A identificar**. Selecione **Recibo** para ver o [exemplo de conferência](recibos/conferencia.png). A sugestão exige a linha “Recibo fictício” no texto e um único TOTAL com moeda explícita e duas casas decimais. O marcador serve para demonstração e não comprova a origem do documento. No exemplo, o total impresso é R$ 35,50 após o desconto de R$ 4,50. O app lê a linha de total sem somar os itens. Rótulos concorrentes, incompatibilidade de moedas reconhecidas e ausência de valor claro deixam a sugestão pendente. Escolher **Extrato** suprime a sugestão. Não há vinculação ou gravação de lançamentos.

## V2-02d · Planilhas bancárias e conferência de saldos no Mac

1. Em **Importação → Abrir arquivo**, abra a referência fictícia em [XLSX](planilhas/01%20-%20Referência.xlsx) ou [CSV](planilhas/01%20-%20Referência.csv).
2. Confira o [mapeamento](planilhas/mapeamento.png). Selecione **A · BRL**, datas DD/MM/AAAA e valores 1.234,56. Prepare a prévia e escolha **Usar como referência**.
3. Abra o segundo extrato em [XLSX](planilhas/02%20-%20Extrato.xlsx) ou [CSV](planilhas/02%20-%20Extrato.csv). Repita o mapeamento e confirme a mesma origem e conta. Salário e Livro já constam na referência. Só Café entra como débito novo de R$ 10,00.
4. Em **Conferir saldos**, informe 10,00 e 1222,00. O [saldo calculado](planilhas/saldos.png) inclui o extrato inteiro, com R$ 1.234,50 de crédito e R$ 22,50 de débitos. Troque o final para 1221,99 para ver uma diferença de −R$ 0,01. O saldo pode fechar mesmo com conflitos de identificador entre os arquivos. Revise cada pendência separadamente.

O mapeamento aceita de 3 a 12 colunas, com data textual DD/MM/AAAA ou AAAA-MM-DD, descrição e valor com sinal e duas casas decimais. Também aceita o padrão 1,234.56 e a conta fictícia C em USD. Preserve o identificador quando reconhecido. Use uma conta e uma moeda por arquivo, sem colunas separadas de débito e crédito. No CSV, use UTF-8 e ponto e vírgula, sem aspas. O app descarta a referência ao fechar a prévia. A comparação é local entre dois arquivos e não consulta o histórico do servidor.

Ainda pendentes a seleção de aba e intervalo, mapeamento de outros formatos bancários, vínculo com histórico conciliado e confirmação de escrita no servidor. A validação do seletor com navegação autenticada e acessibilidade permanece pendente.

## Prévia proposta

1. Selecionar no app Arquivos ou no Finder. Ler apenas o arquivo escolhido. Validar assinatura, tamanho e formato antes de processar. Exibir o destino e pedir consentimento antes de enviar qualquer conteúdo. O piloto usa apenas exemplos sintéticos locais. Nenhum envio a LLM ou criação automática.
2. Para imagem ou PDF, distinguir recibo único de extrato. No recibo, revisar visualmente documento, valor, moeda, data e descrição. Bloquear arquivos protegidos, ilegíveis ou com múltiplos totais ambíguos. Para extratos, exigir mapeamento de linhas e reconciliação por período e conta.
3. Para CSV, confirmar codificação, separador, formato de data, coluna de sinal e casas decimais. Para XLSX, escolher aba e intervalo visíveis e aceitar somente valores literais. Rejeitar fórmulas, macros e referências externas. Para OFX, validar conta, moeda, sinal e identificador bancário `FITID`. Não resolver entidades ou recursos externos.
4. Validar limites de páginas, pixels, linhas, tamanho descompactado e tempo de processamento antes da liberação. Esses limites ainda precisam de medição. Os 10 MiB observados valem só para o upload de recibo e não limitam a expansão do conteúdo. Sem limites definidos, manter bloqueado.
5. Exibir linha original, motivo de recusa e resultado normalizado. Aplicar a validação de D01. Exigir conta de destino e moeda de origem BRL ou USD explícita e compatível. Mostrar créditos e débitos por moeda. Não converter a origem com a PTAX de exibição.
6. Distinguir duplicata comprovada de coincidência provável. No mesmo servidor, usuário e conta, usar identificador estável da origem e verificar conteúdo. Identificador repetido com dados divergentes exige resolução. Sem identificador, comparar conta, moeda, data, quantia com sinal e descrição normalizada apenas para sinalizar revisão. Nunca eliminar automaticamente dois pagamentos semelhantes.
7. Contabilizar cada linha uma vez. Uma linha inválida ou ambígua fica rejeitada até correção. Entre as válidas, separar repetições comprovadas e aceitar o restante apenas na prévia. Cancelar descarta conteúdo temporário, inclusive ao trocar de sessão. Não registrar arquivo, nome, texto OCR ou dados financeiros em logs.

## Ensaio sintético sem upload

Exemplo de arquivo CSV com separador de ponto e vírgula e decimal com vírgula. A é uma conta BRL, C é uma conta USD. O segundo arquivo idêntico deve ser reconhecido na mesma prévia simulada.

```csv
origem;conta;data;descricao;moeda;valor
a1;A;2026-12-10;Reembolso;BRL;20,00
a2;C;2026-12-10;Livro;USD;-12,50
a1;A;2026-12-10;Reembolso;BRL;20,00
a3;A;2026-02-29;Data invalida;BRL;-5,00
a4;C;2026-12-10;Moeda divergente;BRL;1,00
```

Resultado esperado na primeira leitura com origem e identificadores estáveis, sem registros anteriores. **5 linhas = 2 aceitas + 2 rejeitadas + 1 repetida**. Crédito de R$ 20,00 e débito de US$ 12,50. Cancelar deixa zero gravações. Reabrir após cancelar não pode marcar as linhas como importadas.

Antes de liberar envio, exigir prévia autenticada sem mutação, confirmação vinculada ao conteúdo revisado, deduplicação concorrente garantida no servidor e recibo por lote e linha. Uma tentativa repetida precisa retornar o resultado anterior sem alterar saldos novamente. Em resultado incerto, consultar o lote antes de permitir nova ação. Até haver esse contrato, manter o envio desativado.
