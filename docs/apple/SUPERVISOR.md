# Operação no T3 Code

## Prompt inicial para colar no Codex

```text
Você supervisiona a versão Apple do Dinheiro. Leia docs/apple/PRD.md,
docs/apple/SUPERVISOR.md e docs/apple/fila.json. Comece somente por A00.
Faça inventário de leitura e apresente o resultado antes de alterar o app.
Não descarte o rascunho local. Informe o que existe neste checkout, conflitos,
decisões pendentes e o próximo cartão elegível. Quando eu liberar A e B,
conduza a fila até B12. Execute pessoalmente cartões Codex. Para cada cartão
Modelo local, entregue um prompt completo e curto para uma sessão do T3 Code.
Se houver integração disponível e autorizada, use-a e registre o identificador
da sessão. Caso contrário, mostre o prompt para transferência manual e aguarde
o retorno desse cartão. Não simule delegação. Revise o diff e reproduza testes
antes de aprovar. Não avance para C–G, produção ou publicação sem minha decisão.
```

## Quem decide

- O responsável pelo produto libera lotes e decisões de negócio. A fila começa pausada.
- O Codex mantém o registro, define assinaturas, resolve conflitos, revisa código e integra. Os cartões com esse executor ficam fora da distribuição local por envolverem arquitetura, segurança, coordenação ou homologação.
- Um modelo local recebe uma tarefa por conversa. Para escolher o modelo, avalie A08 com prévias e A04 com testes de datas. Meça correções necessárias, respeito aos arquivos e testes aprovados. Prefira o modelo com melhor resultado na mesma categoria. Sem pressupor provedor ou tamanho de contexto.

## Sequenciamento

1. A00 verifica a revisão real. A referência 75d34c1 tinha seis arquivos Swift e conteúdo demonstrativo. Na preparação deste PRD existiam também alterações locais, inclusive Core/API.swift, Core/Models.swift, Views/FinanceViews.swift e Package.swift. Uma pasta .xcodeproj vazia não comprova projeto válido. Não assumir que esses arquivos estão na máquina de destino.
2. Antes de A02, decidir quais componentes entram na base. Preservar o rascunho original. Se houver colisões como Money, FlowPoint ou LoginView, o Codex cria um cartão de preparação separado com caminhos exatos, preserva o comportamento e verifica a compilação antes de delegar. Não deixar duas definições no alvo.
3. A01 e A02 são do Codex. Com ambas aprovadas, sugerimos distribuir A03, A04, A05 e A08. Comece com uma sessão por vez se houver um único checkout. Só use concorrência com cópias isoladas, contratos estáveis e arquivos disjuntos. Se um cartão ler arquivo sendo alterado, serialize mesmo com listas de escrita diferentes.
4. Feche A11 e as consultas B01–B10 antes de B11. B12 encerra o primeiro lote. C–G precisam de escolha explícita do lote. E05 depende de D07. A ordem entre lotes sem dependência pode mudar.
5. Em fila.json mantenha activePhase e o estado de cada cartão. Use pendente, em_execucao, em_revisao, bloqueada ou aprovada. Acrescente baseSHA, sessão, tentativa, evidência e motivo quando aplicáveis. FILA.md é o índice estático. O JSON é um registro de trabalho e não pressupõe importador nativo do T3 Code.

## Como montar a mensagem local

Entregue somente o cartão e o contexto indispensável. Resolva os nomes abreviados antes de enviar. Os arquivos Swift ficam em apps/ios/Dinheiro, os controladores em apps/api/src/controllers, as rotas em apps/api/src/routes, o schema em apps/api/prisma/schema.prisma e a referência de M1 em apps/web/src/components/features/DailyPortfolioReviewCard.tsx. Registros planejados em docs/apple/registros são gerados pelos cartões anteriores.

