"""Bearer tokens: the secrets file, the lookup, and the 401 in front of every request."""

from __future__ import annotations

import asyncio
import unittest

from proton_mcp.matrix import MatrixError
from proton_mcp.tokens import BearerAuth, TokenTable, load_secrets

from .helpers import SECRETS, Files


def call(app, headers: list[tuple[bytes, bytes]], kind: str = "http"):  # noqa: ANN001, ANN201
    sent: list[dict] = []

    async def receive() -> dict:
        return {"type": "http.request", "body": b"", "more_body": False}

    async def send(message: dict) -> None:
        sent.append(message)

    asyncio.run(app({"type": kind, "headers": headers}, receive, send))
    return sent


async def downstream(scope, receive, send) -> None:  # noqa: ANN001
    await send({"type": "http.response.start", "status": 200, "headers": []})
    await send({"type": "http.response.body", "body": b"ok"})


class Secrets(unittest.TestCase):
    def setUp(self) -> None:
        self.files = Files()
        self.addCleanup(self.files.cleanup)

    def write(self, text: str):  # noqa: ANN201
        path = self.files.secrets / "auth_tokens"
        path.write_text(text, encoding="utf-8")
        return path

    def test_reads_names_and_values(self) -> None:
        secrets = load_secrets(self.write("# comment\n\n" + SECRETS))
        self.assertEqual(set(secrets), {"accountant", "triage", "reader", "clerk"})

    def test_line_without_equals(self) -> None:
        with self.assertRaisesRegex(MatrixError, "row 1: is not 'name=value'"):
            load_secrets(self.write("x" * 40 + "\n"))

    def test_empty_file(self) -> None:
        with self.assertRaisesRegex(MatrixError, "holds no token"):
            load_secrets(self.write("\n"))


class Table(unittest.TestCase):
    def setUp(self) -> None:
        self.table = TokenTable({"one": "a" * 40, "two": "b" * 40})

    def test_resolves_the_name(self) -> None:
        self.assertEqual(self.table.from_authorization("Bearer " + "b" * 40), "two")
        self.assertEqual(self.table.from_authorization("bearer " + "a" * 40), "one")

    def test_refuses_the_rest(self) -> None:
        for header in (
            None,
            "",
            "Bearer",
            "Bearer " + "a" * 39,
            "Basic " + "a" * 40,
            "a" * 40,
        ):
            self.assertIsNone(self.table.from_authorization(header), header)


class Middleware(unittest.TestCase):
    def setUp(self) -> None:
        self.app = BearerAuth(downstream, TokenTable({"one": "a" * 40}))

    def test_401_without_a_token(self) -> None:
        sent = call(self.app, [])
        self.assertEqual(sent[0]["status"], 401)
        self.assertIn(
            (b"www-authenticate", b'Bearer realm="proton-mcp"'), sent[0]["headers"]
        )

    def test_401_with_a_wrong_token(self) -> None:
        self.assertEqual(
            call(self.app, [(b"authorization", b"Bearer " + b"b" * 40)])[0]["status"],
            401,
        )

    def test_passes_a_known_token(self) -> None:
        self.assertEqual(
            call(self.app, [(b"Authorization", b"Bearer " + b"a" * 40)])[0]["status"],
            200,
        )

    def test_websocket_needs_a_token(self) -> None:
        self.assertEqual(
            call(self.app, [], kind="websocket")[0],
            {"type": "websocket.close", "code": 1008},
        )

    def test_lifespan_passes(self) -> None:
        seen: list[str] = []

        async def app(scope, receive, send) -> None:  # noqa: ANN001
            seen.append(scope["type"])

        call(BearerAuth(app, TokenTable({"one": "a" * 40})), [], kind="lifespan")
        self.assertEqual(seen, ["lifespan"])


if __name__ == "__main__":
    unittest.main()
