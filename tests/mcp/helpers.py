"""Shared by the tests of src/mcp: matrices written to a temporary folder,
and what a refusal may and may not hold."""

from __future__ import annotations

import tempfile
from pathlib import Path

MAIL = """sender \\ recipient,   partner@example.org, *@example.com, *
invoices@example.com, read+send,           read+send,     read
billing@example.com,  -,                   read+send,     -
"""

TOKENS = """token \\ sender, invoices@example.com,    billing@example.com
accountant,     INBOX:rw+Drafts:rw+send, INBOX:ro
triage,         INBOX:rw+Trash:rw,       -
reader,         *:ro,                    *:ro
clerk,          -,                       INBOX:rw+Archive:ro+Drafts:rw+send
"""

SECRETS = """accountant=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
triage=tttttttttttttttttttttttttttttttttttttttt
reader=rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr
clerk=cccccccccccccccccccccccccccccccccccccccc
"""

CLOSING = {
    "token": " The user can allow this in token-auth-matrix.csv; the server reads it at startup.",
    "mail": " The user can allow this in mail-auth-matrix.csv; the server reads it at startup.",
}

# Everything the fixture matrices hold: a refusal may show only what the
# call itself named.
MATRIX_VALUES = (
    "accountant",
    "triage",
    "reader",
    "clerk",
    "invoices@example.com",
    "billing@example.com",
    "partner@example.org",
    "*@example.com",
    "example.com",
    "example.org",
    "INBOX",
    "Drafts",
    "Trash",
    "Archive",
    "read",
    "send",
    ":ro",
    ":rw",
    "*",
)


def leaks(text: str, named: tuple[str, ...]) -> list[str]:
    """The matrix values in `text` that the call did not name itself.

    The words of the sentences themselves ('read', 'send', 'write') and the
    two file names are what a refusal is made of, so they are taken out
    first, as is everything the call named.
    """
    for known in (
        *sorted(named, key=len, reverse=True),
        "token-auth-matrix.csv",
        "mail-auth-matrix.csv",
        "the server reads it at startup",
        "no read permission",
        "no write permission",
        "no send permission",
        "cannot send to",
        "cannot read from",
    ):
        text = text.replace(known, " ")
    return [value for value in MATRIX_VALUES if value in text]


def with_row(text: str, name: str, cells: str) -> str:
    """`text` with the cells of the row that starts with `name` replaced."""
    lines = [
        f"{name}, {cells}" if line.split(",")[0].strip() == name else line
        for line in text.splitlines()
    ]
    return "\n".join(lines) + "\n"


class Files:
    """A temporary config and secrets folder, as compose mounts them."""

    def __init__(
        self, mail: str = MAIL, tokens: str = TOKENS, secrets: str = SECRETS
    ) -> None:
        self._directory = tempfile.TemporaryDirectory()
        self.root = Path(self._directory.name)
        self.config = self.root / "config"
        self.secrets = self.root / "secrets"
        self.config.mkdir()
        self.secrets.mkdir()
        (self.config / "mail-auth-matrix.csv").write_text(mail, encoding="utf-8")
        (self.config / "token-auth-matrix.csv").write_text(tokens, encoding="utf-8")
        (self.secrets / "auth_tokens").write_text(secrets, encoding="utf-8")

    def cleanup(self) -> None:
        self._directory.cleanup()


def matrices(mail: str = MAIL, tokens: str = TOKENS, secrets: str = SECRETS):  # noqa: ANN201
    from proton_mcp.__main__ import load_matrices

    files = Files(mail, tokens, secrets)
    try:
        return load_matrices(files.config, files.secrets)
    finally:
        files.cleanup()
