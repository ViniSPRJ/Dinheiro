# Dinheiro

O Dinheiro reúne contas, despesas, dívidas e investimentos em BRL e USD. O foco atual é o app nativo para macOS. A API e o cliente web compartilham o mesmo modelo financeiro.

## O que experimentar no Mac

| Fluxo | O que conferir |
| --- | --- |
| [Importar extratos](docs/apple/registros/importacao.md) | Revise CSV, OFX XML ou XLSX antes de confirmar. Confira linhas novas, duplicadas e conflitantes. A confirmação de um lote válido grava lançamentos na conta de teste. |
| [Conferir um recibo](docs/apple/registros/recibos/Digitalizado.pdf) | Abra o PDF de exemplo em **Importação**, escolha **Recibo** e depois **Conferir com histórico de exemplo**. Selecione a conta fictícia e compare a compra de R$ 35,50 com o original. Fechar a prévia descarta a conferência. |
| [Revisar o IRPF fictício](docs/apple/registros/irpf.md) | Em Carteira, abra **IRPF de exemplo**. Revise os itens e escolha **Conferir patrimônio** para comparar cada fonte e simular divergências que se anulam no saldo. |
| [Conciliar patrimônio](docs/apple/registros/conciliacao.md) | Confira saldos por conta, transferências, pagamentos, posições e dívidas. Verifique se o saldo da corretora já inclui cada posição. |
| [Explicar a variação](docs/apple/registros/fechamentos.md) | Simule uma data anterior informada manualmente. Alterne entre BRL e USD para ver o efeito dos saldos, do câmbio e do arredondamento. Sem PTAX válida para as duas datas, a comparação mantém os valores originais. |
| [Simular uma meta](docs/apple/registros/meta-viagem.md) | Em Planejamento, compare o valor mensal e o prazo da viagem fictícia. Alterne entre gráfico e tabela e feche sem salvar. |

Use dados sintéticos. O [PRD 2.0](docs/apple/PRD-2.0.md) descreve também o trabalho pendente, incluindo fechamentos históricos verificáveis, painel semanal, metas e alertas. O piloto com dados reais depende de autorização específica e dos critérios de homologação. O [MCP de demonstração](apps/mcp-demo/README.md) só retorna um exemplo fictício.

## Abrir o projeto Apple

O projeto usa SwiftUI e tem como destinos mínimos macOS 14 e iOS 17. No Mac, abra o projeto com o Xcode completo, escolha o esquema **Dinheiro**, selecione **My Mac** e execute com **⌘R**.

```sh
open apps/ios/Dinheiro.xcodeproj
```

Para a sessão autenticada, use a URL da API terminada em `/api` e uma conta de teste. Em Debug, o cliente aceita HTTP local, por exemplo `http://127.0.0.1:3000/api`. Em Release, use HTTPS. A entrada automática do ambiente pessoal é uma configuração separada e não acompanha este checkout.

## Executar API e web

Use Node.js 20.6 ou superior com suporte a `--env-file`, pnpm 8.15.0 e uma instância de desenvolvimento do PostgreSQL. O [Compose](docker-compose.yml) usa PostgreSQL 15 na porta 5433 do host e Redis 7 na 6379. Se usar Compose, confira os endereços publicados antes de iniciar os serviços. O arquivo não restringe essas portas ao loopback.

```sh
git clone https://github.com/ViniSPRJ/Dinheiro.git
cd Dinheiro
pnpm install --frozen-lockfile
test -e apps/api/.env || cp apps/api/.env.example apps/api/.env
```

Edite `apps/api/.env` localmente. Ajuste `DATABASE_URL` para o banco de desenvolvimento e gere valores independentes para `JWT_SECRET` e `JWT_REFRESH_SECRET`, com pelo menos 32 caracteres cada. Confira `FRONTEND_URL` e, se usar Redis, `REDIS_URL`. Consulte a [configuração da API](apps/api/src/config/index.ts). Variáveis já exportadas no terminal podem prevalecer sobre o arquivo.

Com o banco disponível e o destino das migrações conferido, rode a partir da raiz em uma rede de desenvolvimento isolada. O servidor padrão pode escutar em outras interfaces de rede.

```sh
pnpm db:generate
pnpm --filter api db:migrate:prod
(cd apps/api && node --env-file=.env --import tsx src/index.ts)
```

O script `db:migrate:prod` executa `prisma migrate deploy` na base selecionada para aplicar as migrações existentes. Use `pnpm db:migrate` para desenvolver uma nova migração.

Em outro terminal, na raiz do projeto, confira a API e inicie o cliente Vite.

```sh
curl -fsS http://127.0.0.1:3000/health
pnpm --filter web dev
```

Abra [localhost:5173](http://localhost:5173). O Vite encaminha `/api` para a porta 3000 por padrão. A resposta de `/health` verifica a disponibilidade do serviço. Confirme o login abrindo **Contas** com o perfil de teste.

## Mapa do repositório

| Diretório | Responsabilidade |
| --- | --- |
| [apps/ios](apps/ios) | App Apple, núcleo Swift, testes do núcleo e testes com host Apple |
| [apps/api](apps/api) | Express, TypeScript, Prisma, migrações e serviços financeiros |
| [apps/web](apps/web) | Cliente React e Vite usado no roteiro acima |
| [apps/dinheiro-web](apps/dinheiro-web) | Cliente Next.js separado |
| [apps/ml-service](apps/ml-service) | Serviço Python de aprendizado de máquina e extração de recibos |
| [apps/harness](apps/harness/README.md) | Protótipo independente para dados sintéticos. Veja também o [fluxo M1](docs/dinheiro-m1.md) |
| [docs/apple](docs/apple) | Requisitos, cartões de trabalho e roteiros de verificação |

## Verificação e contribuição

```sh
pnpm lint
pnpm --filter web test
pnpm --filter api test
pnpm build
swift test --package-path apps/ios
xcodebuild -project apps/ios/Dinheiro.xcodeproj -scheme Dinheiro -destination 'platform=macOS' test
```

A [CI](.github/workflows/ci.yml) cobre lint, testes da API e da web e build JavaScript/TypeScript. Execute os testes Apple no Mac. O Swift Package cobre apenas o núcleo. Consulte [AGENTS.md](AGENTS.md) para as integrações com banco descartável e [CLAUDE.md](CLAUDE.md) para orientações do Claude Code.

Ao abrir um PR, informe o fluxo alterado, os testes executados e as limitações que permanecem. Use exemplos fictícios nas evidências.

[Licença MIT](LICENSE)
