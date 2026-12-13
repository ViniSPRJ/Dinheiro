# Dinheiro 2.0 · Revisão patrimonial e planejamento pessoal

**Proposta de produto · 13/12/2026 · Base 26dcf32 · Primeiros ensaios isolados**

Em cinco minutos no Mac, quero entender o que mudou no meu patrimônio, quanto veio do câmbio e se meu plano continua viável. Se houver uma diferença, quero chegar à fonte. Se uma meta estiver em risco, quero testar uma alternativa sem alterar meus dados.

Esta proposta complementa o [PRD 1.2](PRD.md), que continua regendo a homologação. Na [fila original](fila.json), 23 cartões estão aprovados, B12 está bloqueado e 25 candidatos C–G estão em revisão. Os identificadores V2 abaixo são propostas separadas. Não liberam escrita, migração, uso de dados reais, inferência, conexão bancária, distribuição ou produção.

## 1. A experiência semanal

A primeira pessoa atendida administra contas e investimentos em reais e dólares, tem compromissos futuros e quer decidir se precisa ajustar o plano. O piloto usa um único titular. Uma visão familiar futura exige autorização individual e regras para bens compartilhados.

1. **Definir o universo.** Selecionar as fontes, confirmar titularidade, moeda, dívidas ou ausência declarada delas, saldo reservado para uma meta, prazo e calendário de aportes. Informar renda e compromissos apenas quando necessários. Permitir pular e indicar quais respostas ficam pendentes.
2. **Abrir a semana.** Ver datas dos dois fechamentos, patrimônio líquido ou subtotal conhecido, variação explicada e pendências. Alternar entre BRL, USD e valores originais sem alterar o cadastro. Se o fechamento anterior faltar, mostrar o atual e explicar quando será possível comparar.
3. **Conferir.** Abrir uma variação, percorrer suas parcelas e chegar à conta, posição ou linha de documento. Resolver primeiro dados ausentes ou duplicados. Uma correção em prévia permanece separada dos valores oficiais.
4. **Decidir.** Ler o principal desvio confirmado, conferir a conta e comparar o plano com uma mudança de aporte ou prazo. Descartar a hipótese restaura a visão original. Uma semana sem desvio pode terminar sem ação.
5. **Revisitar.** Distinguir um alerta novo, um persistente e um resolvido. Explicar qual mudança encerrou o alerta. Uma fonte que deixou de responder suspende o diagnóstico e mantém a última data válida.

**Exemplo sintético da tela inicial**

> Seu patrimônio líquido passou de R$ 1.300 para R$ 1.420. Dos R$ 120 de aumento, R$ 100 vieram da economia da semana e R$ 20 da alta do dólar. As três fontes declaradas estão conciliadas.
>
> Para a viagem, faltam R$ 6.000 em seis aportes. Mantendo R$ 800 por mês, faltarão R$ 1.200. Compare aportar R$ 1.000 com estender o prazo em dois meses.

A meta nominal de R$ 6.400 tem R$ 400 reservados dentro da conta em reais. O exemplo considera rendimento zero. O valor reservado fica fora do dinheiro livre. A simulação compara possibilidades. A capacidade de fazer o aporte depende do fluxo disponível após obrigações.

## 2. Entregas propostas e aceite

| ID | Entrega e dependência | Prova mínima |
|---|---|---|
| V2-01 | Definir contrato de fontes e dois fechamentos por moeda, incluindo passivos | Reproduzir o exemplo com dados sintéticos, identificar cada parcela e invalidar uma fonte sem contaminar as demais. Aplicar o teste M1 parcial da seção 2.1 |
| V2-02 | Prévia de documentos e entrada manual assistida após 01, seguindo D08 | Importar duas vezes o mesmo extrato, cruzar com lançamento existente, corrigir uma linha e cancelar sem gravação |
| V2-03 | Conciliar contas, carteira, dívidas e fluxo após 01 e 02 | Parear transferência e fatura, separar juros de principal, demonstrar saldo inicial e final em cada moeda e detectar conflito |
| V2-04 | Revisão semanal no Mac após 03 | Alternar moeda, abrir a origem do câmbio e de um fluxo, corrigir falha de cotação e repetir o fechamento sem mudar resultados. Aplicar o teste M1 parcial da seção 2.1 |
| V2-05 | Uma meta e simulação de prazo ou aporte após 03 | Reproduzir a viagem, testar vencimento, saldo reservado em duplicidade e capacidade de aporte desconhecida |
| V2-06 | Um alerta de insuficiência e retorno semanal após 04 e 05 | Demonstrar alerta, adiamento, suspensão por dado incompleto e resolução após novo fechamento, sem duplicação |
| V2-07 | Piloto acompanhado após 06, B12 e liberação específica para dados e persistência | Seis fechamentos independentes conforme seção 6, com registro sanitizado por versão |

