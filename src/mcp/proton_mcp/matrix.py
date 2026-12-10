"""The two authorization matrices: who a sender exchanges mail with, and what a token may do as a sender.

`mail-auth-matrix.csv` is a grid: one row per sender, one column per
recipient (an exact address, `*@domain`, or `*` for everyone), and in each
cell `read`, `send`, `read+send`, or `*` for both. `read` shows the mail
between the sender and that address, both ways; `send` lets the sender
write to it, in any field. Matching columns add up. Empty or `-` grants
nothing.

`token-auth-matrix.csv` is a grid too: one row per bearer token, one column
per sender (a mail matrix row, or `*@domain` for every row in that domain),
and in each cell `folder:ro`, `folder:rw` and the bare word `send`, joined
with `+`. `*:ro` and `*:rw` mean every folder; they never include `send`.

Deny by default. Both are read once, at startup. Anything wrong with them
stops the server with an error that names the file, row and column, the
value found and the values allowed. That error goes to the server's own
output, never to an agent.

What an agent hears when a matrix refuses its call is a `Refusal`: one
sentence about that call, and one fixed line naming the file the user can
change. Never another row, column, cell or value of either file.
"""

from __future__ import annotations

import csv
import re
from collections.abc import Iterable, Mapping, Sequence
from dataclasses import dataclass, field
from pathlib import Path

MAIL_FILE = "mail-auth-matrix.csv"
TOKEN_FILE = "token-auth-matrix.csv"  # noqa: S105 a file name, not a secret
CORNER = "sender \\ recipient"
TOKEN_CORNER = "token \\ sender"  # noqa: S105 a header cell, not a secret
READ, SEND = "read", "send"
GRANTS = (READ, SEND)
RO, RW = "ro", "rw"
STAR = "*"
DENY = ("", "-")
DRAFTS = "Drafts"

_OLD_FIELDS = ("to", "cc", "bcc")
_OLD_TOKEN_HEADER = ("token", "senders", "folders")
_MAIL_CELLS = "read, send, read+send, '*' for both, '-' for none"
_MAIL_COLUMNS = "an address, '*@domain', '*' for everyone"
_FOLDER_CELLS = (
    "folder:ro, folder:rw, '*:ro' or '*:rw' for every folder, and send, "
    "joined with '+'; '-' for none"
)
_SENDER_COLUMNS = "a sender of the mail matrix, '*@domain' for its senders in a domain"

# A plain address: what the grid and the tools accept. No display name, no
# comments, no quoting: an address that needs those is refused, not guessed.
_LOCAL = r"[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+"
_DOMAIN = r"(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z]{2,63}"
_ADDRESS = re.compile(rf"^{_LOCAL}@{_DOMAIN}$")
_DOMAIN_PATTERN = re.compile(rf"^\*@{_DOMAIN}$")
_TOKEN_NAME = re.compile(r"^[a-z0-9][a-z0-9_-]{0,62}$")


class MatrixError(ValueError):
    """A matrix file that cannot be used, with where it went wrong."""

    def __init__(
        self, path: Path | str, row: int | None, column: int | None, message: str
    ) -> None:
        where = str(path)
        if row is not None:
            where += f": row {row}"
        if column is not None:
            where += f", column {column}"
        super().__init__(f"{where}: {message}")
        self.path = str(path)
        self.row = row
        self.column = column


def _found(value: str, why: str, allowed: str) -> str:
    """A startup error's text: the value found, what is wrong, the values allowed."""
    return f"found '{value}': {why}; allowed: {allowed}"


def normalize_address(address: str) -> str | None:
    """The address in lower case when it is a plain address, otherwise None.

    `*@domain` is a pattern, for a column: never an address, so a row or a
    recipient written that way is refused instead of matching nobody.
    """
    candidate = address.strip()
    if not _ADDRESS.match(candidate) or len(candidate) > 254:
        return None
    if candidate.startswith("*@"):
        return None
    return candidate.lower()


