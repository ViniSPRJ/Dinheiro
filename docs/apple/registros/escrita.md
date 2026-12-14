# D01 · Escrita de lançamentos

**Proposta condicionada ao aceite de B12.** Revisão de leitura da base `21d54e1`. O rascunho fica em memória. Gravação real permanece desativada e exige decisão humana, inclusive para ensaio em ambiente descartável.

## Contrato observado

A [rota autenticada](../../../apps/api/src/routes/transaction.routes.ts) recebe `POST /api/transactions`. O [controlador](../../../apps/api/src/controllers/transaction.controller.ts) nas linhas 8–20 e 183–255 aceita tipo, valor numérico positivo, descrição de 1 a 500 caracteres e data convertida com `new Date`. A situação padrão é `CONFIRMED`. Exige origem e destino distintos para transferência. Responde com HTTP 201 e `data.transaction`.

O [schema Prisma](../../../apps/api/prisma/schema.prisma) guarda a data civil em `DATE`, quantia e saldo em `Decimal(15,2)` e moeda em `Account.currency`. A criação e a alteração dos saldos acontecem na mesma transação de banco. Receita credita, despesa debita e transferência movimenta a mesma quantia nominal entre duas contas. O método permite receita e despesa sem conta, caso em que o saldo não muda. O método também atualiza saldos com conta independentemente da situação, inclusive `PENDING`.

Antes de habilitar escrita, exigir no servidor validação de titularidade e situação das contas, categorias e etiquetas, compatibilidade de moedas, data civil estrita e precisão monetária. A criação atual usa IDs de conta sem filtro de titularidade na atualização de saldo. O campo opcional único `externalId` no schema não é recebido pelo método de criação. Não há contrato de idempotência nem de consulta por chave da operação.

## Rascunho proposto

Usar somente contas ativas do usuário e servidor atuais. Exigir descrição sem espaços nas pontas, não vazia, com até 500 unidades UTF-16 para compatibilidade com o servidor. Usar quantia decimal positiva com até duas casas, sem arredondamento silencioso, e data gregoriana válida em `AAAA-MM-DD`. Conferir que a quantia e os saldos resultantes cabem no banco. Tratar como origem a moeda da conta. O seletor BRL/USD altera só a apresentação. A PTAX de consulta não define liquidação cambial.

Exemplos sintéticos com A e B em BRL, C em USD, data 2026-12-10 e situação confirmada.

| Caso | Aceitar e mostrar na prévia | Recusar |
|---|---|---|
| Receita | Reembolso de R$ 0,01 em A, crédito de um centavo | R$ 0,00 ou sem conta |
| Despesa | Livro de US$ 12,50 em C, débito de US$ 12,50 | US$ 12,501 ou descrição de 501 caracteres |
| Transferência | Reserva de R$ 40,00 de A para B, débito e crédito de R$ 40,00 | A para A ou A para C sem contrato de câmbio |

Rejeitar também 2026-02-29, quantidade negativa, moeda desconhecida ou troca de conta após exibir a prévia. Para transferência, não preencher conta simples. Para os demais tipos, omitir as duas referências de transferência.

## Protocolo simulado e reconciliação

1. Validar o rascunho, mostrar tipo, descrição, data, contas, moeda e efeitos esperados. Cancelar antes da confirmação produz zero chamadas. Editar invalida a confirmação.
2. Confirmar cria uma operação com chave aleatória e conteúdo imutável, vinculada à sessão. Bloquear duplo toque. O simulador aceita uma operação por chave e rejeita a reutilização com conteúdo diferente. Nenhuma tarefa de simulação faz POST.
3. Sucesso exige identificador do lançamento. Conferir por ID, consultar extrato e saldos atualizados e invalidar a cópia local pertinente. Uma falha de atualização não reabre a criação. Mostrar a confirmação e oferecer nova consulta.
4. Em recusa inequívoca, preservar o rascunho para correção. Em timeout, cancelamento após envio ou resposta inválida, marcar **resultado incerto** e impedir reenvio automático. Simular aceite com resposta perdida e reconciliar pela chave antes de qualquer nova tentativa. Sem confirmação inequívoca, manter o bloqueio. Igualdade de texto, data e valor não prova identidade.
5. Ao trocar de usuário ou servidor, limpar o rascunho e descartar respostas anteriores. Não gravar fila offline. Antes de D04, exigir teste de concorrência, chave única por usuário no servidor, consulta pelo mesmo identificador e aprovação do ambiente de teste.

[Importação e conferência de duplicatas](importacao.md) seguem os mesmos limites.