A primeira entrega técnica proposta é o contrato V2-01 com exemplos e testes de referência. O primeiro resultado utilizável reúne 01–06 no Mac com dados sintéticos. Prévia e simulação usam memória temporária. Histórico persistente, confirmação de importação e preferências sincronizadas requerem cartões próprios, com isolamento, retenção, recuperação e autorização definidos antes do piloto.

No ensaio de V2-06, fornecer os dois fechamentos e as atualizações seguintes na mesma sessão sintética, com relógio controlado. Ao reiniciar, sair ou trocar de servidor, descartar alertas, adiamentos e hipóteses temporários. Reconstruir o estado apenas a partir das entradas da nova sessão. A continuidade entre sessões depende de um cartão de persistência aprovado antes de V2-07.

### 2.1. Patrimônio e fluxo

O [contrato atual](registros/contrato.md) permite comparação visual com uma PTAX única. O [schema](../../apps/api/prisma/schema.prisma) não garante moeda explícita em NetWorthSnapshot ou Goal. A [série histórica](../../apps/api/src/controllers/analytics.controller.ts) precisa de valores verificáveis por moeda. Proibir deduzir moeda pela preferência de tela ou preencher o passado com a cotação de hoje.

- **Teste M1 parcial para V2-01 e V2-04.** Com subtotal conhecido de R$ 120 e duas posições sem preço, mostrar esse subtotal e as duas ausências. Suspender o patrimônio líquido completo, pesos, variação total e qualquer projeção, alerta ou proposta que dependa deles. Preservar as consultas independentes. Restaurar somente após revalidar a cobertura.
- Cada saldo, posição, dívida e movimento identifica titular, origem, identificador estável, valor decimal original, moeda, data civil, instante de atualização, validade e versão. Registrar também vínculo com documento, conta e eventual substituição. Comparar fechamentos no mesmo perímetro em America/Sao_Paulo, do fim de D0 ao fim de D1, excluindo D0 dos fluxos.
- Exibir fontes válidas sobre declaradas, datas e pendências. Exigir critério documentado de validade por fonte. Sem critério, tratar a fonte como pendente. Inclusão de uma conta antiga é mudança de perímetro. Separar da variação econômica e bloquear comparação até reconstruir uma base comum.
- Patrimônio líquido é a soma dos ativos menos o saldo devedor em aberto. Contar uma única vez caixa de corretora, posições e conta consolidada. Distinguir liquidez de valor de mercado. Não somar uma reserva de meta novamente. Sem confirmação de passivos, apresentar ativos conhecidos e lacuna.
- Transferência interna e compra de investimento trocam a composição. Pagamento de principal reduz caixa e dívida igualmente. Juros e tarifas são despesas. Compra no cartão gera despesa e passivo uma vez, pagamento da fatura liquida o passivo. Um par ambíguo exige conferência.
- Fluxo mensal separa realizado, previsto, recorrências, essenciais e discricionários. Mostrar renda líquida, despesas, compromissos restantes e saldo livre sem deduzir novamente uma despesa já paga. Sem dados suficientes, omitir a capacidade de aporte. Atribuir rendimentos, oscilação de mercado, impostos e custos somente com evidência. Toda diferença residual aparece como não conciliada e bloqueia conclusões dependentes.

### 2.2. Câmbio verificável

Para cada moeda de origem, usar saldo líquido inicial e final S0 e S1 e fatores de conversão F0 e F1 para a moeda escolhida. O fator da própria moeda é 1. A proposta para comparação histórica usa a PTAX de venda em BRL por USD de cada fechamento, inversa para USD. Em dia sem publicação prevista, usar a última publicação anterior identificada. Se a taxa esperada faltar, expirar ou for inválida, preservar os valores originais e suspender o consolidado.

**Variação = (S1 − S0) × F1 + S0 × (F1 − F0)**, somada entre moedas. A primeira parcela converte as mudanças dos saldos à taxa final. A segunda isola o câmbio sobre o saldo inicial. Mostrar a convenção na tela. Em conversão entre contas próprias, vincular as duas pernas e separar diferença entre taxa efetiva e referência de tarifas comprovadas. Não apresentar a variação como rentabilidade. Calcular em Decimal, arredondar ao exibir e identificar eventual ajuste de centavos.

