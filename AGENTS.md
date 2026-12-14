# Guia de trabalho para agentes

Este arquivo se aplica ao monorepo Dinheiro. Use o [README](README.md) para preparar o ambiente e o [PRD 2.0](docs/apple/PRD-2.0.md) para conferir o escopo e os critérios de aceite. Responda em português do Brasil, salvo orientação diferente do usuário.

## Antes de editar

1. Confira `git status -sb`, `git worktree list` e a base do PR. Preserve alterações alheias, arquivos locais, instalações pessoais e sessões abertas.
2. Localize o fluxo no código e o roteiro em [registros](docs/apple/registros). Para cartões da fila original, consulte também o [PRD Apple](docs/apple/PRD.md), a [fila](docs/apple/FILA.md) e as [instruções do supervisor](docs/apple/SUPERVISOR.md). Confira se o cartão ainda está pendente antes de repetir trabalho.
3. Identifique o que a mudança lê, o que grava e como cancelar. Para uma correção, reproduza o problema com dados sintéticos e acrescente um teste de regressão quando aplicável.

## Coordenação

- Quando o agente principal usar Astra, delegue pelo menos uma parte útil e delimitada a subagentes nativos disponíveis em cada tarefa de trabalho. Conversa casual e esclarecimentos dispensam delegação. Subagentes executam diretamente a própria parte.
- Escolha quantidade, modelo e esforço entre as opções disponíveis na sessão. Informe objetivo, limites, arquivos e resultado esperado. Separe as áreas de edição dos workers.
- Use apenas integrações existentes e autorizadas. Informe quando um agente solicitado estiver indisponível. Não instale outra rota de execução por conta própria. Quando convocado como consultor, Fable oferece uma opinião independente.
- O coordenador integra os diffs, reproduz as verificações e encaminha a etapa para revisão independente conforme combinado com o usuário. Diferencie observações de revisão, testes executados e resultados relatados por terceiros.

## Invariantes do produto

- **Dinheiro e câmbio.** Use aritmética decimal para cálculos monetários. Preserve a moeda da fonte e a data civil. A preferência de exibição não determina a moeda de origem. A [comparação atual](docs/apple/registros/fechamentos.md) exige PTAX de venda da data de cada fechamento. Mostre valores nativos se a conversão não for verificável.
- **Conciliação.** Separe saldos, fluxos, variação cambial e ajuste de centavos. Evite contar duas vezes transferências, pagamentos de fatura e posições já incluídas no saldo da corretora. Teste divergências por conta mesmo quando o líquido total estiver correto.
- **Importação.** Mantenha a [prévia](docs/apple/registros/importacao.md) separada da confirmação. Verifique histórico, identidade de origem, duplicidade, conflito, cancelamento e reenvio após timeout. O recibo de compra e o comprovante de importação de um lote têm funções distintas.
- **Dados e sessão.** Use exemplos fictícios até a liberação do piloto. Preserve o isolamento por titular e servidor, o bloqueio e o descarte ao sair. Nunca publique credenciais, identificadores pessoais, extratos, capturas reais ou arquivos de ambiente. Não envie documentos para modelos de IA.
- **Escopo.** Consulte a seção 6 do PRD antes de iniciar as etapas condicionadas ao piloto de seis semanas. Persistência de documentos, dados reais, produção e publicação dependem das autorizações aplicáveis.

## Como verificar

Escolha as verificações relacionadas aos arquivos alterados. Execute os comandos a partir da raiz, com as variáveis necessárias no ambiente do processo.

| Área | Verificação |
| --- | --- |
| Núcleo Swift | `swift test --package-path apps/ios` |
| App macOS | `xcodebuild -project apps/ios/Dinheiro.xcodeproj -scheme Dinheiro -destination 'platform=macOS' test` e build com `-configuration Release build` |
| API | `pnpm db:generate`, `pnpm --filter api lint`, `pnpm --filter api test`, `pnpm --filter api build` |
| Web Vite | `pnpm --filter web lint`, `pnpm --filter web test`, `pnpm --filter web build` |
| Parser de recibos | `(cd apps/ml-service && PYTHONPATH=. python3 -B app/services/test_receipt_parser.py)` |
| Documentação | Verifique links relativos, comandos, nomes de rotas, caminhos e `git diff --check` |

Para interface Apple, confira as telas alteradas com dados sintéticos, incluindo carregamento, ausência de dados, erro e cancelamento. Se o fluxo for autenticado, valide a resposta e o estado visível. Registre separadamente simulador, dispositivo físico e execução no Mac.

### Integrações da API

Use uma instância PostgreSQL descartável, isolada da base pessoal. Confira o destino de `DATABASE_URL` sem imprimir credenciais. Com o banco vazio e as variáveis de teste já configuradas, aplique as migrações existentes e habilite explicitamente as suítes de integração.

```sh
pnpm db:generate
pnpm --filter api db:migrate:prod
NODE_ENV=test \
DINHEIRO_AUTH_DISPOSABLE_DB=true \
DINHEIRO_FX_DISPOSABLE_DB=true \
DINHEIRO_IMPORT_DISPOSABLE_DB=true \
DINHEIRO_M1_DISPOSABLE_DB=true \
pnpm --filter api test
```

Essas flags habilitam testes que gravam no banco indicado. Elas não criam nem isolam o banco. A [CI](.github/workflows/ci.yml) inicia PostgreSQL, mas não aplica as migrações nem ativa essas quatro flags. Confira testes ignorados. O [seed](apps/api/prisma/seed.ts) apaga e recria categorias globais, portanto não o execute como etapa automática de validação.

## Entrega

Revise `git diff --cached` e `git diff --cached --check`. Inclua somente arquivos da tarefa. Informe branch, commit, destino do push, PR e verificações efetivamente concluídas. Diferencie o que foi integrado na `main`, instalado no Mac e implantado no servidor.
