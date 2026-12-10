"""IMAP and SMTP to Proton Mail Bridge, with its certificate pinned.

Bridge serves IMAP and SMTP on its own loopback, with a self-signed
certificate; the mail container relays them on mail:11143 and mail:11025,
on a network only it and this server share. The first connection stores that
certificate's SHA-256 in the state volume (trust on first use); every later
connection must present the same one, or it is closed before the
credentials are sent.

Every call opens its own connection and closes it again: simple, and
nothing is left half-selected between calls. Reads use EXAMINE (read-only)
and BODY.PEEK, so reading never marks a message as seen.
"""

from __future__ import annotations

import base64
import hashlib
import imaplib
import re
import smtplib
import ssl
from collections.abc import Callable, Iterator, Sequence
from contextlib import contextmanager, suppress
from dataclasses import dataclass
from email.message import EmailMessage
from pathlib import Path

HOST = "mail"
IMAP_PORT = 11143
SMTP_PORT = 11025

# Bcc, Delivered-To and X-Original-To are for the matrices, which decide by
# them whether a token may see a message; a summary never shows them.
SUMMARY_FIELDS = (
    "BODY.PEEK[HEADER.FIELDS (FROM TO CC BCC SUBJECT DATE MESSAGE-ID "
    "DELIVERED-TO X-ORIGINAL-TO)]"
)
# How many messages a filtered search reads at a time, while it looks for
# the newest ones a token may see: BATCH first, then twice as many each
# time up to MAX_BATCH, so a long walk back takes few round trips.
BATCH = 50
MAX_BATCH = 400


class BridgeError(RuntimeError):
    """Bridge refused, or answered something we cannot use."""


class PinMismatch(BridgeError):
    pass


class LoginRefused(BridgeError):
    """Proton Bridge refused the credentials in its secrets. Bridge also does
    so for its first seconds after a start, before it has loaded the account:
    the message says to retry first."""

    def __init__(self) -> None:
        super().__init__(
            "Proton Bridge refused the credentials in the proton_address and "
            "proton_bridge_password secrets. If Bridge just started, retry in a "
            "minute; if it still refuses, enter your Proton address and the "
            "generated Bridge password from stage 3, with ./install.sh"
        )


class MailRefused(BridgeError):
    """Bridge refused the whole message, saying why: nothing was sent."""

    def __init__(self, reason: bytes | str) -> None:
        if isinstance(reason, bytes):
            reason = reason.decode("utf-8", "replace")
        # "5.0.0 Error: ..." → "...": the enhanced status code says nothing more.
        reason = " ".join(reason.split())
        reason = re.sub(r"^\d\.\d{1,3}\.\d{1,3}\s+(Error:\s*)?", "", reason)
        super().__init__(f"Bridge refused the mail: {reason or 'no reason given'}")


class PartlySent(BridgeError):
    """Bridge took the message for some recipients and refused the others:
    those it took have it, so it must not be sent again."""

    def __init__(self, refused: Sequence[str]) -> None:
        super().__init__(f"Bridge refused {len(refused)} recipient(s)")
        self.refused = list(refused)


class Pin:
    """The SHA-256 of Bridge's certificate, stored on first use."""

    def __init__(self, path: Path | str) -> None:
        self.path = Path(path)

    def check(self, certificate: bytes | None) -> None:
        if not certificate:
            raise PinMismatch("Bridge presented no certificate")
        seen = hashlib.sha256(certificate).hexdigest()
        if not self.path.exists():
            self.path.parent.mkdir(parents=True, exist_ok=True)
            self.path.write_text(seen + "\n", encoding="ascii")
            return
        pinned = self.path.read_text(encoding="ascii").strip()
        if seen != pinned:
            raise PinMismatch(
                f"Bridge's certificate changed (sha256 {seen}, pinned {pinned}). "
                "If Bridge was set up again, delete the pin as root, whoever wrote "
                f"it: `docker compose run --rm --user 0 --entrypoint rm server {self.path}`, "
                "then restart."
            )


def tls_context() -> ssl.SSLContext:
    """TLS without the CA check: Bridge's certificate is self-signed, so Pin checks it instead."""
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    context.minimum_version = ssl.TLSVersion.TLSv1_2
    context.check_hostname = False
    # Not unverified: Pin.check compares the certificate with the pinned one
    # right after the handshake, before any credential is sent.
    context.verify_mode = ssl.CERT_NONE  # noqa: S503
    return context


# ── IMAP folder names: modified UTF-7 (RFC 3501, 5.1.3) ─────────────────────


