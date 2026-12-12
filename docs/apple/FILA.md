# Fila de execução

Consulte o [estado dos lotes](registros/candidatos.md) e a fila JSON para acompanhar o aceite. [PRD](PRD.md) · [Supervisão](SUPERVISOR.md) · [Registro JSON](fila.json)

| ID | Entrega | Executor | Depende de |
|---|---|---|---|
| [A00](tarefas/A00.md) | Inventariar a base | Codex | — |
| [A01](tarefas/A01.md) | Fixar contrato de leitura | Codex | A00 |
| [A02](tarefas/A02.md) | Preparar alvo multiplataforma | Codex | A00 |
| [A03](tarefas/A03.md) | Valores monetários | Modelo local | A01, A02 |
| [A04](tarefas/A04.md) | Datas civis | Modelo local | A01, A02 |
| [A05](tarefas/A05.md) | Validar endereço do servidor | Modelo local | A01, A02 |
| [A06](tarefas/A06.md) | Transporte autenticado | Codex | A03, A04, A05 |
| [A07](tarefas/A07.md) | Proteger sessão no dispositivo | Codex | A06 |
| [A08](tarefas/A08.md) | Componentes de estado | Modelo local | A02 |
| [A09](tarefas/A09.md) | Estrutura de navegação | Modelo local | A08 |
| [A10](tarefas/A10.md) | Formulário de acesso | Modelo local | A08, A05 |
| [A11](tarefas/A11.md) | Integrar autenticação e navegação | Codex | A07, A09, A10 |
| [B01](tarefas/B01.md) | Modelar painel mensal | Modelo local | A03, A04 |
| [B02](tarefas/B02.md) | Gráfico de fluxo de caixa | Modelo local | B01, A08 |
| [B03](tarefas/B03.md) | Visão geral | Modelo local | B02, A06 |
| [B04](tarefas/B04.md) | Modelar contas | Modelo local | A03 |
| [B05](tarefas/B05.md) | Lista de contas | Modelo local | B04, A08 |
| [B06](tarefas/B06.md) | Modelar extrato paginado | Modelo local | A03, A04 |
| [B07](tarefas/B07.md) | Extrato de transações | Modelo local | B06, A08 |
| [B08](tarefas/B08.md) | Modelar posições | Modelo local | A03 |
| [B09](tarefas/B09.md) | Modelar revisão diária M1 | Modelo local | A03, A04 |
| [B10](tarefas/B10.md) | Carteira e revisão | Modelo local | B08, B09, A08 |
| [B11](tarefas/B11.md) | Integrar consultas | Codex | A11, B03, B05, B07, B10 |
| [B12](tarefas/B12.md) | Homologar primeira versão | Codex | B11 |
| [C01](tarefas/C01.md) | Definir cache local | Codex | B12 |
| [C02](tarefas/C02.md) | Política de leitura offline | Modelo local | C01 |
| [C03](tarefas/C03.md) | Persistir consulta protegida | Codex | C02 |
| [C04](tarefas/C04.md) | Ativar consulta offline | Codex | C03 |
| [D01](tarefas/D01.md) | Delimitar escrita de lançamentos | Codex | B12 |
| [D02](tarefas/D02.md) | Validar rascunho | Modelo local | D01 |
| [D03](tarefas/D03.md) | Formulário e confirmação | Modelo local | D02 |
| [D04](tarefas/D04.md) | Integrar novo lançamento | Codex | D03 |
| [D05](tarefas/D05.md) | Consultar orçamentos | Modelo local | B12 |
| [D06](tarefas/D06.md) | Consultar metas | Modelo local | B12 |
| [D07](tarefas/D07.md) | Painel de planejamento | Modelo local | D05, D06 |
| [D08](tarefas/D08.md) | Especificar importação segura | Codex | D01 |
| [E01](tarefas/E01.md) | Resumo de dividendos | Modelo local | B12 |
| [E02](tarefas/E02.md) | Benchmark de carteira | Modelo local | B12 |
| [E03](tarefas/E03.md) | Resumo tributário | Modelo local | B12 |
| [E04](tarefas/E04.md) | Detalhes de investimentos | Modelo local | E01, E02, E03 |
| [E05](tarefas/E05.md) | Integrar painéis adicionais | Codex | E04, D07 |
| [F01](tarefas/F01.md) | Definir as regras do copiloto híbrido | Codex | B12 |
| [F02](tarefas/F02.md) | Filtrar contexto do copiloto | Modelo local | F01 |
| [F03](tarefas/F03.md) | Prévia de explicação financeira | Modelo local | F02 |
| [F04](tarefas/F04.md) | Planejar ensaio do copiloto híbrido | Codex | F03 |
| [G01](tarefas/G01.md) | Atalhos no Mac | Modelo local | B12 |
| [G02](tarefas/G02.md) | Política de privacidade de widget | Modelo local | B12 |
| [G03](tarefas/G03.md) | Planejar extensões Apple | Codex | G01, G02 |
| [G04](tarefas/G04.md) | Preparar distribuição da consulta | Codex | B12 |
