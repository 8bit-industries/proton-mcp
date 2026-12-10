"""The audit log: one JSON line on stderr for every send and draft, allowed
or refused, and for every other call a matrix refuses.

It holds what finds the message again (its Message-ID, for a send or draft)
and who asked (the token), never what is in it: no recipient, no subject, no
body. When a matrix refused, `check` names it: `token` or `mail`, as the
refusal the agent got does, and `token` when both refused.
"""

from __future__ import annotations

import json
import sys
from collections.abc import Callable
from datetime import UTC, datetime
from typing import TextIO

RESULTS = ("allowed", "refused", "failed", "partial")


class Audit:
    def __init__(
        self,
        stream: TextIO | None = None,
        clock: Callable[[], datetime] = lambda: datetime.now(UTC),
    ) -> None:
        self._stream = stream
        self._clock = clock

    def record(
        self,
        *,
        caller: str,
        tool: str,
        result: str,
        message_id: str | None = None,
        check: str | None = None,
    ) -> None:
        """One line. Keyword arguments only, so nothing else can slip in."""
        if result not in RESULTS:
            raise ValueError(f"unknown result {result!r}")
        line = {
            "time": self._clock().isoformat(timespec="seconds"),
            "event": "audit",
            "token": caller,
            "tool": tool,
            "result": result,
        }
        if message_id is not None:
            line["message_id"] = message_id
        if check is not None:
            line["check"] = check
        stream = self._stream or sys.stderr
        stream.write(json.dumps(line, sort_keys=True) + "\n")
        stream.flush()
