# Consulta local de saldos · C01–C04

O piloto em Contas começa desligado. Cada janela autenticada pode optar por manter apenas as somas das contas ativas por moeda original BRL e USD. Não há extratos, nomes, identificadores de contas, moedas convertidas, sessão persistente ou fila de escrita. Uma lista vazia substitui a anterior.

## Limites e ciclo de vida

- O [SessionStore](../../../apps/ios/Dinheiro/SessionStore.swift) cria um escopo aleatório por login bem-sucedido. Esse identificador substitui o ID pessoal. O servidor é a URL validada completa. Nunca reutilizar a sessão anterior, inclusive para o mesmo usuário.
- [OfflineBalances](../../../apps/ios/Dinheiro/Storage/OfflineBalances.swift) cria um diretório temporário dedicado e uma chave de 256 bits em memória ao ativar. [SnapshotStore](../../../apps/ios/Dinheiro/Storage/SnapshotStore.swift) usa SwiftData local sem CloudKit e exclui a pasta de backup. O índice HMAC usa chave derivada. O conteúdo AES-GCM autentica o escopo e protege versão, instante, validade e saldos. A versão inicial é 1. Versão desconhecida, arquivo adulterado, chave ausente ou relógio regressivo impedem recuperar a cópia. Não migrar dados em claro. Na incompatibilidade, descartar e buscar novamente.
- A [política](../../../apps/ios/Dinheiro/Core/CachePolicy.swift) propõe 24 horas como teto do piloto. No limite exato o dado vence. A rede tem prioridade. Uma indisponibilidade em Contas permite mostrar as somas com data e aviso offline. Tentar novamente recarrega e substitui a cópia. O bloqueio impede ler. Desbloquear exige revalidação. Sair, expirar ou desativar descarta a chave e tenta excluir os arquivos.
- Encerrar o processo perde a chave. Mesmo se a remoção falhar, os arquivos residuais ficam cifrados. Reabrir o app exige novo login. A retomada offline após reinício depende de decisão separada sobre retenção e chaves. O piloto não protege contra um processo já comprometido com acesso à memória.

## Evidência

[Testes do armazenamento](../../../apps/ios/AppleTests/SnapshotTests.swift) cobrem reabertura com a mesma chave, escopo, corrupção, bloqueio, expiração e saída. [Testes da política](../../../apps/ios/Tests/CachePolicyTests.swift) verificam o relógio e a separação. Para implantação faltam validar ciclo físico de arquivo bloqueado, migração entre versões reais e destruição após encerramento abrupto. Não há autorização de persistência permanente.
