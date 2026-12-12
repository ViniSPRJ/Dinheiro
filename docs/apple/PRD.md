# Dinheiro para Mac, iPad e iPhone

**PRD 1.2 · 12/12/2026 · Implementação em homologação**

O primeiro lançamento deve permitir que uma pessoa abra o Dinheiro em qualquer um dos três dispositivos e responda com segurança a quatro perguntas. Quanto tenho em cada moeda? O que entrou e saiu neste mês? Quais lançamentos explicam o resultado? Quanto investi e qual parte da carteira tem avaliação confiável?

[Instruções para o Codex](SUPERVISOR.md) · [Fila de tarefas](FILA.md) · [Primeiro cartão](tarefas/A00.md)

## 1. Produto e recorte

O Dinheiro atende quem acompanha finanças pessoais e investimentos no Brasil. Preservar conta, histórico e regras da instalação existente. A web continua disponível durante a migração. O primeiro lançamento é de **consulta autenticada**. Gravações, cache financeiro persistente, copiloto interativo e extensões entram separadamente.

| Dispositivo | Uso prioritário | Aceite da primeira versão |
|---|---|---|
| Mac | Conferir o mês e analisar a carteira | Barra lateral, janela redimensionável, navegação por teclado e atualização sem perder contexto |
| iPad | Alternar entre painel e extrato | Largura regular e compacta, Split View, rotação preserva seleção |
| iPhone | Consultar saldo e lançamentos rapidamente | Abas com rótulos, texto ampliado e atualização acessível com uma mão |

A prioridade de desenvolvimento começa pelo Mac. A aceitação da primeira versão exige os três destinos. Metas iniciais propostas para A02 incluem macOS 14+, iOS e iPadOS 17+, Xcode 16+ e compilador Swift 6. Confirmar versões reais e modo de linguagem antes de distribuir implementação. Manter o diretório apps/ios para evitar migração de caminhos sem benefício imediato.

## 2. Requisitos de consulta

| ID | Comportamento exigido | Evidência | Cartões |
|---|---|---|---|
| R1 | Entrar em servidor confiável, bloquear o app e sair mesmo sem rede. Sessão antiga não pode repovoar a tela. | Login, expiração, cancelamento biométrico, dois usuários e troca de servidor | A05–A07, A10–A11 |
| R2 | Navegar nas quatro áreas com foco, nomes acessíveis, estados de carga, vazio, erro e nova tentativa | Testes manuais em três tamanhos e VoiceOver | A08–A11 |
| R3 | Exibir patrimônio, receitas, despesas e saldo do mês fornecidos pela API e até seis meses de fluxo | Comparação com respostas sintéticas, inclusive erro só no gráfico | B01–B03 |
| R4 | Distinguir contas ativas, instituição e saldo por moeda | BRL e USD sem soma nominal | B04–B05 |
| R5 | Consultar extrato paginado com tipo, data civil, descrição, situação e valor | Duas páginas, transferência, falha e nova tentativa | B06–B07 |
| R6 | Separar capital investido da revisão diária M1 e explicitar cobertura | Revisão desativada, pendente, falha, completa e incompleta | B08–B10 |
| R7 | Operar sem depender de mudanças no servidor ou na web | Registro de integração e matriz de aceite por SHA | A00–A04, B11–B12 |

### Regras que evitam interpretações financeiras erradas

- Usar Decimal para dinheiro. Converter para ponto flutuante somente na camada gráfica, mantendo o valor exato para leitura. Formatar em pt-BR conforme a moeda de origem.
- Se faltar uma base monetária verificável, indicar “Moeda não informada” ou “Total indisponível”. O controlador de contas da base examinada soma saldos sem separar moedas. Validar também os agregados do painel antes de exibi-los. Proibir conversão presumida.
- Data do lançamento é civil. Instantes da revisão usam America/Sao_Paulo com data e hora. Respeitar o período retornado pelo servidor. Valores indisponíveis, zero e ausência de registros têm significados diferentes.
- Transferência tem tipo próprio. Indicadores e impostos vêm do servidor. Se houver divergência, registrar e bloquear o indicador afetado.
- M1 incompleto mostra somente subtotal conhecido e quantidade sem cotação válida. Nunca gerar pesos, total estimado ou proposta a partir de cobertura parcial. Nenhuma ordem financeira é executada.

## 3. Integração