```text
Execute apenas {ID} sobre {SHA}. Dependências aprovadas: {IDs}.
Incluo abaixo o cartão completo e os trechos que você pode consultar.
{conteúdo do cartão}
{assinatura Swift exata, visibilidade, isolamento e chamadas esperadas}
{JSON sintético mínimo ou estados de prévia e resultado esperado}
{comando autorizado para esta máquina}
Primeiro confira se esses dados bastam. Se bastarem, implemente e verifique.
Caso contrário, responda BLOQUEADA com a informação que falta. Pare ao entregar.
```

Substitua todos os campos. Para um DTO, forneça somente a rota correspondente, os tipos compartilhados e dois exemplos. Para uma tela, forneça o inicializador esperado, o protocolo ou closure e os estados. Se o contexto crescer demais, divida por comportamento antes de enviar. Testes acompanham o comportamento. Não peça ao modelo que leia o monorepo inteiro.

**Exemplo para A04**, sujeito à assinatura decidida em A01

```text
Implemente A04 somente em apps/ios/Dinheiro/Core/CivilDate.swift e
apps/ios/Tests/CivilDateTests.swift. Use Foundation e XCTest.
Contrato proposto: enum CivilDate com static func display(_ raw: String) -> String?
e static func monthKey(_ raw: String) -> String?. Aceite YYYY-MM-DD válido e
a serialização Prisma YYYY-MM-DDT00:00:00.000Z para data civil.
Para 2024-02-29T00:00:00.000Z espere 29/02/2024 e 2024-02.
Para 2025-02-29 e texto inválido espere nil. Teste também dezembro/janeiro.
Não altere o fuso do processo, não use a função para instantes M1.
Execute swift test --package-path apps/ios. Sem rede, dependências novas,
alterações em outros arquivos ou commit. Retorne arquivos, testes e pendências.
```

## Revisão do Codex

- Comparar com o estado inicial usando git status --short, git diff --stat, git diff --check e inspeção do diff completo, incluindo staged e arquivos novos que git diff não mostra. Separar mudanças preexistentes. Conferir a lista de caminhos antes de integrar.
- Conferir tipos e isolamento Swift, cancelamento, privacidade, precisão, acessibilidade e estados de erro pertinentes. Recusar testes que apenas reproduzem a implementação, dados demonstrativos no caminho real e mudanças fora do contrato.
- Rodar os testes no checkout integrado. Sem execução, marcar a verificação pendente. Se falhar, devolver o mesmo ID com um caso mínimo, resultado esperado, observado e caminho autorizado. Após duas devoluções sem progresso, o Codex reduz ou assume a tarefa. Não liberar dependentes enquanto houver bloqueio.
- Registrar por cartão o SHA, destino, comando, resultado, falhas e evidência sem dados pessoais. Só o Codex marca aprovada. Alteração em contrato reabre as tarefas afetadas.

### Verificações no Mac após A02

```sh
swift test --package-path apps/ios
xcodebuild -version
xcodebuild -list -project apps/ios/Dinheiro.xcodeproj
xcodebuild -project apps/ios/Dinheiro.xcodeproj -scheme Dinheiro -showdestinations
```

Para cada destino, usar um identificador real retornado acima em DESTINO, separadamente para Mac, simulador de iPhone e simulador de iPad. O Codex configura em A02 o alvo de testes Apple que receberá as fontes de AppleTests. Executar test quando houver testes registrados. Um build de simulador não substitui validação de biometria e Keychain em aparelho.

```sh
xcodebuild -project apps/ios/Dinheiro.xcodeproj -scheme Dinheiro -destination "id=$DESTINO" build
xcodebuild -project apps/ios/Dinheiro.xcodeproj -scheme Dinheiro -destination "id=$DESTINO" test
```

A homologação B12 usa a matriz do PRD com conta descartável e respostas sintéticas. Qualquer diferença de moeda, exposição de sessão ou falha em uma plataforma bloqueia a liberação. Não abrir PR, fazer push, assinar ou publicar por efeito deste documento.