| Fonte sintética | Início | Fim |
|---|---:|---:|
| Conta em reais | R$ 1.000 | R$ 1.100 |
| Conta em dólares | US$ 100 | US$ 100 |
| Dívida em reais | R$ 200 | R$ 200 |
| PTAX | 5,00 | 5,20 |
| Líquido em BRL | R$ 1.300 | R$ 1.420 |
| Líquido em USD | US$ 260,00 | US$ 273,08 |

O extrato contém uma entrada de R$ 150 e uma despesa de R$ 50. Em USD, a mudança dos saldos vale US$ 19,23 e o câmbio sobre os R$ 800 líquidos iniciais vale −US$ 6,15. Retirar a PTAX final deve ocultar ambos os totais finais convertidos. Nenhuma dessas taxas representa custo fiscal ou preço executável.

O primeiro incremento do [contrato de câmbio](registros/contrato.md) permite ao usuário consultar uma data no Mac. Diferenciar a cotação exata de uma publicação anterior. A consulta isolada não substitui a série de fechamentos patrimoniais de V2-01. Para integração com fechamentos, ainda faltam calendário de publicações, política de validade, persistência versionada e conciliação.

### 2.3. Documentos

Seguir a [especificação de importação](registros/importacao.md). Começar por CSV e OFX, depois XLSX, PDF textual, digitalização e fotos PNG/JPEG. A prévia mostra original ao lado da extração, página ou linha, moeda, data, sinal, confiança e motivo de rejeição. Diferenciar recibo de extrato. Um recibo pode comprovar uma compra já registrada.

Processar em ambiente privado, sem executar macros, fórmulas ou instruções do conteúdo. Limitar tamanho e páginas antes da extração. Tratar arquivo protegido, formato inválido, extração indisponível mesmo com HTTP 200, subtotal com desconto e moeda ambígua. Exigir confirmação humana de valores incertos. Conferir contagem, totais por moeda e saldos de abertura e encerramento quando disponíveis. Sem evidência suficiente, manter pendente. Descartar temporários ao cancelar ou sair. Nenhum arquivo segue para a IA.

Na etapa futura de escrita, exigir prévia final, consentimento específico, chave de idempotência por lote e consulta de estado após timeout. A repetição não pode duplicar lançamentos. Registrar o vínculo de origem e prever reversão auditável antes de liberar gravação.

### 2.4. Metas e alertas

O [cálculo atual](../../apps/api/src/controllers/goal.controller.ts) aproxima meses por blocos de 30 dias. Para V2, contar datas civis de aporte futuras até o vencimento inclusive, ajustando dia inexistente para o último dia do mês. Excluir aportes já realizados. Usar a moeda da meta e uma reserva explicitamente vinculada. Sem moeda confirmada, pedir revisão. Uma reserva não financia duas metas simultaneamente.

No cenário nominal sem rendimento, dividir a diferença positiva entre objetivo e reserva pelos aportes restantes. Arredondar para cima ao centavo e ajustar o último aporte. Meta atingida dispensa aporte. Meta vencida ou sem datas úteis mostra a lacuna e oferece rever o prazo. Estender seis para oito aportes de R$ 800 cobre R$ 6.000 com último aporte de R$ 400.

Mostrar separadamente a insuficiência do plano e a capacidade de corrigi-la. Emitir alerta financeiro apenas se a insuficiência persistir em todas as hipóteses válidas, com cobertura completa dos dados necessários. Se a faixa atravessar o objetivo, indicar incerteza. Sem premissas verificáveis para conversão futura, suspender o diagnóstico entre moedas.

Cada alerta traz regra, impacto, período, evidência, incerteza e ação possível. Priorizar pendência de dados antes do alerta dependente. Permitir investigar, simular, adiar até uma data ou dispensar, sem alterar o plano. Identificar por titular, servidor, meta e regra. Reabrir após mudança material documentada ou fim do adiamento. Resolver apenas por nova evidência. Nunca emitir ordem ou fazer transferência.

## 3. Experiência Apple e privacidade