def _read_rows(path: Path) -> list[list[str]]:
    """The file's non-blank rows, each cell trimmed. A `;` anywhere is refused."""
    try:
        text = path.read_text(encoding="utf-8-sig")
    except OSError as error:
        raise MatrixError(path, None, None, f"cannot read: {error.strerror}") from None
    rows: list[list[str]] = []
    for number, line in enumerate(text.splitlines(), start=1):
        if ";" in line:
            raise MatrixError(
                path,
                number,
                line.index(";") + 1,
                "';' is not allowed: the separator is ','",
            )
    for number, row in enumerate(csv.reader(text.splitlines()), start=1):
        cells = [cell.strip() for cell in row]
        if any(cells):
            rows.append([str(number), *cells])
    if not rows:
        raise MatrixError(path, None, None, "is empty")
    return rows


# ── the mail matrix ─────────────────────────────────────────────────────────


@dataclass(frozen=True)
class MailMatrix:
    """sender → recipient column → what it grants, from `read` and `send`."""

    grid: Mapping[str, Mapping[str, frozenset[str]]]
    recipients: tuple[str, ...]

    def grants(self, sender: str, address: str) -> frozenset[str]:
        """What `sender` has for `address`: the union over every column that matches it."""
        row = self.grid.get(sender.lower())
        if row is None:
            return frozenset()
        address = address.lower()
        domain = address.rpartition("@")[2]
        granted: set[str] = set()
        for pattern, grants in row.items():
            if pattern in (STAR, address, f"*@{domain}"):
                granted |= grants
        return frozenset(granted)

    def row(self, sender: str) -> Mapping[str, frozenset[str]]:
        """The sender's own row: each column that grants something."""
        row = self.grid.get(sender.lower(), {})
        return {pattern: grants for pattern, grants in row.items() if grants}

    def __contains__(self, sender: object) -> bool:
        return isinstance(sender, str) and sender.lower() in self.grid


def load_mail_matrix(path: Path | str) -> MailMatrix:
    path = Path(path)
    rows = _read_rows(path)
    header_row, *body = rows
    line, *header = header_row
    if not header or header[0] != CORNER:
        raise MatrixError(
            path,
            int(line),
            1,
            _found(header[0] if header else "", "not the corner cell", f"'{CORNER}'"),
        )
    recipients: list[str] = []
    for column, cell in enumerate(header[1:], start=2):
        if cell == STAR:
            pattern = STAR
        elif _DOMAIN_PATTERN.match(cell):
            pattern = cell.lower()
        else:
            pattern = normalize_address(cell) or ""
            if not pattern:
                raise MatrixError(
                    path,
                    int(line),
                    column,
                    _found(cell, "not a recipient", _MAIL_COLUMNS),
                )
        if pattern in recipients:
            raise MatrixError(
                path, int(line), column, f"recipient '{cell}' appears twice"
            )
        recipients.append(pattern)

    grid: dict[str, dict[str, frozenset[str]]] = {}
    for line, *cells in body:
        if len(cells) != len(header):
            raise MatrixError(
                path,
                int(line),
                None,
                f"has {len(cells)} cells, the header has {len(header)}",
            )
        sender = normalize_address(cells[0])
        if sender is None:
            raise MatrixError(
                path, int(line), 1, _found(cells[0], "not a sender", "an address")
            )
        if sender in grid:
            raise MatrixError(path, int(line), 1, f"sender '{cells[0]}' appears twice")
        row: dict[str, frozenset[str]] = {}
        for column, (pattern, cell) in enumerate(
            zip(recipients, cells[1:], strict=True), start=2
        ):
            row[pattern] = _parse_mail_cell(path, int(line), column, cell)
        grid[sender] = row
    return MailMatrix(grid=grid, recipients=tuple(recipients))


def _parse_mail_cell(path: Path, row: int, column: int, cell: str) -> frozenset[str]:
    if cell in DENY:
        return frozenset()
    if cell == STAR:
        return frozenset(GRANTS)
    parts = [part.strip().lower() for part in cell.split("+")]
    for part in parts:
        if part in _OLD_FIELDS:
            raise MatrixError(
                path,
                row,
                column,
                _found(
                    cell,
                    "'to', 'cc' and 'bcc' are gone, write 'send' instead",
                    _MAIL_CELLS,
                ),
            )
        if part not in GRANTS:
            raise MatrixError(
                path, row, column, _found(cell, "not a cell value", _MAIL_CELLS)
            )
    if len(set(parts)) != len(parts):
        raise MatrixError(path, row, column, _found(cell, "a value twice", _MAIL_CELLS))
    return frozenset(parts)


