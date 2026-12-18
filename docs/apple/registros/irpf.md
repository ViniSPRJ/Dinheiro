# Revisão do IRPF 2026 no Mac

Abra **Carteira** e escolha **IRPF de exemplo** na barra de ferramentas, no ícone de documento com lupa. A prévia usa uma declaração fictícia com data-base de 31/12/2025. Os valores de 2024 e 2025 são históricos. Cada avaliação de 17/12/2026 tem uma fonte fictícia independente.

O resultado mostra apenas quanto os itens novos acrescentariam ou retirariam do patrimônio. A posição já contabilizada fica fora dessa soma. A prévia não consulta a carteira real, não abre arquivos e não envia nem grava a declaração.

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