- **Mac primeiro.** Abrir em Revisão, com período e moeda persistindo durante a navegação. A barra lateral reúne Patrimônio, Fluxo, Investimentos, Planejamento e Documentos. Alertas aparecem junto à origem. O copiloto opcional abre no contexto selecionado. Garantir navegação por teclado, VoiceOver, redimensionamento e leitura sem depender de cor. Exibir carga, vazio, falha parcial, horário da última atualização e nova tentativa.
- **iPad e iPhone.** Preservar B12 nos três destinos. Depois do piloto Mac, adaptar a revisão ao iPad com lista e detalhe em Split View e ao iPhone com resumo e acesso às evidências. Seguir o [plano de conexão privada](registros/conexao-ipad.md). Cada dispositivo autentica na API HTTPS privada, independente do Mac de uso diário, sem portas públicas ou acesso direto ao banco.
- **Sessão.** Aplicar isolamento por servidor e usuário a arquivos, alertas, simulações, cache e respostas tardias. Testar duas expirações simultâneas com uma renovação, saída offline, troca de usuário e troca de servidor. Exigir zero dados residuais na interface. Ocultar valores no alternador. Dados offline autorizados levam data e validade, sem gerar diagnóstico novo sobre dados vencidos.

## 4. Inteligência e planejamento ampliado

Evoluções condicionadas ao piloto. Cada etapa exige contrato, exemplos adversos e decisão de liberação própria.

| Frente | Resultado esperado | Limite de aceite |
|---|---|---|
| Patrimônio global e familiar | Imóveis, participações privadas, previdência, cripto e exterior com fração de propriedade, dívida, liquidez e data de avaliação | Somar uma propriedade conjunta uma vez. Revogar acesso remove a visão compartilhada. Avaliação vencida suspende o total afetado |
| Open Finance | Conectar fontes mediante consentimento por instituição, escopo e prazo | Demonstrar revogação, falha parcial e reconciliação com documento manual sem duplicar movimentos |
| Estratégia e investimentos | Registrar objetivos, horizonte, liquidez e tolerância ao risco. Confirmar alocação alvo e comparar classe, emissor, indexador, moeda, custos, impostos e referência compatível | M1 incompleto mostra subtotal e quantidade sem preço. Bloquear pesos e proposta. Separar moeda de apresentação de exposição econômica |
| Fluxo e reserva | Identificar assinaturas, despesas atípicas e meses de despesas essenciais cobertos por recursos líquidos | Explicar janela e exclusões, permitir corrigir classificação e suprimir alerta se o histórico for insuficiente |
| Cenários de vida | Comparar aposentadoria, imóvel ou amortização com o plano vigente. Variar inflação, despesas, impostos, câmbio e retorno | Começar com cenários determinísticos. Só admitir Monte Carlo após validar hipóteses, correlações, semente reproduzível e sensibilidade. Exibir intervalos e limites do modelo |
| Copiloto | Explicar uma parcela ou comparar duas hipóteses com referências aos cálculos | Reproduzir cada número sem IA e recusar explicação sem evidência. Falha do modelo preserva toda a consulta |

### Contrato de IA