def _b64_alphabet(data: str) -> str:
    return data.replace("/", ",")


def encode_folder(name: str) -> str:
    out: list[str] = []
    pending: list[str] = []

    def flush() -> None:
        if pending:
            raw = "".join(pending).encode("utf-16-be")
            out.append(
                "&" + _b64_alphabet(base64.b64encode(raw).decode().rstrip("=")) + "-"
            )
            pending.clear()

    for char in name:
        if 0x20 <= ord(char) <= 0x7E:
            flush()
            out.append("&-" if char == "&" else char)
        else:
            pending.append(char)
    flush()
    return "".join(out)


def decode_folder(name: str) -> str:
    def replace(match: re.Match[str]) -> str:
        chunk = match.group(1)
        if not chunk:
            return "&"
        chunk = chunk.replace(",", "/")
        chunk += "=" * (-len(chunk) % 4)
        return base64.b64decode(chunk).decode("utf-16-be")

    return re.sub(r"&([A-Za-z0-9+,]*)-", replace, name)


def quote(value: str) -> str:
    """An IMAP quoted string. Only printable ASCII: anything else is refused, not guessed."""
    if any(not 0x20 <= ord(char) <= 0x7E for char in value):
        raise ValueError("only printable ASCII is supported here")
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


_LIST_LINE = re.compile(rb'^\((?P<flags>[^)]*)\) (?:"[^"]*"|NIL) (?P<name>.+)$')
_UID = re.compile(rb"\bUID (\d+)")
_FLAGS = re.compile(rb"\bFLAGS \(([^)]*)\)")
_SIZE = re.compile(rb"\bRFC822\.SIZE (\d+)")


def _unquote(raw: bytes) -> str:
    text = raw.decode("ascii", "replace").strip()
    if len(text) >= 2 and text[0] == '"' and text[-1] == '"':
        text = text[1:-1].replace('\\"', '"').replace("\\\\", "\\")
    return text


def parse_list(lines: Sequence[bytes | tuple[bytes, bytes] | None]) -> list[str]:
    folders = []
    for line in lines:
        if isinstance(line, tuple):
            # A name sent as a literal: the prefix ends in {n}, the name follows.
            match = _LIST_LINE.match(line[0])
            if match and b"\\Noselect" not in match.group("flags"):
                folders.append(decode_folder(line[1].decode("ascii", "replace")))
            continue
        if not line:
            continue
        match = _LIST_LINE.match(line)
        if match and b"\\Noselect" not in match.group("flags"):
            folders.append(decode_folder(_unquote(match.group("name"))))
    return folders


@dataclass
class Fetched:
    uid: int
    flags: list[str]
    size: int | None
    data: bytes


def parse_fetch(
    response: Sequence[bytes | tuple[bytes, bytes] | None],
) -> list[Fetched]:
    """UID FETCH responses, one literal each: the metadata is in the prefix, and
    in what follows the literal when the server sends FLAGS after the body."""
    results: list[Fetched] = []
    items = list(response)
    for index, item in enumerate(items):
        if not isinstance(item, tuple):
            continue
        prefix, data = item
        tail = (
            items[index + 1]
            if index + 1 < len(items) and isinstance(items[index + 1], bytes)
            else b""
        )
        meta = prefix + b" " + (tail or b"")
        uid = _UID.search(meta)
        if uid is None:
            raise BridgeError("a FETCH response without a UID")
        flags = _FLAGS.search(meta)
        size = _SIZE.search(meta)
        results.append(
            Fetched(
                uid=int(uid.group(1)),
                flags=flags.group(1).decode().split() if flags else [],
                size=int(size.group(1)) if size else None,
                data=data,
            )
        )
    return results


def _ok(result: tuple[str, list], what: str) -> list:
    status, data = result
    if status != "OK":
        detail = b" ".join(part for part in data if isinstance(part, bytes)).decode(
            "utf-8", "replace"
        )
        raise BridgeError(f"{what} failed: {detail}")
    return data


