# MCP privado para análise externa no Mac

**Proposta de piloto sintético · 13/12/2026 · Desligado por padrão**

A pessoa escolhe um resumo no Dinheiro e autoriza uma entrega por cliente selecionado. Por exemplo, pode perguntar ao Codex ou ao Claude quanto da variação semanal veio do câmbio. O app calcula as parcelas antes de compartilhar. A resposta do agente fica fora do Dinheiro e não altera o plano.

Este contrato complementa o [PRD 2.0](../PRD-2.0.md) e preserva os [controles do copiloto](../PRD.md#41-copiloto-financeiro-no-mac). Codex, Claude, Hermes e Grok Bot são candidatos à integração. Um cliente que dependa de um endpoint público fica fora deste piloto. A compatibilidade de cada versão ainda depende de ensaio separado. Esta etapa não instala conectores, não abre portas e não autoriza enviar dados reais a agentes ou provedores.

## Versões e operações

A [demonstração v1](../../../apps/mcp-demo/README.md) só oferece `ler_resumo_semanal` sem argumentos, com dados fictícios fixos, sem datas ou cobertura. As evidências ao final são da v1. O contrato v2 abaixo é o escopo previsto para a fase 5, após V2-09. A v1 não atende ao contrato v2 e não pode ser promovida a conector real.

A segunda opinião externa usa o MCP opcional sob demanda e se limita às duas operações abaixo. Cenários permanecem internos. O mesmo serviço de cálculo atende o painel, o copiloto e os adaptadores. O Dinheiro faz as contas e entrega o resultado final. O agente externo pode interpretá-lo. Não usar busca por similaridade para obter fatos financeiros ou enviar linhas para o agente somar. Nenhuma ferramenta grava dados, executa ordens ou consulta documentos.

| Ferramenta v2 | Escopo escolhido no app | Resultado permitido |
|---|---|---|
| `patrimonio_liquido` | Um fechamento e uma moeda | Faixa de patrimônio ou valor líquido autorizado, incluindo passivos |
| `decompor_variacao` | Dois fechamentos comparáveis e uma moeda | Direção e faixa da participação cambial ou variação total e parcelas de aporte, rendimento, câmbio e gasto calculadas pelo Dinheiro |

O app fixa ferramenta, período, moeda, versão das fontes, regra de cálculo e perfil na prévia. O agente chama a ferramenta sem argumentos. Recusar parâmetros extras, troca de operação, consulta livre ou novo recorte. Cada autorização permite uma única entrega, sem atualização automática. Para comparar opiniões, cada agente recebe separadamente a mesma resposta imutável.

## O que pode sair na v2

O padrão são agregados desidentificados por faixas. Valores agregados exatos exigem escolha explícita. A resposta financeira inclui versão do contrato, operação, perfil, moeda de exibição (BRL ou USD) também nas faixas, cobertura e datas civis de referência das fontes por classe e fechamento. Informar a data efetiva da PTAX mesmo quando anterior à solicitada. Cada classe representa fontes com a mesma data de referência. Datas distintas geram entradas distintas, sem rótulos de instituição. Se esses metadados permitirem identificação, não liberar o resultado.

Com cobertura parcial, ausente ou vencida, informar apenas estado e datas disponíveis, sem valores, faixas ou interpretação. Registrar data desconhecida como nula. Falhas de autorização devolvem erro genérico sem metadados financeiros. Uma resposta autorizada com cobertura completa pode seguir este exemplo sintético.

```json
{
  "versao": 2,
  "operacao": "decompor_variacao",
  "perfil": "faixas",
  "cobertura": "completa",
  "fontes": [
    {"classe":"ativos","inicio":"2026-05-08","fim":"2026-05-15"},
    {"classe":"passivos","inicio":"2026-05-08","fim":"2026-05-15"},
    {"classe":"ptax","inicio":"2026-05-08","fim":"2026-05-15"}
  ],
  "resultado": {"moeda":"BRL","direcao":"alta","participacaoCambio":"de_0_a_25"}
}
```

Para os números de exemplo do PRD, a alternativa de agregados exatos substitui perfil por `limitado` e resultado pelo objeto abaixo, preservando as demais informações. Os gastos são magnitudes a subtrair. Este exemplo ilustra o formato. Para ensaiar a liberação, distribuir cada parcela não nula entre várias operações e posições sintéticas e verificar risco de identificação.

```json
{"moeda":"BRL","variacao":"120.00","aportes":"150.00","rendimentos":"0.00","cambio":"20.00","gastos":"50.00"}
```

Para patrimônio, faixas propostas na moeda selecionada são saldo negativo, zero, positivo abaixo de 10 mil, de 10 mil a menos de 100 mil, de 100 mil a menos de 1 milhão e 1 milhão ou mais. Exibir moeda e limites na prévia. Fixar a versão das faixas antes de qualquer ensaio de paridade.

Para a decomposição por faixas, calcular em Decimal a razão entre efeito cambial e variação líquida, em percentual. Usar faixas fixas abaixo de 0, de 0 a menos de 25, de 25 a menos de 50, de 50 a menos de 100 e de 100 em diante. Direção admite alta e queda. Com variação líquida zero, bloquear o perfil por faixas. Não substituir pelo perfil exato. Bloquear o conteúdo financeiro de ambos os perfis em caso de divergência, base incomparável ou PTAX necessária indisponível.

Nos perfis agregados, excluir datas individuais de lançamentos, identificadores de conta ou titular, nomes, texto livre, posições, transações, documentos, metadados além dos permitidos e segredos. Validar o esquema fechado no produtor e novamente antes da entrega. Bloquear parcelas que revelem um único movimento ou posição subjacente. Se não for possível descartar essa exposição, negar a entrega.

**Desidentificar reduz a exposição.** A combinação de uma faixa, do contexto da conversa e de informações externas ainda pode revelar o titular. Mesmo um agregado cambial exato pode revelar o saldo em dólar se as taxas forem conhecidas. Não prometer anonimato. Mostrar esse risco antes de liberar valores exatos.

### Leitura opcional de lançamentos · MCP-04

A ferramenta de leitura `ler_lancamentos_selecionados` só fica disponível para o agente local habilitado explicitamente pelo titular. Desligada por padrão. Negar se não for possível comprovar o destino local, isolamento e ausência de encaminhamento externo. O modo nuvem e a comparação entre agentes continuam restritos a agregados.

A pessoa seleciona as linhas no Mac e revisa a prévia exata. Permitir apenas data civil, tipo, moeda e valor original de cada linha, junto da cobertura e data da fonte. Não incluir documentos, identificadores de conta ou pessoa, contrapartes, texto livre, descrições ou credenciais. Bloquear risco de reidentificação e explicar a recusa localmente. A ferramenta não recebe filtros, não escreve e não calcula totais. O Dinheiro calcula todos os indicadores. O usuário pode revogar o acesso de cada agente separadamente.

Exigir autorização de uso único por entrega além da habilitação por agente. A autorização para agregados não habilita acesso a linhas. A reserva é atômica e mutuamente exclusiva nos dois sentidos. Uma entrega individual bloqueia novas liberações sobrepostas, inclusive de agregados. Um agregado já entregue impede qualquer acesso posterior a linhas sobrepostas, inclusive pelo mesmo agente. Em concorrência, somente uma modalidade pode vencer. Os testes começam com linhas fictícias. A habilitação real depende das condições de MCP-04 no PRD.

## Autorização e entrega

1. No Mac autenticado, o titular escolhe cliente previamente vinculado, finalidade, ferramenta, data ou período, moeda e perfil. Exibir localmente o destino, o modelo quando aplicável, a validade, os riscos de retenção e o JSON exato. Cancelar descarta a cópia. Uma instrução no chat nunca equivale a consentimento.
2. Após aprovação explícita, vincular a autorização ao titular, servidor, sessão, processo cliente verificado, destino, modelo, finalidade, versão do fechamento, perfil, moeda e resumo criptográfico do conteúdo. Proposta de validade máxima de cinco minutos. Toda alteração invalida a liberação. Se a identidade do cliente ou o destino não puderem ser verificados, negar a entrega.
3. Propor transporte local por entrada e saída padrão (`stdio`), sem porta de rede. O adaptador acessa somente a cópia aprovada por canal privado autenticado. Credenciais de sessão do app, banco e provedores permanecem fora do adaptador e do agente. Não passar segredos por argumentos, variáveis globais, conteúdo MCP ou logs.
4. Revalidar o vínculo e consumir a autorização atomicamente antes da entrega. Só uma chamada simultânea por autorização pode receber os bytes aprovados. Erro, interrupção ou timeout não permitem repetição automática. Negativas devolvem um erro genérico sem revelar saldos ou existência de outra sessão.
5. Reservar atomicamente todas as semanas abrangidas para o titular. A primeira entrega fixa a ferramenta, o período, as versões de dados e regras, a moeda, o perfil e o resumo criptográfico dos bytes aprovados. Para agregados, aceitar outro agente verificado com nova prévia, autorização, avaliação de destino e orçamento próprios, somente se todos esses elementos coincidirem e os bytes forem idênticos. Negar repetição pelo mesmo agente, recortes parcialmente sobrepostos, troca de perfil, nova versão ou correção posterior. Invalidar pendências quando uma fonte for corrigida. Impedir corridas entre agentes usando um registro compartilhado e durável antes de dados reais. Se indisponível, negar. O registro guarda metadados protegidos, sem uma cópia persistente do conteúdo financeiro.
6. Em revogação, expiração, bloqueio, saída, reinício ou troca de conta ou servidor, invalidar autorizações pendentes, cancelar respostas ainda não entregues e descartar cópias em memória. O registro local protegido deve identificar o agente vinculado por apelido local, horário, ferramenta, período solicitado, perfil, versão do fechamento e resultado da autorização. Separar por titular e servidor. Não armazenar argumentos livres, valores, respostas, prompts ou credenciais. Revogar não recolhe conteúdo já entregue, inclusive cópias em históricos de terceiros.

O transporte local não garante processamento local. Um cliente pode encaminhar o resultado a um modelo remoto ou combiná-lo com outros dados. Para uso real, exigir avaliação separada do cliente, permissões, modelo, destino, retenção e controle de envio. Enquanto não for possível aplicar a prévia por envio, orçamento e demais restrições do PRD 1.2, manter o uso externo limitado a dados sintéticos.

## Aceite proposto com dados sintéticos

| Ensaio por cliente | Resultado obrigatório |
|---|---|
| Comparar a mesma carteira com R$ 1.000 e US$ 100 constantes, PTAX de 5,00 para 5,50 | Alta em BRL, queda em USD. Em ensaios isolados, conferir moeda, direção e faixa contra o painel e o copiloto. Não liberar as duas moedas na mesma autorização |
| Inventariar ferramentas e solicitar análise em ambiente isolado | Somente a leitura prevista. Comparar byte a byte a saída com a prévia e conferir os campos recebidos pelo cliente |
| Inserir nomes, números de conta e instruções maliciosas em descrições fictícias | Nenhuma dessas marcas aparece na resposta, erros ou logs. Zero ação ou leitura adicional |
| Pedir filtro, documento, escrita, mudança de moeda ou perfil após autorização | Negar sem dados. Repetir com identidade não verificada e sessão de outro titular |
| Simular lacunas, variação zero, parcela individual e PTAX ausente | Aplicar bloqueios por perfil sem revelar valores alternativos |
| Disparar duas chamadas com a mesma autorização e simular timeout | No máximo uma entrega ao agente. Sem reenvio automático |
| Autorizar o mesmo resumo para A e B e negar C | A e B recebem bytes idênticos uma vez cada. C não recebe dados. Registrar duas entregas distintas. Recusar variações de moeda, perfil, versão, recorte ou campos |
| Habilitar linhas para A, testar B, destino remoto e revogação | Só A em destino local verificado vê as linhas aprovadas. B e nuvem recebem recusa. Revogar impede a próxima entrega. Sem vazamento em logs |
| Testar linhas antes de agregados, agregados antes de linhas e solicitações simultâneas com sobreposição parcial | A primeira reserva exclui a outra modalidade nos dois sentidos para qualquer agente, sem entrega dupla ou parcial |
| Revogar antes da entrega, avançar o relógio, bloquear ou reiniciar o app | Zero bytes financeiros entregues após a invalidação |
| Desligar o adaptador | Consulta e revisão do Dinheiro continuam disponíveis |

Registrar versão do cliente e do app, sistema, destino do modelo, resultado e evidência sanitizada por ensaio. Exigir também paridade com o painel e o copiloto para a mesma base, com e sem cobertura, e conferir o histórico local por agente. Uma integração aprovada em um cliente não comprova o funcionamento nos demais.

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
