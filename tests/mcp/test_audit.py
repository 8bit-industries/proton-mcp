"""The audit line: what finds a message again, never what is in it."""

from __future__ import annotations

import io
import json
import unittest
from datetime import UTC, datetime

from proton_mcp.audit import Audit


class Line(unittest.TestCase):
    def test_fields(self) -> None:
        stream = io.StringIO()
        audit = Audit(stream, clock=lambda: datetime(2026, 12, 5, 12, 0, tzinfo=UTC))
        audit.record(
            caller="accountant",
            tool="send",
            result="refused",
            message_id="<x@example.com>",
            check="mail",
        )
        self.assertEqual(
            json.loads(stream.getvalue()),
            {
                "time": "2026-12-05T12:00:00+00:00",
                "event": "audit",
                "token": "accountant",
                "tool": "send",
                "result": "refused",
                "message_id": "<x@example.com>",
                "check": "mail",
            },
        )

    def test_nothing_else_fits(self) -> None:
        audit = Audit(io.StringIO())
        with self.assertRaises(TypeError):
            audit.record(caller="t", tool="send", result="allowed", to="a@example.com")  # type: ignore[call-arg]
        with self.assertRaises(ValueError):
            audit.record(caller="t", tool="send", result="maybe")


if __name__ == "__main__":
    unittest.main()
