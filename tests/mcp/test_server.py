"""The server over real HTTP: 401 without a token, and a tool call with one."""

from __future__ import annotations

import io
import json
import logging
import socket
import threading
import time
import unittest
import urllib.error
import urllib.request

import uvicorn
from proton_mcp.audit import Audit
from proton_mcp.bridge import LoginRefused, MailRefused
from proton_mcp.server import build_app
from proton_mcp.tokens import TokenTable
from proton_mcp.tools import Tools

from .helpers import matrices
from .test_tools import fake_mailbox

TOKEN = "a" * 40


def free_port() -> int:
    with socket.socket() as probe:
        probe.bind(("127.0.0.1", 0))
        return probe.getsockname()[1]


class Http(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.port = free_port()
        cls.mailbox = fake_mailbox()
        tools = Tools(
            matrices=matrices(), mailbox=cls.mailbox, audit=Audit(io.StringIO())
        )
        app = build_app(tools, TokenTable({"accountant": TOKEN}), public_port=cls.port)
        cls.server = uvicorn.Server(
            uvicorn.Config(app, host="127.0.0.1", port=cls.port, log_level="error")
        )
        cls.thread = threading.Thread(target=cls.server.run, daemon=True)
        cls.thread.start()
        deadline = time.monotonic() + 10
        while not cls.server.started and time.monotonic() < deadline:
            time.sleep(0.05)

    @classmethod
    def tearDownClass(cls) -> None:
        cls.server.should_exit = True
        cls.thread.join(timeout=10)

    def post(
        self, payload: dict, token: str | None = TOKEN, host: str | None = None
    ) -> tuple[int, dict | None]:
        headers = {
            "Content-Type": "application/json",
            "Accept": "application/json, text/event-stream",
        }
        if token:
            headers["Authorization"] = f"Bearer {token}"
        if host:
            headers["Host"] = host
        request = urllib.request.Request(  # noqa: S310 a fixed http URL on 127.0.0.1
            f"http://127.0.0.1:{self.port}/mcp",
            data=json.dumps(payload).encode(),
            headers=headers,
            method="POST",
        )
        try:
            with urllib.request.urlopen(request, timeout=10) as response:  # noqa: S310
                body = response.read()
                return response.status, json.loads(body) if body else None
        except urllib.error.HTTPError as error:
            error.close()
            return error.code, None

    def call(self, name: str, arguments: dict) -> dict:
        status, body = self.post(
            {
                "jsonrpc": "2.0",
                "id": 2,
                "method": "tools/call",
                "params": {"name": name, "arguments": arguments},
            }
        )
        self.assertEqual(status, 200)
        return body["result"]

    def test_401_without_or_with_a_wrong_token(self) -> None:
        self.assertEqual(
            self.post({"jsonrpc": "2.0", "id": 1, "method": "tools/list"}, token=None)[
                0
            ],
            401,
        )
        self.assertEqual(
            self.post(
                {"jsonrpc": "2.0", "id": 1, "method": "tools/list"}, token="x" * 40
            )[0],
            401,
        )

    def test_foreign_host_is_refused(self) -> None:
        status, _ = self.post(
            {"jsonrpc": "2.0", "id": 1, "method": "tools/list"}, host="evil.example.net"
        )
        self.assertNotEqual(status, 200)

    def test_tools_are_listed(self) -> None:
        status, body = self.post({"jsonrpc": "2.0", "id": 1, "method": "tools/list"})
        self.assertEqual(status, 200)
        names = {tool["name"] for tool in body["result"]["tools"]}
        self.assertEqual(
            names,
            {
                "list_folders",
                "list_recent",
                "search",
                "read",
                "create_draft",
                "send",
                "flag",
                "move",
            },
        )

    def test_a_call_uses_the_token(self) -> None:
        overview = json.loads(self.call("list_folders", {})["content"][0]["text"])
        self.assertEqual(overview["folders"], ["INBOX", "Drafts"])
        self.assertEqual(
            [sender["sender"] for sender in overview["senders"]],
            ["billing@example.com", "invoices@example.com"],
        )

    def test_a_refusal_is_a_tool_error_and_never_logged(self) -> None:
        records: list[logging.LogRecord] = []
        handler = logging.Handler()
        handler.emit = records.append  # type: ignore[method-assign]
        logging.getLogger().addHandler(handler)
        self.addCleanup(logging.getLogger().removeHandler, handler)
        result = self.call(
            "send",
            {
                "sender": "invoices@example.com",
                "subject": "s",
                "body": "b",
                "to": ["x@elsewhere.net"],
                "acknowledged": True,
            },
        )
        self.assertEqual(
            [r.getMessage() for r in records if "x@elsewhere.net" in r.getMessage()], []
        )
        self.assertTrue(result["isError"])
        self.assertEqual(
            result["content"][0]["text"],
            # The SDK's own prefix, then the refusal and nothing else.
            "Error executing tool send: "
            "Sender invoices@example.com cannot send to x@elsewhere.net. The user "
            "can allow this in mail-auth-matrix.csv; the server reads it at startup.",
        )

    def test_a_mail_bridge_refuses_says_why(self) -> None:
        self.mailbox.send.side_effect = MailRefused(
            b"5.0.0 Error: The sender or recipient address is not valid."
        )
        self.addCleanup(setattr, self.mailbox.send, "side_effect", None)
        result = self.call(
            "send",
            {
                "sender": "invoices@example.com",
                "subject": "s",
                "body": "b",
                "to": ["a@example.com"],
                "acknowledged": True,
            },
        )
        self.assertTrue(result["isError"])
        self.assertIn(
            "Bridge refused the mail: The sender or recipient address is not valid.",
            result["content"][0]["text"],
        )

    def test_a_refused_bridge_login_is_named(self) -> None:
        self.mailbox.list_folders.side_effect = LoginRefused()
        self.addCleanup(setattr, self.mailbox.list_folders, "side_effect", None)
        result = self.call("list_folders", {})
        self.assertTrue(result["isError"])
        self.assertIn(
            "Proton Bridge refused the credentials", result["content"][0]["text"]
        )


if __name__ == "__main__":
    unittest.main()
