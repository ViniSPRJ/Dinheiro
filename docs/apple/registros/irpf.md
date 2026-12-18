# Revisão do IRPF 2026 no Mac

Abra **Carteira** e escolha **IRPF de exemplo** na barra de ferramentas, no ícone de documento com lupa. A prévia usa uma declaração fictícia com data-base de 31/12/2025. Os valores de 2024 e 2025 são históricos. Cada avaliação de 17/12/2026 tem uma fonte fictícia independente.

O primeiro painel mostra quanto os itens novos acrescentariam ou retirariam do patrimônio. A posição já contabilizada fica fora dessa soma. A prévia não consulta a carteira real, não abre arquivos e não envia nem grava a declaração.

## Roteiro de conferência

| Ação | Resultado esperado |
|---|---|
| Abrir a revisão | Três decisões pendentes e cobertura de dívidas sem confirmação. Subtotal de R$ 0,00. |
| Vincular o Fundo Horizonte à posição existente | A avaliação de R$ 3.000,00 não aumenta o subtotal. |
| Marcar Bicicleta Aurora e Empréstimo Solar como novos | Subtotal de −R$ 300,00. Faltam a avaliação da bicicleta e a confirmação das dívidas. |
| Usar a avaliação da bicicleta | A estimativa de R$ 1.000,00 substitui a pendência. O valor declarado de R$ 1.200,00 permanece visível. Subtotal de R$ 700,00. |
| Confirmar a cobertura das dívidas | Total dos itens novos de R$ 700,00. Retirar uma avaliação de um item novo ou desfazer uma decisão volta a suspender o total. |
| Reimportar o exemplo | Uma versão, três itens e as escolhas anteriores preservadas. |
| Comparar a retificação | Câmera Boreal incluída por R$ 900,00, bicicleta removida e declaração do fundo alterada de R$ 2.500,00 para R$ 2.650,00. O aviso pede revisão da comparabilidade dos fechamentos. |
| Voltar à revisão | Os valores originais e as decisões permanecem intactos. |
| Fechar e abrir novamente | As três decisões voltam a ficar pendentes, a bicicleta volta a ficar sem preço e a cobertura volta a ficar desmarcada. |

## Limites

