# Dinheiro M1: revisão diária autônoma da carteira

O job de snapshot existente coloca uma revisão na fila depois de gravar o snapshot, apenas com o piloto habilitado. O worker retoma revisões vencidas, até três tentativas, e o painel Investimentos lê somente o resultado do usuário autenticado. As alterações dizem respeito exclusivamente ao histórico de revisão: nenhuma ordem, movimentação, correção de lançamento ou rebalanceamento.

## Qual harness usar

Este piloto é a base do fluxo integrado do Dinheiro: agenda pelo snapshot da API, guarda o estado no PostgreSQL e entrega o resultado na aba Investimentos. `apps/harness` é um protótipo separado para testar perguntas, classificação e orçamento com dados sintéticos. Não rode seu daemon nem habilite `auto` com a API real. Ele não substitui a fila, as regras de dados e as aprovações do fluxo integrado.

Gastos, orçamento e perguntas livres podem virar novos fluxos na mesma base, com ferramentas de leitura, propostas explícitas e testes de dados faltantes. O próximo passo híbrido deve testar revisão com informação pública ou sintética antes de incluir qualquer informação do usuário. Não há compartilhamento automático de dados, execução financeira nem ativação em produção neste piloto.

## Dados e inferência

- O snapshot legado tem somente o valor total. Para o relatório, o piloto captura separadamente quantidades e cotações do cache BRL que estejam disponíveis no corte. Renda fixa, FX sem cotação compatível, posições sem quantidade ou preços com cache antigo ficam incompletos. O instante do cache é o de obtenção, não necessariamente a hora da negociação na bolsa. O pipeline aceita FX com tempos explícitos, mas o job existente não foi ligado a um feed cambial.
- O código calcula o total e as concentrações, não o modelo. Se duas amostras têm quantidades e preços locais iguais e a única diferença nas entradas é FX, o relatório classifica a variação como cambial. Isso não prova que não houve transações intradiárias. Se faltar dado, o sistema mostra o subtotal conhecido, sem pesos sobre a carteira inteira ou proposta.
- O modelo local recebe somente métricas agregadas e escolhe o foco entre categorias permitidas. Se falhar, a revisão continua com regras fixas, sem cruzar para a nuvem. Nem o modelo nem o painel têm ferramentas de execução.
- `M1_MODEL_PROVIDER=local` (padrão), `claude` ou `openai-compatible` seleciona a rota, com `M1_MODEL` igual ao identificador servido. Para Qwen 4, configure o modelo e a porta local do Splash; para GLM, a porta local do oMLX. Nenhuma configuração local de inferência é alterada pelo piloto.
- Claude e compatíveis exigem liberação explícita, configuração e reserva em banco antes da requisição. Recebem apenas o prompt genérico fixo sobre uma carteira fictícia, não métricas, posições, extratos, identificadores ou dados do usuário. O teto de reserva diária é em micros de dólar (1 USD = 1.000.000); configure por chamada um limite conservador usando as tarifas e a saída máxima de 64 tokens. É um orçamento de reservas com preço configurado, não um controle do faturamento da API. Timeout não libera a reserva nem repete a chamada.
- O OpenSwarm opcional é um cálculo de controle em loopback e com `stage: false`. Somente métricas agregadas por classe seguem para ele; nenhum identificador real. O relatório guarda o desvio agregado retornado, não suas ordens ou recomendações.

## Verificação em ambiente isolado

Instale as dependências com o lockfile do projeto. Aplique a migração apenas em um banco descartável e gere o Prisma Client. Em uma instância de teste com `DINHEIRO_M1_ENABLED=true`, o endpoint `GET /api/advisor/daily-review` e o painel aparecem. Em produção o flag é ignorado.

```sh
pnpm --filter api db:generate
pnpm --filter api test src/services/portfolioHarness
```

O teste de banco e HTTP também requer `DINHEIRO_M1_DISPOSABLE_DB=true`, `DINHEIRO_M1_ENABLED=true`, valores sintéticos em `JWT_SECRET` e `JWT_REFRESH_SECRET` e `DATABASE_URL` apontando para um banco vazio, descartável e já migrado. Não ative essa opção com a base do app. As rotas externas dos testes são simuladas; não configure chaves reais para essa verificação.