# ── the token matrix ────────────────────────────────────────────────────────


def _folder_key(name: str) -> str:
    # INBOX is case-insensitive in IMAP (RFC 3501); every other name is not.
    return "INBOX" if name.upper() == "INBOX" else name


@dataclass(frozen=True)
class SenderPermissions:
    """What one token may do as one sender: every column that covers the sender, added up."""

    folders: Mapping[str, str] = field(default_factory=dict)  # name, or '*' → ro, rw
    send: bool = False

    def access(self, folder: str) -> str | None:
        """`rw`, `ro` or None for `folder`; `rw` wins where columns differ."""
        levels = {self.folders.get(STAR), self.folders.get(_folder_key(folder))}
        if RW in levels:
            return RW
        return RO if RO in levels else None

    def allows(self, folder: str, level: str) -> bool:
        access = self.access(folder)
        return access == RW or (access == RO and level == RO)

    def __bool__(self) -> bool:
        return bool(self.folders) or self.send


@dataclass(frozen=True)
class TokenPermissions:
    """One token's row: per sender it has a value for, what it may do as that sender."""

    senders: Mapping[str, SenderPermissions] = field(default_factory=dict)

    def sender(self, address: str) -> SenderPermissions:
        return self.senders.get(address.lower(), _NOTHING)

    def readers(self, folder: str, level: str = RO) -> list[str]:
        """The senders this token has `folder` for, at `level` or better."""
        return sorted(
            sender
            for sender, permissions in self.senders.items()
            if permissions.allows(folder, level)
        )


_NOTHING = SenderPermissions()
_NO_TOKEN = TokenPermissions()

Cell = tuple[Mapping[str, str], bool]  # the folders with their level, and send


@dataclass(frozen=True)
class TokenMatrix:
    """token → what it may do, and the grid as written, for `matrix show`."""

    columns: tuple[str, ...]
    cells: Mapping[str, tuple[Cell, ...]]
    permissions: Mapping[str, TokenPermissions]


def load_token_matrix(
    path: Path | str,
    mail: MailMatrix,
    secrets: Iterable[str],
    secrets_path: Path | str = "/run/secrets/auth_tokens",
) -> TokenMatrix:
    """Each token's permissions. Every token needs a secret, and every secret a row."""
    path = Path(path)
    rows = _read_rows(path)
    header_row, *body = rows
    line, *header = header_row
    if not header or header[0] != TOKEN_CORNER:
        why = "not the corner cell"
        if tuple(cell.lower() for cell in header) == _OLD_TOKEN_HEADER:
            why = (
                "the token,senders,folders layout is gone: write a column per "
                "sender, and cells such as INBOX:ro+Drafts:rw+send"
            )
        raise MatrixError(
            path,
            int(line),
            1,
            _found(header[0] if header else "", why, f"'{TOKEN_CORNER}'"),
        )
    columns: list[str] = []
    covers: list[frozenset[str]] = []
    for column, cell in enumerate(header[1:], start=2):
        if _DOMAIN_PATTERN.match(cell):
            pattern = cell.lower()
            covered = frozenset(
                row for row in mail.grid if row.rpartition("@")[2] == pattern[2:]
            )
            if not covered:
                raise MatrixError(
                    path,
                    int(line),
                    column,
                    _found(cell, "matches no row of the mail matrix", _SENDER_COLUMNS),
                )
        else:
            pattern = normalize_address(cell) or ""
            if not pattern or pattern not in mail:
                raise MatrixError(
                    path,
                    int(line),
                    column,
                    _found(cell, "not a row of the mail matrix", _SENDER_COLUMNS),
                )
            covered = frozenset({pattern})
        if pattern in columns:
            raise MatrixError(path, int(line), column, f"sender '{cell}' appears twice")
        columns.append(pattern)
        covers.append(covered)

    secret_names = set(secrets)
    cells: dict[str, tuple[Cell, ...]] = {}
    permissions: dict[str, TokenPermissions] = {}
    for line, *row_cells in body:
        if len(row_cells) != len(header):
            raise MatrixError(
                path,
                int(line),
                None,
                f"has {len(row_cells)} cells, the header has {len(header)}",
            )
        name = row_cells[0]
        if not _TOKEN_NAME.match(name):
            raise MatrixError(
                path,
                int(line),
                1,
                _found(name, "not a token name", "a-z, 0-9, '-' and '_'"),
            )
        if name in cells:
            raise MatrixError(path, int(line), 1, f"token '{name}' appears twice")
        if name not in secret_names:
            raise MatrixError(
                path, int(line), 1, f"token '{name}' has no secret in {secrets_path}"
            )
        parsed = tuple(
            _parse_token_cell(path, int(line), column, cell)
            for column, cell in enumerate(row_cells[1:], start=2)
        )
        cells[name] = parsed
        permissions[name] = _add_up(parsed, covers)
    for name in sorted(secret_names - cells.keys()):
        raise MatrixError(
            secrets_path, None, None, f"secret '{name}' has no row in {path}"
        )
    return TokenMatrix(columns=tuple(columns), cells=cells, permissions=permissions)


