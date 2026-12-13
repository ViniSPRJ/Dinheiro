# Versão de avaliação Apple · 12/12/2026

Código `99b8ac66bb089a7dbc52f6987dc076308134b3ab`. O pedido de avançar com o PRD inteiro liberou a preparação dos lotes C a G. Os 25 cartões têm entregas candidatas em revisão. O [aceite de B12](aceite-consulta.md) permanece bloqueado. Os 23 cartões aprovados até B11 não equivalem à aprovação de distribuição.

## Evidências de integração

| Destino | Resultado com Xcode 27.2 |
|---|---|
| Mac M5 Max, macOS 27.2.1 | Debug e Release compilados, 182 testes Debug aprovados |
| Simulador iPad Pro 13″ M5, iOS 27.2 | Build Debug e 181 testes aprovados |
| Simulador iPhone 18 Pro, iOS 27.2 | Build Debug e 181 testes aprovados |
| Núcleo SwiftPM | 162 testes em Debug e 162 em Release |

Zero falhas e zero testes ignorados nos esquemas. O teste de tamanho do cartão via NSHostingView vale só no Mac. Usar os destinos e comandos da [rodada 6](aceite-consulta.md) e `swift test --package-path apps/ios -c debug`, repetindo com `-c release`. Avisos de prévias, comandos em foco e integração de atalhos do Xcode não impediram os testes.

O ensaio visual no Mac usou Debug com identificador separado, API local HTTP restrita a loopback e PostgreSQL descartável. O ensaio inicial precedeu os ajustes da revisão nos estados de erro, no formulário e na exibição fiscal. Os três esquemas foram repetidos após os ajustes. Não houve ensaio de rede em aparelho físico.

| Lote | Observado | Falta para aceite |
|---|---|---|
| C01–C04 | Em Contas, a opção iniciou desligada. Após habilitar e parar a API, ⌘R exibiu a hora da cópia e os saldos originais R$ 100 e US$ 20. A reconexão com nova leitura voltou a R$ 214,81. Desativar offline removeu os valores e sair retornou à entrada. O teste automatizado distingue erro HTTP da ausência de conexão. | [Cache](cache.md) limitado a saldos e à sessão ativa. Validar proteção e migração em dispositivos, retenção e reabertura após encerramento. |
| D01–D04 | Simulei despesa de R$ 35,50. A revisão precedeu a confirmação, sem POST financeiro. Os testes cobrem duplo envio, cancelamento e resultado incerto. | [Escrita](escrita.md) real desativada. Faltam titularidade e idempotência no servidor, reconciliação e autorização para gravar. |
| D05–D08 | ⌘5 abriu Planejamento com estados vazios de metas e orçamentos. As duas rotas responderam 200. [Importação](importacao.md) especificada. | Confirmar moedas e períodos do orçamento. Não há importador de documentos no cliente Apple. |
| E01–E05 | Carteira manteve o custo de R$ 234,81 e mostrou as consultas de dividendos, índices sem histórico suficiente e meses fiscais vazios. As três rotas retornaram 200. | Exigir moeda comprovada para totais e isenção e base temporal comparável para diferenças em pontos percentuais. Faltam ensaios visuais com dados por período e falha parcial. |
| F01–F04 | A [prévia](ia.md) no Mac iniciou desligada. Ao ativar, selecionou Híbrido. A confirmação local simulada exibiu uma explicação de carteira fictícia. Nenhuma inferência ou cobrança. | [Roteiro do piloto](piloto-ia.md) ainda exige limites e destinos aprovados para conexão real. |
| G01–G04 | Menu Consultar no Mac e navegação por teclado. Política de widget testada isoladamente. [Extensões](extensoes.md) e [distribuição](distribuicao.md) documentadas. | Conferir ações do menu em janelas simultâneas e fluxo com VoiceOver. Sem extensão instalada, assinatura de distribuição ou publicação. |

## Documentos e iPad

A extração web de recibos depende do serviço de OCR. O teste `cd apps/ml-service && PYTHONPATH=. python3 -B app/services/test_receipt_parser.py` passou com texto sintético, incluindo separadores decimais, milhares por espaço e rejeição de recibos com marcadores de dólar. O [ensaio posterior com Tesseract](importacao.md) processou 12 arquivos sintéticos e encontrou erro de leitura em um item. O [plano para iPad](conexao-ipad.md) pressupõe um endereço privado HTTPS ainda não homologado, com sessão própria no dispositivo.
