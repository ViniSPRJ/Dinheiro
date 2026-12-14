# A01 — Contrato de leitura do Dinheiro para macOS

Base `49b116e`. Conferência estática em `apps/api/src` e `apps/api/prisma/schema.prisma`. Os exemplos são projeções mínimas sintéticas de respostas HTTP 200. O cliente pode ignorar chaves adicionais. Campos obrigatórios ausentes, nulos indevidos e decimais inválidos devem gerar erro de formato, nunca zero.

## Sessão

Os caminhos abaixo são relativos à base HTTPS terminada em `/api` (index.ts:76–92). Enviar JSON e aceitar JSON. Os seis GET e o logout exigem `Authorization: Bearer <accessToken>` (middleware/auth.ts:27–60 e routes/*.routes.ts). O login e a renovação dispensam Bearer.

| Método e caminho | Corpo e resposta mínima | Evidência em controllers/auth.controller.ts |
|---|---|---|
| POST auth/login | `{"email":"teste@example.invalid","password":"exemplo"}` → `{"status":"success","data":{"accessToken":"sintetico"}}` | 17–20,122–181. E-mail válido e senha não vazia. Também retorna user. |
| POST auth/refresh-token | `{}` → `{"status":"success","data":{"accessToken":"novo"}}` | 187–249. Exige cookie válido, revoga o anterior e envia outro. |
| POST auth/logout | `{}` → `{"status":"success","message":"Logged out successfully"}` | 253–274 e routes/auth.routes.ts:22. Revoga o cookie se presente e o limpa. Não exigir data. |

Login e renovação retornam token textual e cookie refreshToken HttpOnly, SameSite Strict, Secure em produção, duração de sete dias. Usar sessão efêmera isolada por usuário e servidor. Não registrar tokens, corpo ou cookie. Uma renovação compartilhada após 401 em consulta, com no máximo uma repetição. Invalidar a sessão local ao sair, mesmo se a rede falhar. Se o Bearer expirou, o middleware devolve 401 antes do controlador de logout (middleware/auth.ts:65–69). Confirmar apenas a saída local, sem prometer revogação remota ou limpeza do cookie no servidor. Persistência entre sessões ainda depende de A07.

## Consultas

Sem moeda comprovada, mostrar “Moeda não informada” para valores individuais e “Total indisponível” para agregados. Não presumir BRL nem somar moedas diferentes.

Todos os exemplos usam status success e data obrigatórios. Caminhos montados por index.ts e routes/{analytics,account,transaction,investment,advisor}.routes.ts. Linhas de controladores abaixo relativas a controllers/.

### GET analytics/dashboard

`{"status":"success","data":{"summary":{"netWorth":100,"income":50,"expenses":10,"balance":40},"period":{"start":"2026-01-01T03:00:00.000Z","end":"2026-01-15T12:00:00.000Z"}}}`

analytics.controller.ts:5–27,47–52,118–129,169–185. Respeitar os instantes ISO 8601 de data.period.start e data.period.end na interface. Período padrão month do primeiro dia local do servidor até agora. Aceita period e o par startDate/endDate. summary traz números, inclusive totalAssets e totalLiabilities. Patrimônio é ativo menos passivo de contas. Saldo do mês é receita menos despesa. Fuso efetivo e moeda dos agregados pendentes, sem conversão comprovada.

### GET analytics/cash-flow

`{"status":"success","data":{"cashFlow":[{"month":"2026-01","income":50,"expenses":10}]}}`

analytics.controller.ts:197–235. Amostra de um dos 12 pontos em ordem crescente. Valores numéricos e chave textual YYYY-MM derivada de ISO UTC sobre datas locais. A borda do mês depende do fuso do servidor. Preservar a chave recebida. Moeda pendente.

### GET accounts

`{"status":"success","data":{"accounts":[{"id":"a","name":"Conta","currency":"USD","currentBalance":"10.01","institution":null,"isActive":true,"isArchived":false}],"totalBalance":10.01}}`

account.controller.ts:10,19–44 e schema.prisma:73–88. Identificador, nome e moeda textuais, instituição opcional, saldo Decimal(15,2). Arquivadas excluídas salvo includeArchived=true. Agrupar saldos ativos não arquivados por currency. O totalBalance numérico pode misturar BRL e USD. Não usá-lo como saldo consolidado.

### GET transactions?page=1&limit=50

`{"status":"success","data":{"transactions":[{"id":"t","description":"Mercado","type":"EXPENSE","amount":"9.90","date":"2024-02-29T00:00:00.000Z","accountId":null}],"pagination":{"page":1,"limit":50,"total":1,"totalPages":1}}}`

transaction.controller.ts:25–26,107–178 e schema.prisma:122–140. Ordenação por date e createdAt decrescentes. Inteiros page e limit iniciam em 1 e 50 por padrão. totalPages é o teto de total/limit, inclusive zero. Strings id, description e type. amount Decimal(15,2). Data civil SQL DATE, manter o dia mesmo em São Paulo. accountId opcional e seleção de account sem moeda. Resolver por vínculo comprovado ou informar moeda desconhecida.

### GET investments

`{"status":"success","data":{"investments":[{"id":"i","name":"Ativo","ticker":null,"totalInvested":"15.00"}],"totalInvested":15}}`

investment.controller.ts:54–85 e schema.prisma:271–286. Lista não excluída, filtro type opcional. id e name textuais, ticker e accountId opcionais. Custo Decimal(15,2) por posição e soma numérica. Moeda pendente. Não confundir custo com valor de mercado ou patrimônio.

### GET advisor/daily-review

`{"status":"success","data":{"enabled":true,"result":{"date":"2026-01-02T00:00:00.000Z","state":"complete","completedAt":"2026-01-02T12:05:00.000Z","report":{"asOf":"2026-01-02T12:00:00.000Z","valuation":{"status":"incomplete","currency":"BRL","knownSubtotal":"15.00","missingCount":1}}}}}`

routes/advisor.routes.ts:10–21, services/portfolioHarness/{store.ts:81–94,runner.ts:6–14,valuation.ts:8–10}, jobs/portfolioReviewJob.ts:23–35. enabled booleano. result nulo se desativado ou sem execução. date é dia civil, completedAt é instante opcional e report pode ser nulo. state textual pending, running, failed ou complete. asOf é instante UTC. Exibir asOf e completedAt com data e hora em America/Sao_Paulo, preservando o dia civil de date. valuation usa currency do usuário e decimais textuais. complete exige total, incomplete exige knownSubtotal e missingCount inteiro. Execução concluída pode ter cobertura parcial. Não substituir cotação ausente pelo custo.

## Falhas e fronteiras Swift

middleware/errorHandler.ts:17–50,70–116 e index.ts:46–53. Tratar HTTP antes de decodificar. Validação 400 pode incluir errors com field e message. Exemplo de 401 `{"status":"error","message":"Invalid credentials"}`. Distinguir recusa no login, sessão expirada, 403, rota ausente, 429 (chave error), falha de servidor e indisponibilidade de rede. Não exibir detalhes internos.

Contratos propostos para A03–A06, alinhados a Dinheiro/Core. Usar tipos internos e operações puras fora do MainActor. Confinar sessão ao actor API e atualizar telas no MainActor.

- `struct Money: Decodable, Sendable` com `let value: Decimal`, `init(from decoder: Decoder) throws` e `func formatted(_ currency: String) -> String` em pt-BR. Aceitar número ou texto decimal estrito. Migrar os usos sem moeda antes de retirar o padrão legado BRL. FlowPoint ainda usa Double no rascunho.
- `CivilDate.display(_ raw: String) -> String?` e `CivilDate.monthKey(_ raw: String) -> String?` estáticos para YYYY-MM-DD e meia-noite UTC serializada. Saídas dd/MM/yyyy e YYYY-MM. Não usar para instantes.
- `ServerAddress.validate(_ raw: String) throws -> URL` estático. HTTP apenas em loopback Debug. Recusar usuário, senha, query e fragmento.
- `actor API` com `init(address: String, configuration: URLSessionConfiguration = .ephemeral) throws`, `func login(email: String, password: String) async throws`, `func get<T: Decodable & Sendable>(_ path: String, page: Int? = nil) async throws -> T` e `func logout() async`. Extrair data de Envelope para Dashboard, CashFlow, Accounts, Transactions, Portfolio e Review. Validar status na implementação.

## Atualização de 12/12/2026 — exibição em BRL ou USD

Esta seção substitui as limitações de moeda do painel e do fluxo descritas no levantamento inicial para o cliente atualizado. **Antes da nova API**, executar as migrações Prisma, inclusive `20261212000000_acquisition_currency`, e gerar o cliente do schema atualizado. Embora o campo aceite nulo, a coluna precisa existir. Atualizar o app depois da API. Nada foi aplicado em produção.

- `GET /api/analytics/ptax` retorna `{rate,date}` no envelope autenticado. A taxa é o valor de venda de um USD em BRL, em texto decimal. A data civil segue São Paulo. Fonte [Banco Central do Brasil, dólar comercial](https://dadosabertos.bcb.gov.br/pt_BR/dataset/dolar-americano-usd-todos-os-boletins-diarios). O servidor consulta somente datas públicas e compartilha a resposta por até 15 minutos. Rejeitar datas futuras, mais de sete dias corridos e taxas não positivas. Em caso de falha, exibir valores originais e omitir totais que dependem de conversão.
- `GET /api/analytics/currency-dashboard` entrega today, month, netWorth, income e expenses. Cada montante é um par de decimais em texto, como `{"BRL":"100.00","USD":"20.00"}`, ou nulo se faltar identificação. O patrimônio segue as contas ativas, com cartões e empréstimos como passivos. O saldo do mês é a diferença entre receitas e despesas convertidas, antes do arredondamento visual.
- `GET /api/analytics/currency-flow` entrega months com seis meses até hoje, cada um com month, income e expenses. As duas rotas usam data civil, incluem pendências conforme as análises existentes e excluem transferências. O app não usa os totais nominais das rotas de análise antigas.
- A preferência local de exibição não modifica a conta. Uma mesma PTAX é aplicada a todo o histórico para comparação visual. A conversão não representa cotação de execução nem custo fiscal histórico. Uma conta com saldo, lançamentos, transferências, posições ou recorrências não pode mudar de moeda por PATCH (409). O histórico anterior à proteção pressupõe que a moeda registrada na conta esteja correta.
- Em investments, o cliente usa o custo individual com `acquisitionCurrency` explícita (BRL ou USD). Registros antigos sem moeda não recebem valor presumido. Um único custo sem moeda impede a consolidação da carteira. M1 mantém data de corte e cobertura, convertendo só o valor apresentado. O Mac não faz inferência.

## PTAX histórica de venda · 13/12/2026

As rotas autenticadas `GET /api/analytics/ptax/:inicio` e `GET /api/analytics/ptax/:inicio/:fim` recebem datas civis ISO de 01/07/1994 até hoje em São Paulo. A janela inclui os extremos e admite até 31 dias. Sem fim, consultar um dia. Períodos inválidos retornam 400, sessão ausente 401 e falha de consulta ou de formato no BCB 503. A rota sem datas continua atendendo à conversão atual.

O objeto data contém start, end, observations em ordem crescente e previous separado, nulo se não houver publicação nos sete dias anteriores. Cada ponto contém date e rate, venda em reais por dólar em texto decimal. A fonte histórica é CotacaoMoedaPeriodo do BCB para USD. Só aceitar tipoBoletim igual a Fechamento. Excluir abertura, intermediários e fechamento interbancário. O cache em memória compartilha até 128 intervalos públicos por 15 minutos. Não enviar credenciais nem dados da carteira ao BCB.

Uma lista vazia não classifica o dia como feriado. No Mac, abrir o calendário ao lado da cotação. Se faltar o dia solicitado, identificar a data anterior quando disponível, sem alterar os totais da tela. Uma confirmação do calendário de publicações ainda é necessária para preencher lacunas em cálculos históricos.