def _parse_token_cell(path: Path, row: int, column: int, cell: str) -> Cell:
    def refuse(why: str) -> MatrixError:
        return MatrixError(path, row, column, _found(cell, why, _FOLDER_CELLS))

    folders: dict[str, str] = {}
    send = False
    if cell in DENY:
        return folders, send
    for part in (part.strip() for part in cell.split("+")):
        if not part:
            raise refuse("an empty value next to a '+'")
        if part.lower() == SEND:
            if send:
                raise refuse("'send' twice")
            send = True
            continue
        name, colon, suffix = part.rpartition(":")
        name, suffix = name.strip(), suffix.strip().lower()
        if not colon:
            raise refuse(
                f"'{part}' has no ':ro' or ':rw'; 'send' is the only word without one"
            )
        if suffix not in (RO, RW):
            raise refuse(f"'{part}' ends in neither ':ro' nor ':rw'")
        if not name:
            raise refuse(f"'{part}' names no folder")
        if ":" in name or "," in name:
            raise refuse(f"a folder name cannot hold '+', ',' or ':', as '{name}' does")
        key = _folder_key(name)
        if key in folders:
            raise refuse(f"folder '{name}' twice")
        folders[key] = suffix
    return folders, send


def _add_up(
    cells: Sequence[Cell], covers: Sequence[frozenset[str]]
) -> TokenPermissions:
    """A token's cells, per sender: every column that covers the sender adds up."""
    folders: dict[str, dict[str, str]] = {}
    senders: set[str] = set()
    for (cell_folders, send), covered in zip(cells, covers, strict=True):
        for sender in covered:
            mine = folders.setdefault(sender, {})
            for name, level in cell_folders.items():
                if mine.get(name) != RW:
                    mine[name] = level
            if send:
                senders.add(sender)
    return TokenPermissions(
        senders={
            sender: SenderPermissions(folders=mine, send=sender in senders)
            for sender, mine in folders.items()
            if mine or sender in senders
        }
    )


# ── what each tool needs, and what a refusal says ───────────────────────────


@dataclass(frozen=True)
class Need:
    """What a tool needs: in the token matrix, in the sender's column, and in
    the mail matrix, in the sender's row."""

    folder: str | None = None  # ro or rw on the call's folder; on Drafts for a draft
    target: str | None = None  # and on the folder a move goes to
    send: bool = False  # the bare word send
    mail: str | None = (
        None  # read: one other address on the message; send: every recipient
    )
    recipients: int = 0  # how many recipients a message needs at least


NEEDS: Mapping[str, Need] = {
    "list_folders": Need(),
    "list_recent": Need(folder=RO, mail=READ),
    "search": Need(folder=RO, mail=READ),
    "read": Need(folder=RO, mail=READ),
    "flag": Need(folder=RW, mail=READ),
    "move": Need(folder=RW, target=RW, mail=READ),
    "create_draft": Need(folder=RW, mail=SEND),
    "send": Need(send=True, mail=SEND, recipients=1),
}

_FILES = {"token": TOKEN_FILE, "mail": MAIL_FILE}


