# B12 — Aceite da consulta em 12/12/2026

**Bloqueada para homologação.** A00–B11 cobrem a implementação local para macOS. A base é `49b116e7e6c091e7490be81611fe156655e074c8` em `feat/apple-native`, com alterações locais sem commit. O executável Release testado tem SHA-256 `d5a1709b370c8880aa0789cd4338ad8666e9faf48be1e43323017068dd8326fe`. Repetir as verificações para qualquer nova revisão.

## Ambiente e resultado

- macOS 27.2.1 arm64, Apple Swift 6.4.2, modo Swift 6, SDK macOS 26.5 das Command Line Tools, mínimo provisório macOS 14. O SDK padrão 27.2 não carregou SwiftUIMacros nesta instalação.
- Compilação direta dos 28 fontes do app em Debug e Release. O pacote local em `apps/ios/.build/macOS/Dinheiro.app` abriu no login e o executável confere com o binário otimizado. Sem distribuição.
- A02 — plutil e xmllint passaram. Os dois alvos do esquema correspondem aos grupos do projeto, com dez fontes em Tests e um em AppleTests. A checagem estática não comprova build pelo Xcode.
- A06/A07/B11 — 95 testes do núcleo passaram em cada configuração. Os quatro testes de AppleTests passaram em ambas em pacote temporário com Core, Security, SessionStore e FinanceRepository. Houve também verificação de tipos dos testes contra o módulo do app. Falta execução hospedada no Xcode.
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

## Reprodução a partir da raiz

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

O teste padrão precisou do caminho explícito do plugin Testing. Os comandos xcodebuild exigem Xcode completo. O diretório ativo é `/Library/Developer/CommandLineTools`. Sem destinos listados, não houve build nem test do esquema no Mac, iPhone ou iPad. Os simuladores móveis ficam fora do recorte atual.

Para concluir B12, executar build e test pelos IDs reais conforme SUPERVISOR.md, repetir a matriz nos três destinos com conta descartável e medir dez entradas e atualizações por destino, com mediana e pior caso. Essas medições ainda não foram feitas. Manter C–G pendentes até decisão explícita.
