"""Synthetic weekly summary over MCP stdio. No connection to Dinheiro."""

import asyncio
import logging

from mcp import types
from mcp.server.lowlevel import Server
from mcp.server.stdio import stdio_server

server = Server("dinheiro-demo")
TOOL = "ler_resumo_semanal"


@server.list_tools()
async def list_tools() -> list[types.Tool]:
    return [
        types.Tool(
            name=TOOL,
            description=(
                "Demonstração fictícia, sem dados pessoais. Retorna a direção da variação "
                "semanal e a faixa percentual do efeito cambial sobre a variação líquida."
            ),
            inputSchema={"type": "object", "properties": {}, "additionalProperties": False},
            annotations=types.ToolAnnotations(
                readOnlyHint=True, destructiveHint=False, openWorldHint=False
            ),
        )
    ]


# Enforce the entire empty-object schema here so validation errors never echo input keys.
@server.call_tool(validate_input=False)
async def call_tool(name: str, arguments: dict) -> dict:
    if name != TOOL or arguments != {}:
        raise ValueError("Consulta recusada.")
    return {
        "versao": 1,
        "perfil": "faixas",
        "direcao": "alta",
        "participacaoCambio": "de_0_a_25",
    }


async def main() -> None:
    async with stdio_server() as (reader, writer):
        await server.run(reader, writer, server.create_initialization_options())


if __name__ == "__main__":
    # MCP also logs rejected payloads through the root logger before our handler.
    # This standalone demo emits only SDK protocol responses, never diagnostics.
    logging.disable(logging.CRITICAL)
    try:
        asyncio.run(main())
    except Exception:
        raise SystemExit("Falha no transporte MCP.") from None