Manter [regras de IA do PRD 1.2](PRD.md#41-copiloto-financeiro-no-mac) e [piloto sintético](registros/piloto-ia.md). Começar desligado. A pessoa escolhe modo, modelo e provedor. Identificar a rota de cada resposta. Cálculos, conciliação e alertas são determinísticos. O modelo recebe fatos autorizados e só produz explicações. Validar números e referências antes de exibir. Rejeitar afirmações sem suporte e preservar a explicação aritmética.

1. Local exige consentimento e destino privado validado. Testar cotação ausente, resposta inventada e indisponibilidade. Exigir detecção de todas as divergências numéricas da bateria sintética antes de avaliar a nuvem.
2. Nuvem exige autorização específica por chamada e validação no backend. Mostrar finalidade, destino, modelo, agregados exatos, custo máximo e saldo dos limites diário e mensal. Excluir texto livre, documentos, transações, posições individuais, identificadores e segredos. Alterações invalidam a autorização. Reservar custo em USD atomicamente. Sem preço ou orçamento, bloquear. Timeout não autoriza repetição nem liberação automática.
3. Híbrido começa localmente e oferece segunda opinião externa sob pedido. Mostrar divergências lado a lado. Cancelar mantém a análise local. Nenhuma falha dispara troca automática de provedor. Histórico apagável guarda somente metadados operacionais e preserva controles de gasto.

### Análise externa com MCP

O titular pode querer discutir a semana no Codex, Claude, Hermes ou Grok Bot. Um único [contrato MCP privado](registros/mcp.md) deve permitir selecionar cliente e finalidade e liberar uma cópia limitada, com prévia e autorização independentes. O padrão proposto informa direção e faixas sem valores. O modo de agregados exatos exige escolha explícita. Desidentificação não garante anonimato. O canal local não controla o destino posterior da conversa.

| Etapa | Dependência e aceite |
|---|---|
| MCP-01 · demonstração isolada | Usar só [dados fixos fictícios](../../apps/mcp-demo/README.md). Conferir descoberta, chamada e recusa de parâmetros por cliente. Distinguir CLI Grok de Grok Bot hospedado |
| MCP-02 · consentimento sintético no Mac | Após V2-04, vincular prévia ao cliente e testar revogação, expiração, concorrência e prevenção de reconstrução por diferença entre clientes |
| MCP-03 · avaliação de uso real | Após o piloto e revisão de privacidade, exigir autorização específica, prova de destino e retenção e os controles do contrato. Continuar bloqueado se algum requisito faltar |

## 5. Parecer independente e decisões editoriais

Fable 5.2 avaliou o resumo da proposta em 13/12/2026 como consultor externo. Não teve acesso aos dados do usuário nem foi encarregado de revisar o código. Pi e Claude Code levantaram separadamente as lacunas de histórico por moeda e projeção de metas. As escolhas abaixo são propostas do coordenador.

| Ponto levantado pelo Fable | Decisão proposta |
|---|---|
| Antecipar dívidas, documentos e atribuição cambial | Incorporado em 01–04. Isso permite conferir patrimônio líquido antes de confiar em um alerta |
| Adiar a nuvem até demonstrar erros detectáveis no modo local | Incorporado. Preservar as três modalidades desejadas e liberar por etapas |
| Cortar pesquisa de ativos, cenários de vida e MCP | Excluir pesquisa genérica. Após a sugestão do titular, incluir um piloto MCP privado para análise com ferramentas externas. Manter cenários ligados a decisões pessoais como evolução posterior |
| Esperar oito semanas no Mac antes do iPad | Preservar a homologação móvel que já está em andamento. Adiar apenas as novas telas de revisão até avaliar o piloto Mac |
| Comparar com planilha por seis semanas e tolerar menos de 0,5% de diferença | Adotar o ensaio e exigir também zero diferença inexplicada, inclusive abaixo de 0,5%. Não induzir uma transação para demonstrar uso |

As referências de produto foram a [plataforma Decade](https://decade.com/platform/features), o [manifesto](https://decade.com/manifesto) e a [documentação MCP](https://decade.com/docs/mcp). A proposta não depende de integração com a Decade.

## 6. Validação e decisão de continuidade

**Antes do piloto**, exigir aprovação integral dos casos V2-01 a 06, incluindo falhas, acessibilidade, isolamento de sessão e restauração após cancelamento. Registrar versão, ambiente, entradas sintéticas, resultado esperado, observado e evidência sanitizada. Revisão independente pelo Codex Sol 6.2 com esforço médio ao final de cada etapa, seguida de reprodução pelo coordenador. Preservar os [bloqueios de B12](registros/aceite-consulta.md).

**Conferir cada fonte e cada parcela da variação separadamente**, além do total por moeda. Exigir igualdade ao centavo após ajustes documentados de arredondamento. Injetar R$ 10 a mais no caixa e R$ 10 a mais na dívida. O teste precisa detectar as duas divergências e reprovar o fechamento mesmo com líquido correto.

**Durante seis semanas consecutivas**, comparar cada fechamento com uma planilha independente produzida a partir dos documentos originais, com o mesmo universo, datas e taxas. Não derivar a planilha da exportação do app. Registrar localmente, com consentimento, sem telemetria externa.

| Medida | Critério proposto |
|---|---|
| Exatidão | Seis de seis fechamentos reproduzíveis, diferença absoluta dividida pelo módulo da referência inferior a 0,5% por moeda, zero diferença sem causa. Para referência zero exigir igualdade ao centavo. Reconciliar qualquer diferença antes de avançar |
| Compreensão | Em pelo menos cinco semanas, identificar variação, principal causa e situação da meta em até cinco minutos sem ajuda |
| Utilidade | Registrar retorno espontâneo na quarta semana e ao menos uma decisão fundamentada ou simulação relevante no ciclo. Manter o plano é uma decisão válida |
| Segurança | Zero vazamento, ordem, gravação indevida ou envio externo não autorizado. Uma ocorrência interrompe o piloto |

Se a conciliação falhar, corrigir a origem e repetir o ensaio antes de ampliar escopo. Se os números fecharem e o uso não se sustentar, revisar a pergunta semanal com o titular. O piloto individual avalia utilidade pessoal e não demonstra adoção geral.

**Decisões ainda abertas** incluem fontes e política de validade por classe, homologação da convenção cambial, armazenamento e retenção de documentos, ambiente privado, consentimentos e início do piloto. Até essas decisões, limitar o desenho a exemplos sintéticos. Ficam fora do produto proposto ordens, movimentação de dinheiro, contratação de crédito e transmissão de obrigações fiscais.
