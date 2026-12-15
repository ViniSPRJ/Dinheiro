# V2-07 · Persistência para o piloto

Proposta pendente de aprovação. Nada aqui está autorizado ou implementado para dados reais. Até a aprovação, usar somente dados fictícios e memória temporária. Base: [PRD 2.0, seção 6](../PRD-2.0.md) e a [continuidade de V2-06](alertas.md).

## Escopo mínimo

- Gravar apenas fechamentos sanitizados por versão, metas, premissas do titular e registros de revisão concluída.
- Não gravar extratos, documentos, recibos, prompts, respostas de IA nem valores de carteira fora dos fechamentos aprovados.
- Um titular e um ambiente privado. Persistência de documentos exige autorização própria.

## Isolamento e consentimento

- Registros separados por titular e por servidor. Trocar um deles não reaproveita nada.
- No Mac, manter o registro de acompanhamento local, cifrado e sem telemetria. Qualquer sincronização exige autorização separada.
- Alertas, adiamentos e hipóteses de V2-06 continuam temporários, salvo confirmação expressa.
- Aceite explícito e datado antes da primeira gravação, com a lista do que será gravado. Revogação imediata, sem uso para treinamento de modelos.

## Retenção, recuperação e descarte

- Prazo definido pelo titular. Até essa decisão, nenhum registro persiste além da sessão.
- Ao reabrir, reconstruir o estado só com entradas gravadas. Entrada incompleta ou de versão de fonte diferente fica marcada e não sustenta conclusão.
- Escrita com confirmação. Timeout não pode duplicar registro.
- Descarte total com confirmação, removendo os registros locais do piloto. Ao sair, limpar cache e memória temporária.
- Cópias de segurança: prazo e forma de eliminação definidos antes da aprovação.

## Critérios de teste (dados fictícios)

| Cenário | Critério de passagem |
|---|---|
| Gravação sem aceite | Recusada, nada persistido |
| Troca de titular ou servidor | Nenhum registro cruza a fronteira |
| Revogação | Novas gravações param |
| Reabertura após reinício | Estado igual ao gravado, sem alertas temporários |
| Timeout na escrita | Sem duplicata na repetição |
| Descarte | Nada restante no armazenamento local nem no cache |
| Requisição sem autenticação | Negada |

## Decisões pendentes

Validade por classe de fonte, prazo de retenção, ambiente privado, texto de consentimento e início do piloto. Sem essas decisões, esta proposta não libera gravação.