A máscara do CPF não identifica unicamente um titular real. O exemplo é local, com três itens fixos em BRL. A comparação não aplica a retificação. A revisão não constitui declaração fiscal nem autoriza uso de dados reais, persistência ou piloto. Consulte os [critérios de continuidade](../PRD-2.0.md#6-validação-e-decisão-de-continuidade).

## Verificação no Mac em 17/12/2026

A partir da base `aa805ae`, passaram 576 testes SwiftPM e 652 testes Xcode no Mac arm64, incluindo cinco casos novos de prévia. A compilação Release arm64 terminou sem assinatura.

No ensaio AppKit com a tela real isolada, as ações por acessibilidade reproduziram a tabela. O subtotal passou de zero a −R$ 300,00 e depois R$ 700,00. O total apareceu após confirmar as dívidas. Retirar a avaliação da bicicleta suspendeu o total e restaurá-la recuperou os R$ 700,00. A árvore de acessibilidade e a imagem coincidiram antes e depois da comparação, assim como na abertura e na reabertura.

Outro ensaio usou a navegação do app com sessão e respostas simuladas em memória. A abertura por **Carteira → IRPF de exemplo** funcionou mesmo com falha simulada das consultas de carteira. A folha foi redimensionada para 700 × 460 e 860 × 720 pontos. O conteúdo rolável mantém os comandos de fechamento acessíveis. **⇧⌘T** alternou entre comparação e revisão. **Esc** fechou a folha.

A verificação cobriu os rótulos e as ações de acessibilidade. Não houve escuta do VoiceOver, conexão com serviço real ou teste em dispositivo móvel. O aceite geral do piloto continua pendente.

## Conferência patrimonial no Mac

A revisão do PR #35 entrou na Carteira em `5a5df25`. **Conferir patrimônio** (⇧⌘P) abre a composição do patrimônio do exemplo. O mesmo atalho volta à revisão.

| Fonte em 17/12/2026 | Valor observado após a revisão | Referência fictícia |
|---|---:|---:|
| Fundo Horizonte na corretora | R$ 3.000,00 | R$ 3.000,00 |
| Bicicleta Aurora pela estimativa de revenda | R$ 1.000,00 | R$ 1.000,00 |
| Empréstimo Solar pelo saldo devedor | −R$ 300,00 | −R$ 300,00 |

Os **R$ 700,00 de itens novos** correspondem à bicicleta menos a dívida. Os **R$ 3.700,00 de patrimônio líquido** incluem também a posição de R$ 3.000,00 já existente. O fundo entra uma única vez, pelo saldo da corretora. Seu valor fiscal de R$ 2.500,00 não substitui uma cotação ausente.

A referência é fixa e independente das avaliações. Só valem valores em BRL de 17/12/2026. Uma data diferente ou moeda inválida deixa a linha sem valor observado e mantém as demais disponíveis. Essa regra vale apenas para os exemplos. A política de validade de cada fonte real ainda depende de definição.

### Roteiro de conferência patrimonial

| Ação | Resultado esperado |
|---|---|
| Abrir a conferência antes de decidir | Subtotal conhecido de R$ 3.000,00. Vínculo pendente no fundo e simulação desabilitada. |
| Vincular o fundo e marcar bicicleta e dívida como novas | A bicicleta ainda não tem preço. Restam R$ 2.700,00 conhecidos. |
| Usar a avaliação da bicicleta | Subtotal de R$ 3.700,00. Falta confirmar a cobertura das dívidas. |
| Confirmar a cobertura | Patrimônio líquido de R$ 3.700,00 e três diferenças iguais a zero. |
| Ativar **Simular R$ 10 a mais na carteira e no saldo devedor** | Fundo de R$ 3.010,00 e dívida de −R$ 310,00. As diferenças de +R$ 10,00 e −R$ 10,00 mantêm o subtotal em R$ 3.700,00 e impedem a conciliação. |
| Desativar a simulação ou voltar à revisão e abrir a conferência novamente | Os valores originais voltam e o patrimônio líquido reaparece. |
| Retirar a avaliação do fundo | Restam R$ 700,00 conhecidos. Restaurar a avaliação recompõe os R$ 3.700,00. |
| Desfazer o vínculo com o fundo | A posição continua na carteira. O subtotal fica em R$ 3.700,00 até a confirmação do vínculo. |
| Reimportar ou comparar a retificação após concluir a revisão | O resultado original permanece inalterado. |
| Fechar durante a simulação e abrir novamente | A revisão volta ao estado inicial, sem decisões nem divergências simuladas. |

### Resultados no Mac em 18/12/2026

Sobre a base `5a5df25`, passaram 584 testes SwiftPM e 660 no Xcode para Mac arm64, incluindo oito testes da conferência patrimonial. A compilação Release arm64 terminou sem assinatura. Os testes do núcleo cobriram moeda ausente e USD, datas divergentes da avaliação e da posição, além de uma diferença fora do intervalo de centavos representável.

No ensaio AppKit com a folha real isolada, os valores e bloqueios da tabela foram reproduzidos. A simulação sinalizou as duas fontes e suprimiu o patrimônio líquido. Retirar e restaurar o preço da bicicleta, desfazer e refazer sua decisão, reimportar e voltar da retificação preservaram o comportamento da revisão. Ao voltar da simulação, a conferência normal reapareceu. Fechar e reabrir descartou as escolhas. Foram conferidos os rótulos e as ações de acessibilidade em 700 × 460 e 860 × 720 pontos.

Em outro ensaio com transporte e sessão simulados, a entrada por Carteira, o atalho ⇧⌘P e Esc funcionaram. Bloquear ou encerrar a sessão com a conferência aberta fechou a folha. Não houve escuta do VoiceOver, teste em aparelho móvel, autenticação real ou acesso a documentos do titular. O teste de carteira e dívida complementa o cenário de caixa e dívida do PRD. O aceite integral do piloto segue pendente.
