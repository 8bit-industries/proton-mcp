"""Bearer tokens: their secret values, and the check in front of every request.

The values live only in `/run/secrets/auth_tokens`, one `name=value` per
line, mounted read-only like a Kubernetes Secret. Never in a CSV, an
environment variable or a log line.
"""

from __future__ import annotations

import hmac
import json
from collections.abc import Awaitable, Callable, MutableMapping
from pathlib import Path
from typing import Any

from .matrix import MatrixError

MIN_LENGTH = 32

Scope = MutableMapping[str, Any]
Message = MutableMapping[str, Any]
Receive = Callable[[], Awaitable[Message]]
Send = Callable[[Message], Awaitable[None]]
ASGIApp = Callable[[Scope, Receive, Send], Awaitable[None]]


def load_secrets(path: Path | str) -> dict[str, str]:
    """name → value. Blank lines and lines starting with '#' are skipped.

    An error names the line but never shows a value.
    """
    path = Path(path)
    try:
        text = path.read_text(encoding="utf-8")
    except OSError as error:
        raise MatrixError(path, None, None, f"cannot read: {error.strerror}") from None
    secrets: dict[str, str] = {}
    for number, raw in enumerate(text.splitlines(), start=1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        name, separator, value = line.partition("=")
        name, value = name.strip(), value.strip()
        if not separator or not name:
            raise MatrixError(path, number, None, "is not 'name=value'")
        if name in secrets:
            raise MatrixError(path, number, None, f"secret '{name}' appears twice")
        if len(value) < MIN_LENGTH:
            raise MatrixError(
                path,
                number,
                None,
                f"secret '{name}' is shorter than {MIN_LENGTH} characters",
            )
        secrets[name] = value
    if not secrets:
        raise MatrixError(path, None, None, "holds no token")
    return secrets


class TokenTable:
    """Finds the token a bearer value belongs to, comparing in constant time."""

    def __init__(self, secrets: dict[str, str]) -> None:
        self._secrets = [(name, value.encode()) for name, value in secrets.items()]

    def resolve(self, value: str | None) -> str | None:
        if not value:
            return None
        candidate = value.encode()
        found = None
        # Every secret is compared, a match or not, so the time taken says
        # nothing about which one matched.
        for name, secret in self._secrets:
            if hmac.compare_digest(candidate, secret):
                found = name
        return found

    def from_authorization(self, header: str | None) -> str | None:
        """The token name for an `Authorization: Bearer <value>` header, or None."""
        if not header:
            return None
        scheme, _, value = header.strip().partition(" ")
        if scheme.lower() != "bearer":
            return None
        return self.resolve(value.strip())


class BearerAuth:
    """ASGI middleware: every HTTP request or websocket needs a known bearer token."""

    def __init__(self, app: ASGIApp, table: TokenTable) -> None:
        self.app = app
        self.table = table

    def _token(self, scope: Scope) -> str | None:
        for key, value in scope.get("headers", []):
            if key.lower() == b"authorization":
                return self.table.from_authorization(value.decode("latin-1"))
        return None

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] == "lifespan":
            # The app's own startup and shutdown.
            await self.app(scope, receive, send)
            return
        if scope["type"] == "websocket":
            if self._token(scope) is None:
                await send({"type": "websocket.close", "code": 1008})
                return
            await self.app(scope, receive, send)
            return
        if self._token(scope) is None:
            body = json.dumps({"error": "unauthorized"}).encode()
            await send(
                {
                    "type": "http.response.start",
                    "status": 401,
                    "headers": [
                        (b"content-type", b"application/json"),
                        (b"content-length", str(len(body)).encode()),
                        (b"www-authenticate", b'Bearer realm="proton-mcp"'),
                    ],
                }
            )
            await send({"type": "http.response.body", "body": body})
            return
        await self.app(scope, receive, send)
