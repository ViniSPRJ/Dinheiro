"""Exercise a separate demo process through the official MCP client."""

import asyncio
import json
import sys
import unittest
from pathlib import Path

from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client


SERVER = str(Path(__file__).resolve().with_name("server.py"))


class DemoTest(unittest.IsolatedAsyncioTestCase):
    async def test_protocol_errors_are_private(self):
        # Invalid JSON-RPC shapes cannot be expressed through the typed SDK client.
        marker = "SYNTHETIC_PRIVATE_MARKER"
        child = await asyncio.create_subprocess_exec(
            sys.executable, "-I", "-B", SERVER,
            stdin=asyncio.subprocess.PIPE, stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE,
        )

        async def exchange(payload):
            line = json.dumps({"jsonrpc": "2.0", **payload})
            child.stdin.write((line + "\n").encode())
            await child.stdin.drain()
            response = await asyncio.wait_for(child.stdout.readline(), timeout=5)
            self.assertNotIn(marker.encode(), response)
            return json.loads(response)

        try:
            init = await exchange({
                "id": 1, "method": "initialize",
                "params": {
                    "protocolVersion": "2025-06-18", "capabilities": {},
                    "clientInfo": {"name": "test", "version": "1"},
                },
            })
            self.assertIn("result", init)
            child.stdin.write(b'{"jsonrpc":"2.0","method":"notifications/initialized"}\n')
            for index, arguments in enumerate((marker, [marker]), start=2):
                error = await exchange({
                    "id": index, "method": "tools/call",
                    "params": {"name": "ler_resumo_semanal", "arguments": arguments},
                })
                self.assertEqual(error["id"], index)
                self.assertEqual(error["error"]["code"], -32602)
                self.assertNotIn("result", error)
            rejected = await exchange({
                "id": 4, "method": "tools/call",
                "params": {"name": marker, "arguments": {marker: marker}},
            })
            self.assertTrue(rejected["result"]["isError"])
            child.stdin.write((marker + "\n").encode())  # malformed JSON
            tail, errors = await asyncio.wait_for(child.communicate(), timeout=5)
            self.assertNotIn(marker.encode(), tail)
            self.assertNotIn(marker.encode(), errors)
            self.assertEqual(child.returncode, 0)
        finally:
            if child.returncode is None:
                child.kill()
                await child.wait()

    async def test_stdio(self):
        params = StdioServerParameters(
            command=sys.executable,
            args=["-I", "-B", SERVER],
        )
        async with stdio_client(params) as (reader, writer):
            async with ClientSession(reader, writer) as client:
                init = await client.initialize()
                self.assertEqual(init.serverInfo.name, "dinheiro-demo")
                self.assertIsNone(init.capabilities.resources)
                self.assertIsNone(init.capabilities.prompts)
                tools = (await client.list_tools()).tools
                name = "ler_resumo_semanal"
                self.assertEqual([tool.name for tool in tools], [name])
                self.assertEqual(tools[0].inputSchema, {
                    "type": "object", "properties": {}, "additionalProperties": False,
                })
                self.assertTrue(tools[0].annotations.readOnlyHint)
                expected = {
                    "versao": 1,
                    "perfil": "faixas",
                    "direcao": "alta",
                    "participacaoCambio": "de_0_a_25",
                }
                for args in (None, {}):
                    result = await client.call_tool(name, args)
                    self.assertFalse(result.isError)
                    self.assertEqual(result.structuredContent, expected)
                    self.assertEqual(len(result.content), 1)
                    self.assertEqual(json.loads(result.content[0].text), expected)

                for tool, args in [
                    (name, {"perfil": "limitado"}),
                    (name, {"moeda": "USD"}),
                    (name, {"campo_ficticio": {"filtro": "detalhes"}}),
                    (name, {"": None}),
                    ("gravar_lancamento", {}),
                ]:
                    result = await client.call_tool(tool, args)
                    self.assertTrue(result.isError)
                    self.assertIsNone(result.structuredContent)
                    self.assertEqual(len(result.content), 1)
                    self.assertEqual(result.content[0].text, "Consulta recusada.")


if __name__ == "__main__":
    unittest.main()