SwiftUI e Swift Charts compartilham componentes. A tela recebe operações injetadas, o repositório coordena consultas e o cliente URLSession fala com a API Express. PostgreSQL permanece como fonte de verdade. Nenhum cliente abre conexão direta com o banco. A aplicação web e os serviços existentes ficam intactos neste plano de trabalho.

| Operação sob /api | Fonte a confirmar em A01 | Particularidade |
|---|---|---|
| POST auth/login, auth/refresh-token, auth/logout | auth.controller.ts | data.accessToken e cookie HttpOnly de renovação. Logout pode retornar só mensagem |
| GET analytics/dashboard e analytics/cash-flow | analytics.controller.ts | data.summary e data.cashFlow em chamadas separadas |
| GET accounts | account.controller.ts | data.accounts, currentBalance e currency |
| GET transactions?page=1 | transaction.controller.ts | data.transactions e data.pagination, páginas a partir de 1 |
| GET investments | investment.controller.ts | data.investments e data.totalInvested |
| GET advisor/daily-review | routes/advisor.routes.ts e docs/dinheiro-m1.md | data.enabled, result opcional e report opcional |

A01 deve confirmar cada contrato na revisão que será implementada. A renovação usa o cookie do servidor. A07 precisa verificar a retomada após reinício antes de prometer login persistente. Credenciais ficam fora de arquivos locais, prompts e telemetria. Ocultar valores no alternador de apps. Erros de sessão encerram o acesso aos dados protegidos. Sem rede na primeira versão, informar a indisponibilidade e oferecer nova tentativa.

## 4. Evolução após a consulta

| Lote | Resultado planejado | Limite desta fila |
|---|---|---|
| C | Consulta offline opcional, isolada por usuário e servidor, com data da última sincronização | SwiftData condicionado à proteção comprovada. Sem fila de escrita |
| D | Rascunho e confirmação de lançamentos, orçamento e metas | Escrita em ambiente descartável sob autorização. Importação chega até especificação. Gestão de cartões, edição, exclusão e importação real exigem novos cartões |
| E | Dividendos, benchmark comparável e resumo fiscal | Sem operações de corretora ou emissão de guia. E05 integra também planejamento |
| F | Copiloto opcional com modos Local, Nuvem e Híbrido | F01–F04 cobrem contrato, prévia e plano de ensaio sintético. Inferência real, categorização e alertas proativos exigem nova decisão |
| G | Atalhos, privacidade e distribuição | Componentes e planejamento. Widgets, Siri, Handoff, notificações, Pencil, múltiplas janelas e publicação precisam de integração posterior |

Os modelos usados para programar no T3 Code são independentes da IA que poderá atender o usuário dentro do Dinheiro. Instalar o app não deve exigir T3 Code nem um modelo local ativo. Uma falha do copiloto não pode interromper a consulta financeira.

### 4.1. Copiloto financeiro no Mac

O copiloto começa desligado. Ao ativá-lo, a pessoa escolhe o modo, o provedor e o modelo entre opções autorizadas. A interface sugere **Híbrido** e mostra qual modelo produziu cada explicação. As preferências ficam isoladas por usuário e servidor.

| Modo | Comportamento esperado |
|---|---|
| Local | Usar exclusivamente o modelo privado escolhido, por exemplo GLM ou Qwen. Se estiver indisponível, manter a consulta e oferecer nova tentativa local. |
| Nuvem (Cloud) | Mostrar a prévia para o provedor escolhido, por exemplo Claude ou uma API compatível com OpenAI. Cada envio depende de aprovação explícita. |
| Híbrido | Começar localmente. Em uma comparação de cenários ou a pedido da pessoa, oferecer uma segunda análise na nuvem. Recusar preserva a resposta local. Falhas e timeouts nunca disparam outra chamada. |

**Dados e controle.** O app calcula valores, conversões BRL/USD e cobertura por regras determinísticas. O copiloto explica os resultados sem executar operações. Para contexto incompleto, mostrar as lacunas e dispensar inferência. Exigir consentimento para usar contexto local. Antes de cada envio externo, mostrar finalidade, destino, modelo, campos e valores exatos, custo máximo e saldo dos limites. Permitir cancelar. A autorização vale uma vez e perde validade se mudar o conteúdo, a sessão, o modelo ou o destino. Usar somente agregados permitidos, sem extratos, posições individuais, texto livre, identificadores ou credenciais. O backend revalida a autorização e os campos.

