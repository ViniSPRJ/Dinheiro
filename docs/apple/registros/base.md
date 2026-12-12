# A00 — Inventário do Dinheiro para macOS

**Em revisão · 12/12/2026 · Responsável Codex**

## Base e preservação

Em `~/Projetos/Dinheiro`, a branch `feat/apple-native` avançou por fast-forward de `75d34c1` para `49b116e7e6c091e7490be81611fe156655e074c8`. Conferi HEAD e origin/main com `git rev-parse HEAD origin/main`. Antes e depois da atualização, `git status --short` mostrou apenas o arquivo não rastreado `Dinheiro-PRD-Apple.zip`. O SHA-256 permaneceu `9886e7b11b15f1aaf354387dbbcb7e7b9b74c10409821b123954470a57871551`. Preservar o ZIP fora do índice e os nove fontes Swift do protótipo.

`git diff --name-status 75d34c1 HEAD` mostra 53 arquivos de documentação em docs/apple e nove mudanças em apps/ios. A base anterior tinha seis arquivos Swift. A tabela cobre os 12 arquivos atuais de apps/ios, com caminhos Swift relativos a Dinheiro/.

| Arquivo | Mudança | Decisão |
|---|---|---|
| DinheiroApp.swift | Mantido | Reutilizar a entrada SwiftUI. Rever a imposição do tema escuro. |
| ContentView.swift | Alterado | Preservar login e navegação. Validar a janela de 780 × 540 pontos no Mac (linha 19). |
| Theme.swift | Mantido | Preservar a paleta até validar contraste e aparência do sistema. |
| Core/API.swift | Novo | Reutilizar o cliente após conferir o contrato. Testar renovação e saída simultâneas com sessão simulada (linhas 37–88). |
| Core/Models.swift | Novo | Preservar Money e FlowPoint sem duplicar tipos. Conferir Decimal, Double e o padrão BRL por rota (linhas 8–26 e 40–43). |
| Views/FinanceViews.swift | Novo | Reutilizar as quatro consultas de tela e testar estados de erro, vazio e paginação. |
| Views/CashFlowChartView.swift | Alterado | Manter o gráfico. Validar a conversão do mês antes de reutilizar os rótulos. |
| Views/MetricCard.swift | Alterado | Manter como componente de apresentação. |
| Views/BenchmarkTile.swift | Mantido | Preservar isolado. A única ocorrência de BenchmarkTile em apps/ios é a declaração na linha 3. |
| Package.swift | Novo | Manter DinheiroCore. Definir a fronteira entre módulo e app antes de incluir fontes no alvo. |
| Tests/.gitkeep | Novo | Reservar a pasta para testes com dados sintéticos. |
| .gitignore | Novo | Preservar as exclusões locais de build. |

## Evidências de leitura

Na revisão anterior, ContentView.swift:24,30–34,39 fixava saldo, fluxo e comparação. No HEAD, FinanceViews.swift:43–60,74–77,93–101,120–140 lê resumo, fluxo, contas, transações, investimentos e revisão diária da API. Não encontrei valores financeiros demonstrativos nas telas atuais. O recorte de seis pontos e a moeda padrão ainda exigem validação. A revisão diária fica restrita à consulta prevista em docs/dinheiro-m1.md. Não executei o serviço nem acessei contas.

Pi GLM 5.3 Flash revisou as telas na sessão Orca `dd34619c-84b8-4ecf-b93c-100347ae9db1`. Claude Code Haiku 5.5 revisou o pacote e núcleo em `c7659895-4cb0-409d-8594-6f06d6381c60`. Codex conferiu os fontes, as referências e a compilação. As hipóteses sobre precisão, cookie e cancelamento aguardam testes.

## Compilação reproduzida em apps/ios

Apple Swift 6.4.2, arm64, Command Line Tools em `/Library/Developer/CommandLineTools`. O manifesto Swift 5.9 declara macOS 14 e inclui apenas Dinheiro/Core no alvo de biblioteca (Package.swift:1–7). Não há projeto Xcode, workspace, esquema de app ou testes Swift rastreados.

```sh
d=$(mktemp -d /tmp/dinheiro-A00.XXXXXX)
swift build --scratch-path "$d/build"
swiftc -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk -parse-as-library -target arm64-apple-macosx14.0 $(find Dinheiro -name '*.swift') -o "$d/Dinheiro"
file "$d/Dinheiro"
swift test --scratch-path "$d/build"
```

- O núcleo compilou com aviso de diretório de frameworks ausente. Os nove fontes juntos geraram um executável Mach-O arm64 com SDK 26.5.
- SwiftPM informou `no tests found`. O alvo CoreTests está vazio.
- `xcodebuild -version` falhou por falta do Xcode completo no diretório ativo. Permanecem pendentes o build pelo esquema, o pacote .app, a execução visual e a validação de sessão.

## Próxima decisão

Após aprovação de A00 e liberação do lote, iniciar A01 pelo contrato de leitura. A02 também depende de A00 e requer decidir a inclusão dos arquivos existentes, com foco inicial no macOS. A implementação permanece pausada. Este registro é a única entrega do cartão.
