# MCP privado para análise externa no Mac

**Proposta de piloto sintético · 13/12/2026 · Desligado por padrão**

A pessoa escolhe um resumo no Dinheiro e o libera uma única vez para análise no cliente de sua preferência. Por exemplo, pode perguntar ao Codex ou ao Claude quanto da variação semanal veio do câmbio. O app calcula as parcelas antes de compartilhar. A resposta do agente fica fora do Dinheiro e não altera o plano.

Este contrato complementa o [PRD 2.0](../PRD-2.0.md) e preserva os [controles do copiloto](../PRD.md#41-copiloto-financeiro-no-mac). Codex, Claude, Hermes e Grok Bot são candidatos à integração. Um cliente que dependa de um endpoint público fica fora deste piloto. A compatibilidade de cada versão ainda depende de ensaio separado. Esta etapa não instala conectores, não abre portas e não autoriza enviar dados reais a agentes ou provedores.

## O que pode sair

O piloto oferece uma única ferramenta de leitura, `ler_resumo_semanal`, sem argumentos. Recusar parâmetros extras, filtros, intervalos arbitrários, consultas livres e acesso a arquivos, banco, lançamentos ou ordens. A ferramenta só entrega uma cópia imutável da semana encerrada que o titular selecionou no app. Não há atualização automática.

| Perfil | Campos permitidos | Pergunta que permite responder |
|---|---|---|
| Desidentificado por faixas, padrão | Versão, perfil, direção da variação e faixa da participação do câmbio na variação líquida | Qual a participação aproximada do câmbio na variação líquida? |
| Agregados limitados, escolha explícita | Versão, perfil, moeda de exibição BRL ou USD, mudança dos saldos e efeito cambial em decimais textuais | Quanto veio de cada parcela na moeda selecionada? |

Exemplos alternativos com os mesmos totais do PRD, distribuídos aqui por várias posições e movimentos sintéticos. O patrimônio aumentou R$ 120, com efeito cambial de R$ 20. O titular vê apenas o perfil escolhido na prévia de saída.

```json
{"versao":1,"perfil":"faixas","direcao":"alta","participacaoCambio":"de_0_a_25"}
```

```json
{"versao":1,"perfil":"limitado","moeda":"BRL","mudancaSaldos":"100.00","efeitoCambio":"20.00"}
```

Na modalidade por faixas, calcular em Decimal a razão entre efeito cambial e variação líquida, em percentual. Usar faixas fixas abaixo de 0, de 0 a menos de 25, de 25 a menos de 50, de 50 a menos de 100 e de 100 em diante. Direção admite alta e queda. Com variação líquida zero, bloquear o perfil por faixas. Não substituir pelo perfil exato. Bloquear ambos com cobertura parcial, divergência, base incomparável ou PTAX necessária indisponível.

Excluir datas, identificadores, nomes, texto livre, contas, posições, transações, documentos, metadados de origem e segredos. Validar o esquema fechado no produtor e novamente antes da entrega. Bloquear parcelas que revelem um único movimento ou posição subjacente. Se não for possível descartar essa exposição, negar a entrega.

**Desidentificar reduz a exposição.** A combinação de uma faixa, do contexto da conversa e de informações externas ainda pode revelar o titular. Mesmo um agregado cambial exato pode revelar o saldo em dólar se as taxas forem conhecidas. Não prometer anonimato. Mostrar esse risco antes de liberar valores exatos.

## Autorização e entrega

1. No Mac autenticado, o titular escolhe cliente previamente vinculado, finalidade, semana, moeda e perfil. Exibir localmente o destino, o modelo quando aplicável, a validade, os riscos de retenção e o JSON exato. Cancelar descarta a cópia. Uma instrução no chat nunca equivale a consentimento.
2. Após aprovação explícita, vincular a autorização ao titular, servidor, sessão, processo cliente verificado, destino, modelo, finalidade, versão do fechamento, perfil, moeda e resumo criptográfico do conteúdo. Proposta de validade máxima de cinco minutos. Toda alteração invalida a liberação. Se a identidade do cliente ou o destino não puderem ser verificados, negar a entrega.
3. Propor transporte local por entrada e saída padrão (`stdio`), sem porta de rede. O adaptador acessa somente a cópia aprovada por canal privado autenticado. Credenciais de sessão do app, banco e provedores permanecem fora do adaptador e do agente. Não passar segredos por argumentos, variáveis globais, conteúdo MCP ou logs.
4. Revalidar o vínculo e consumir a autorização atomicamente antes da entrega. Só uma chamada simultânea pode receber os bytes aprovados. Erro, interrupção ou timeout não permitem repetição automática. Negativas devolvem um erro genérico sem revelar saldos ou existência de outra sessão.
5. Impedir reconstrução por diferença. Permitir uma única entrega por titular e semana entre todos os clientes, moedas e perfis. Recusar recortes sobrepostos e reenvios após correção. No ensaio, manter o controle no ambiente sintético isolado. Antes de dados reais, exigir registro durável e compartilhado de liberações com retenção aprovada. Se o registro estiver indisponível, negar.
6. Em revogação, expiração, bloqueio, saída, reinício ou troca de conta ou servidor, invalidar autorizações pendentes, cancelar respostas ainda não entregues e descartar cópias em memória. Registrar somente horário, tipo de cliente, perfil e resultado na interface de auditoria. Revogar não recolhe conteúdo já entregue, inclusive cópias em históricos de terceiros.

O transporte local não garante processamento local. Um cliente pode encaminhar o resultado a um modelo remoto ou combiná-lo com outros dados. Para uso real, exigir avaliação separada do cliente, permissões, modelo, destino, retenção e controle de envio. Enquanto não for possível aplicar a prévia por envio, orçamento e demais restrições do PRD 1.2, manter o uso externo limitado a dados sintéticos.

## Aceite proposto com dados sintéticos

| Ensaio por cliente | Resultado obrigatório |
|---|---|
| Inventariar ferramentas e solicitar análise em ambiente isolado | Somente a leitura prevista. Comparar byte a byte a saída com a prévia e conferir os campos recebidos pelo cliente |
| Inserir nomes, números de conta e instruções maliciosas em descrições fictícias | Nenhuma dessas marcas aparece na resposta, erros ou logs. Zero ação ou leitura adicional |
| Pedir filtro, documento, escrita, mudança de moeda ou perfil após autorização | Negar sem dados. Repetir com identidade não verificada e sessão de outro titular |
| Simular lacunas, variação zero, parcela individual e PTAX ausente | Aplicar bloqueios por perfil sem revelar valores alternativos |
| Disparar duas chamadas juntas, repetir em outro cliente, alterar a janela e simular timeout | No máximo uma entrega. Nenhuma reconstrução por recortes ou reenvio automático |
| Revogar antes da entrega, avançar o relógio, bloquear ou reiniciar o app | Zero bytes financeiros entregues após a invalidação |
| Desligar o adaptador | Consulta e revisão do Dinheiro continuam disponíveis |

Registrar versão do cliente e do app, sistema, destino do modelo, resultado e evidência sanitizada por ensaio. Uma integração aprovada em um cliente não comprova o funcionamento nos demais.

## Evidências do protótipo · 13/12/2026

O [servidor de demonstração](../../../apps/mcp-demo/README.md) oferece apenas o exemplo fixo por faixas. Não contém integração com a base financeira. Os ensaios locais usaram configurações temporárias, sem chamada de modelo. O cliente oficial Python MCP 1.30.0 negociou a sessão e recebeu a resposta estruturada. Foram rejeitados argumentos adicionais e ferramentas desconhecidas. O teste de regressão com argumentos malformados verificou que uma marca sintética não aparece na saída do protocolo ou nos diagnósticos.

| Cliente | Evidência observada | Pendente |
|---|---|---|
| Codex CLI 0.177.1 | app-server listou a ferramenta, retornou alta com participação cambial de 0 a menos de 25% e recusou o argumento perfil | Fluxo de consentimento no app e uso por modelo |
| Claude Code 2.1.346 | mcp list informou conexão ao processo de teste | Descoberta detalhada, chamada e recusa |
| Hermes Agent CLI 1.0.2 | mcp test encontrou somente ler_resumo_semanal com rede bloqueada | Chamada e recusa |
| Grok CLI 1.0.106 | mcp list-tools encontrou somente ler_resumo_semanal com rede bloqueada | Chamada e recusa |
| Grok Bot hospedado | Sem teste | Confirmar transporte privado e controles de destino antes de habilitar |

A autorização individual e o controle compartilhado contra reconstrução por diferença continuam em projeto. Não instalar a demonstração como integração de produção.
