# Dinheiro · demonstração MCP sintética

Processo local isolado por entrada e saída padrão (`stdio`). A única ferramenta, `ler_resumo_semanal`, aceita um objeto vazio e devolve sempre o mesmo exemplo fictício. O efeito cambial representa de 0% a menos de 25% da variação líquida positiva.

```json
{"versao":1,"perfil":"faixas","direcao":"alta","participacaoCambio":"de_0_a_25"}
```

## Ensaio local

A partir da raiz do repositório, execute o teste com o SDK Python oficial. A primeira execução do `uv` pode baixar dependências temporárias.

```sh
uv run --isolated --no-project --with 'mcp==1.30.0' python -I -B apps/mcp-demo/test_stdio.py
```

O cliente inicia outro processo, negocia a sessão, confere a lista de ferramentas, verifica as respostas em texto e JSON estruturado e testa recusas por argumentos extras e ferramenta desconhecida.

Para um cliente de teste com suporte a `stdio`, use o comando abaixo com o caminho absoluto do script. A opção `--offline` exige as dependências em cache.

```sh
uv run --offline --isolated --no-project --with 'mcp==1.30.0' python -I -B "$PWD/apps/mcp-demo/server.py"
```

## Limites

A demonstração não abre porta, não lê dados do app ou arquivos financeiros e não possui configuração para conectar dados reais. A resposta é repetível. Não implementa autorização de uso único, vínculo com o cliente, revogação ou demais controles do [piloto proposto](../../docs/apple/registros/mcp.md). Um cliente externo pode encaminhar a resposta a terceiros. Use somente o exemplo sintético. O teste do SDK não comprova compatibilidade com outros clientes.