class Bridge:
    def __init__(
        self,
        username: str,
        password: str,
        pin: Pin,
        host: str = HOST,
        imap_port: int = IMAP_PORT,
        smtp_port: int = SMTP_PORT,
    ) -> None:
        self._username = username
        self._password = password
        self._pin = pin
        self._host = host
        self._imap_port = imap_port
        self._smtp_port = smtp_port

    # ── IMAP ────────────────────────────────────────────────────────────────

    @contextmanager
    def imap(self) -> Iterator[imaplib.IMAP4]:
        connection = imaplib.IMAP4(self._host, self._imap_port, timeout=30)
        try:
            _ok(connection.starttls(ssl_context=tls_context()), "STARTTLS")
            self._pin.check(connection.sock.getpeercert(binary_form=True))
            try:
                _ok(connection.login(self._username, self._password), "LOGIN")
            except imaplib.IMAP4.error:
                raise LoginRefused from None
            yield connection
        finally:
            with suppress(imaplib.IMAP4.error, OSError):
                connection.logout()

    def _open(self, connection: imaplib.IMAP4, folder: str, readonly: bool) -> None:
        _ok(
            connection.select(quote(encode_folder(folder)), readonly=readonly),
            f"opening {folder}",
        )

    def list_folders(self) -> list[str]:
        with self.imap() as connection:
            return parse_list(_ok(connection.list(), "LIST"))

    def search(
        self,
        folder: str,
        criteria: Sequence[str],
        limit: int,
        keep: Callable[[Fetched], bool] | None = None,
    ) -> list[Fetched]:
        """The newest `limit` messages matching, newest first, by their headers.

        With `keep`, only the messages it accepts: the search walks from the
        newest back, a batch at a time, until it has `limit` of them.
        """
        with self.imap() as connection:
            self._open(connection, folder, readonly=True)
            data = _ok(connection.uid("SEARCH", *criteria), "SEARCH")
            uids = sorted((int(uid) for uid in b" ".join(data).split()), reverse=True)
            step = limit if keep is None else max(limit, BATCH)
            kept: list[Fetched] = []
            start = 0
            while start < len(uids):
                fetched = parse_fetch(
                    _ok(
                        connection.uid(
                            "FETCH",
                            ",".join(str(uid) for uid in uids[start : start + step]),
                            f"(UID FLAGS RFC822.SIZE {SUMMARY_FIELDS})",
                        ),
                        "FETCH",
                    )
                )
                for item in sorted(fetched, key=lambda item: item.uid, reverse=True):
                    if keep is None or keep(item):
                        kept.append(item)
                if keep is None or len(kept) >= limit:
                    break
                start += step
                step = max(step, min(step * 2, MAX_BATCH))
            return kept[:limit]

    def fetch(self, folder: str, uid: int) -> Fetched | None:
        with self.imap() as connection:
            self._open(connection, folder, readonly=True)
            fetched = parse_fetch(
                _ok(
                    connection.uid(
                        "FETCH", str(uid), "(UID FLAGS RFC822.SIZE BODY.PEEK[])"
                    ),
                    "FETCH",
                )
            )
            return fetched[0] if fetched else None

    def store(self, folder: str, uid: int, flag: str, on: bool) -> None:
        with self.imap() as connection:
            self._open(connection, folder, readonly=False)
            _ok(
                connection.uid(
                    "STORE", str(uid), "+FLAGS" if on else "-FLAGS", f"({flag})"
                ),
                "STORE",
            )

    def move(self, folder: str, uid: int, target: str) -> None:
        with self.imap() as connection:
            self._open(connection, folder, readonly=False)
            _ok(connection.uid("MOVE", str(uid), quote(encode_folder(target))), "MOVE")

    def append_draft(self, message: EmailMessage, folder: str = "Drafts") -> None:
        with self.imap() as connection:
            _ok(
                connection.append(
                    quote(encode_folder(folder)), "(\\Draft)", None, message.as_bytes()
                ),
                "APPEND",
            )

    # ── SMTP ────────────────────────────────────────────────────────────────

    def send(
        self, message: EmailMessage, sender: str, recipients: Sequence[str]
    ) -> None:
        with smtplib.SMTP(self._host, self._smtp_port, timeout=60) as connection:
            connection.ehlo()
            connection.starttls(context=tls_context())
            self._pin.check(connection.sock.getpeercert(binary_form=True))
            connection.ehlo()
            try:
                connection.login(self._username, self._password)
            except smtplib.SMTPAuthenticationError:
                raise LoginRefused from None
            try:
                refused = connection.send_message(
                    message, from_addr=sender, to_addrs=list(recipients)
                )
            except (smtplib.SMTPSenderRefused, smtplib.SMTPDataError) as error:
                raise MailRefused(error.smtp_error) from None
            except smtplib.SMTPRecipientsRefused as error:
                # Bridge's replies, which may name the addresses: they go to the
                # agent as a ToolError, which the SDK logs at INFO, below the
                # WARNING server.py holds its logger at.
                replies = {reply for _, reply in error.recipients.values()}
                raise MailRefused(b"; ".join(sorted(replies))) from None
            if refused:
                raise PartlySent(sorted(refused))