@dataclass(frozen=True)
class Refusal:
    """What an agent hears when a matrix refuses its call.

    One sentence, built only from what the call itself named and the one
    permission that is missing, then one fixed line naming the file that
    decides. Nothing else of either matrix goes in.
    """

    check: str  # "token" or "mail": the file that decides, and the audit line's check
    sentence: str

    def __str__(self) -> str:
        return (
            f"{self.sentence} The user can allow this in {_FILES[self.check]}; "
            "the server reads it at startup."
        )


def _no_folder(
    token: str, folder: str, level: str, sender: str | None = None
) -> Refusal:
    permission = "write" if level == RW else "read"
    whose = f" for {sender}" if sender else ""
    return Refusal(
        "token", f"Token '{token}' has no {permission} permission on {folder}{whose}."
    )


@dataclass(frozen=True)
class Addresses:
    """The addresses on a message, in lower case."""

    written_by: tuple[str, ...]  # From
    named: tuple[str, ...]  # every From, To, Cc and Bcc, as often as it is there
    delivered_to: tuple[str, ...] = ()  # Delivered-To and X-Original-To


@dataclass(frozen=True)
class Matrices:
    mail: MailMatrix
    tokens: TokenMatrix

    def _permissions(self, token: str) -> TokenPermissions:
        return self.tokens.permissions.get(token, _NO_TOKEN)

    def readers(self, token: str, folder: str) -> list[str]:
        """The senders `token` may read `folder` as."""
        return self._permissions(token).readers(folder)

    def _shows(self, sender: str, on: Addresses) -> bool:
        """Whether the mail matrix shows a message to `sender`.

        The sender is on it, and another address on it has `read` in the
        sender's row; or nobody else is on it and the sender wrote it, as with
        a fresh draft. Delivered-to only places the sender on the message.

        The sender's own address is another address only on mail it wrote to
        itself: however often a message from someone else names the sender,
        `read` for itself does not show it.

        A message delivered to the sender is one it received, so one that
        says it is from the sender and names nobody else is mail to itself,
        not a draft: From is easily forged, and a draft is never delivered.
        """
        others = [address for address in on.named if address != sender]
        wrote = sender in on.written_by
        received = (
            on.named.count(sender) > on.written_by.count(sender)
            or sender in on.delivered_to
        )
        if not (wrote or received):
            return False
        if wrote and received and READ in self.mail.grants(sender, sender):
            return True
        if not others:
            return wrote and not received
        return any(READ in self.mail.grants(sender, other) for other in others)

    def folder_refusals(
        self, tool: str, token: str, folder: str, target: str | None = None
    ) -> list[Refusal]:
        """What can be refused before the message is looked at: the folders."""
        need = NEEDS[tool]
        permissions = self._permissions(token)
        if need.folder and not permissions.readers(folder, need.folder):
            return [_no_folder(token, folder, need.folder)]
        if (
            need.target
            and target is not None
            and not permissions.readers(target, need.target)
        ):
            return [_no_folder(token, target, need.target)]
        return []

    def message_refusals(
        self,
        tool: str,
        token: str,
        folder: str,
        on: Addresses,
        target: str | None = None,
    ) -> list[Refusal]:
        """Empty when `token` may do what `tool` does to this message in `folder`."""
        need = NEEDS[tool]
        permissions = self._permissions(token)
        readers = permissions.readers(folder)
        seen_as = [sender for sender in readers if self._shows(sender, on)]
        if not seen_as:
            on_it = any(
                sender in on.named or sender in on.delivered_to for sender in readers
            )
            return [
                Refusal(
                    "mail" if on_it else "token",
                    f"Token '{token}' cannot see this message.",
                )
            ]
        if need.folder != RW:
            return []
        writers = [s for s in seen_as if permissions.sender(s).allows(folder, RW)]
        if not writers:
            return [_no_folder(token, folder, RW, seen_as[0])]
        if (
            need.target
            and target is not None
            and not any(permissions.sender(s).allows(target, RW) for s in writers)
        ):
            return [_no_folder(token, target, RW, writers[0])]
        return []

    def sees(self, token: str, folder: str, on: Addresses) -> bool:
        return not self.message_refusals("read", token, folder, on)

    def compose_refusals(
        self, tool: str, token: str, sender: str, recipients: Iterable[str]
    ) -> list[Refusal]:
        """Empty when `token` may send, or save a draft, as `sender` to every recipient."""
        need = NEEDS[tool]
        sender = sender.lower()
        permissions = self._permissions(token).sender(sender)
        refusals: list[Refusal] = []
        if need.send and not permissions.send:
            refusals.append(
                Refusal("token", f"Token '{token}' has no send permission on {sender}.")
            )
        if need.folder and not permissions.allows(DRAFTS, need.folder):
            refusals.append(_no_folder(token, DRAFTS, need.folder, sender))
        for recipient in recipients:
            if SEND not in self.mail.grants(sender, recipient):
                refusals.append(
                    Refusal(
                        "mail", f"Sender {sender} cannot send to {recipient.lower()}."
                    )
                )
                break
        return refusals

    def unread_refusals(
        self, token: str, folder: str, addresses: Iterable[str]
    ) -> list[Refusal]:
        """For a search that named whole addresses and found nothing to show:
        each sender the token reads `folder` as that has no `read` for one."""
        refusals: list[Refusal] = []
        for address in dict.fromkeys(address.lower() for address in addresses):
            for sender in self.readers(token, folder):
                if sender != address and READ not in self.mail.grants(sender, address):
                    refusals.append(
                        Refusal(
                            "mail",
                            f"Sender {sender} cannot read from {address} "
                            "or it doesn't exist.",
                        )
                    )
        return refusals

    def overview(self, token: str, folders: Sequence[str]) -> dict[str, object]:
        """What `token` may do, and nothing of any other token or sender: of
        `folders` the ones it may open, and per sender it has a value for, its
        folders, whether it may send, and that sender's row of the mail matrix."""
        permissions = self._permissions(token)
        senders = []
        for sender, mine in sorted(permissions.senders.items()):
            senders.append(
                {
                    "sender": sender,
                    "send": mine.send,
                    "folders": dict(sorted(mine.folders.items())),
                    "recipients": {
                        pattern: _join_grants(grants)
                        for pattern, grants in self.mail.row(sender).items()
                    },
                }
            )
        return {
            "folders": [folder for folder in folders if permissions.readers(folder)],
            "senders": senders,
        }

    def explain(self, token: str, sender: str, recipient: str) -> str:
        """What `check` prints: whether `token` may send as `sender` to `recipient`."""
        sender, recipient = sender.lower(), recipient.lower()
        if token not in self.tokens.permissions:
            return f"refused (token): there is no token '{token}'"
        if not self._permissions(token).sender(sender).send:
            return f"refused (token): '{token}' has no send permission on {sender}"
        if SEND not in self.mail.grants(sender, recipient):
            return f"refused (mail): {sender} cannot send to {recipient}"
        return f"allowed: '{token}' may send as {sender} to {recipient}"


# ── matrix show ─────────────────────────────────────────────────────────────


def _join_grants(grants: Iterable[str]) -> str:
    return "+".join(name for name in GRANTS if name in grants) or "-"


def render_mail_matrix(matrix: MailMatrix) -> str:
    rows = [[CORNER, *matrix.recipients]]
    for sender, row in sorted(matrix.grid.items()):
        rows.append(
            [sender]
            + [
                _join_grants(row.get(pattern, frozenset()))
                for pattern in matrix.recipients
            ]
        )
    return _table(rows)


def render_token_matrix(matrix: TokenMatrix) -> str:
    rows = [[TOKEN_CORNER, *matrix.columns]]
    for name, cells in sorted(matrix.cells.items()):
        row = [name]
        for folders, send in cells:
            parts = [f"{folder}:{level}" for folder, level in sorted(folders.items())]
            row.append("+".join([*parts, *([SEND] if send else [])]) or "-")
        rows.append(row)
    return _table(rows)


def _table(rows: list[list[str]]) -> str:
    widths = [max(len(row[i]) for row in rows) for i in range(len(rows[0]))]
    return "\n".join(
        "  ".join(
            cell.ljust(width) for cell, width in zip(row, widths, strict=True)
        ).rstrip()
        for row in rows
    )