**Rede e orçamento.** Permitir destinos privados previamente autorizados em loopback ou via Tailscale autenticado para os Macs M5 e M4, sem portas públicas. Validar cada destino antes de habilitá-lo. Exigir HTTPS e credenciais externas no backend. Reservar o custo máximo em USD por chamada de nuvem de forma atômica contra limites diário e mensal por usuário. Sem preço ou limite definido, ou se qualquer teto for excedido, bloquear o envio externo. Não repetir nem liberar automaticamente a reserva após timeout. O histórico apagável mostra data, rota, modelo, estado e custo reservado, sem prompts, respostas ou dados da carteira. Limpar a tela de histórico preserva os controles de gastos.

**Limite desta etapa.** O [M1 atual](../dinheiro-m1.md#dados-e-inferência) usa uma rota por vez para escolher o foco da revisão, com modelo local em loopback ou prompt externo fixo sobre carteira fictícia. Na mesma revisão, inclusive com foco externo, o OpenSwarm pode conferir separadamente os agregados por classe em loopback com `stage: false`. O copiloto não altera esse contrato. [F01](tarefas/F01.md) define a arquitetura, [F02](tarefas/F02.md) testa a filtragem, [F03](tarefas/F03.md) simula a experiência e [F04](tarefas/F04.md) planeja os ensaios. A conexão privada remota, o roteamento em produção e o uso de agregados reais na nuvem dependem de novos cartões, revisão de privacidade e liberação explícita. O piloto não faz chamadas reais.

### 4.2. Conexão privada e documentos

Mac, iPad e iPhone devem compartilhar uma API HTTPS em host privado independente do Mac de uso diário. Cada dispositivo inicia sua sessão. A consulta financeira continua disponível se os modelos locais estiverem desligados. O [roteiro de conexão do iPad](registros/conexao-ipad.md) define as verificações em aparelho físico e a separação entre aplicação, banco e inferência.

O lote D08 especifica a [importação segura](registros/importacao.md) de fotos e PDFs de recibos, extratos, CSV, OFX e planilhas XLSX. A prévia deve separar BRL e USD, destacar itens rejeitados e repetidos, permitir corrigir ou cancelar e impedir qualquer gravação sem confirmação. Um novo lote é necessário para a integração nativa de documentos. Nenhum arquivo financeiro deve ser entregue ao copiloto como efeito de uma importação.

## 5. Aceite e acompanhamento

O Codex registra versão, destino, cenário, resultado, evidência sanitizada e defeito ligado ao cartão. A aprovação vale para o SHA testado. Alterar o código exige repetir os cenários afetados.

| Cenário obrigatório de B12 | Resultado esperado nos três destinos |
|---|---|
| Sessão A, duas requisições expiradas, saída, sessão B | Uma renovação simultânea e nenhum dado de A visível em B |
| Conta BRL 100 e USD 20, sem câmbio | Dois saldos e nenhum total de 120 rotulado em moeda única |
| Receita 100, despesa 40, transferência 10 e saldo mensal 60 fornecido pelo servidor | Gráfico separa 100 e 40, saldo 60, transferência identificada |
| Extrato com duas páginas e data civil 2024-02-29 | Ordem estável e dia 29/02 em São Paulo |
| M1 parcial com subtotal 120 e duas posições sem marcação | Subtotal identificado, duas ausências e ausência de pesos ou proposta |
| Queda de rede, sessão expirada, API vazia e falha exclusiva de M1 | Cada situação tem mensagem e recuperação apropriadas. Falha M1 preserva investimentos |
| Texto ampliado, VoiceOver, teclado ou rotação conforme dispositivo | Fluxo de login até logout utilizável sem depender de cor, sem corte de valores |

Metas de liberação propostas incluem 100% dos cenários obrigatórios aprovados, zero divergências monetárias sem explicação, zero vazamentos entre sessões e zero defeitos bloqueadores em aberto. Medir tempo de entrada até o painel e latência de atualização em dez execuções por destino com a mesma massa sintética. Registrar mediana, pior caso e ambiente antes de fixar meta de desempenho. Nenhuma coleta externa automática.

**Decisões do responsável pelo produto** incluem versões mínimas definitivas, endereço confiável de produção, política de retenção offline, liberação de escrita, modelos e destinos autorizados para inferência real, identificador do app, equipe de assinatura e canal de distribuição. Usar simuladores e dados sintéticos para progredir nas tarefas independentes. Manter desativado o recurso que dependa de decisão pendente.
