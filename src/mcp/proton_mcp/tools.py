"""What each MCP tool does, checked against the matrices, apart from the MCP wiring.

Every tool takes the token's name, resolved from the request by the
server, and validates its arguments before it reaches Bridge. Mail content
comes back marked as untrusted. There is no delete.

No tool carries a check of its own: each asks the matrices, which hold what
every tool needs. A token is only ever handed a message the matrices let it
see, and a refusal says nothing about a message they hide.
"""

from __future__ import annotations

import json
import re
from collections.abc import Callable, Sequence
from dataclasses import dataclass
from datetime import date
from typing import NoReturn, Protocol

from .audit import Audit
from .bridge import Fetched, PartlySent, quote
from .matrix import DRAFTS, NEEDS, Matrices, Refusal, normalize_address
from .mime import (
    build_message,
    message_addresses,
    new_message_id,
    parse_headers,
    parse_message,
)
from .untrusted import wrap

MAX_LIMIT = 100
MAX_RECIPIENTS = 50
MAX_SUBJECT = 998
MAX_BODY = 1_000_000
FLAGS = {"seen": "\\Seen", "flagged": "\\Flagged"}
# Above this many senders the IMAP search is not narrowed to them: the
# command would grow too long. Every hit is checked exactly either way.
MAX_NARROWED = 8
_CONTROL = re.compile(r"[\x00-\x1f\x7f]")


class ToolRefused(Exception):
    """A call the server refuses, with the reason the agent sees.

    `audited` is set once the refusal has its audit line, so a send or draft
    never logs one twice.
    """

    def __init__(
        self, message: str, *, check: str = "input", audited: bool = False
    ) -> None:
        super().__init__(message)
        self.check = check
        self.audited = audited


class Mailbox(Protocol):
    def list_folders(self) -> list[str]: ...
    def search(
        self,
        folder: str,
        criteria: Sequence[str],
        limit: int,
        keep: Callable[[Fetched], bool] | None = None,
    ) -> list[Fetched]: ...
    def fetch(self, folder: str, uid: int) -> Fetched | None: ...
    def store(self, folder: str, uid: int, flag: str, on: bool) -> None: ...
    def move(self, folder: str, uid: int, target: str) -> None: ...
    def append_draft(self, message, folder: str = DRAFTS) -> None: ...  # noqa: ANN001
    def send(self, message, sender: str, recipients: Sequence[str]) -> None: ...  # noqa: ANN001


# ── argument checks ─────────────────────────────────────────────────────────


def _folder(value: str, name: str = "folder") -> str:
    if (
        not isinstance(value, str)
        or not value.strip()
        or _CONTROL.search(value)
        or len(value) > 255
    ):
        raise ToolRefused(f"{name} must be a folder name, as list_folders gives it")
    return value


def _uid(value: int) -> int:
    if not isinstance(value, int) or isinstance(value, bool) or value < 1:
        raise ToolRefused(
            "uid must be a positive whole number, as list_recent and search give it"
        )
    return value


def _limit(value: int) -> int:
    if (
        not isinstance(value, int)
        or isinstance(value, bool)
        or not 1 <= value <= MAX_LIMIT
    ):
        raise ToolRefused(f"limit must be between 1 and {MAX_LIMIT}")
    return value


def _addresses(values: Sequence[str] | None, name: str) -> list[str]:
    if values is None:
        return []
    if isinstance(values, str) or len(values) > MAX_RECIPIENTS:
        raise ToolRefused(
            f"{name} must be a list of at most {MAX_RECIPIENTS} addresses"
        )
    result = []
    for value in values:
        address = normalize_address(value) if isinstance(value, str) else None
        if address is None:
            raise ToolRefused(
                f"{name}: '{value}' is not a plain address such as someone@example.com"
            )
        if address not in result:
            result.append(address)
    return result


def _text(value: str, name: str, maximum: int, single_line: bool) -> str:
    if not isinstance(value, str) or len(value) > maximum:
        raise ToolRefused(f"{name} must be text of at most {maximum} characters")
    if single_line and _CONTROL.search(value):
        raise ToolRefused(f"{name} must be a single line")
    return value


def _search_term(value: str | None, name: str) -> str | None:
    if value is None or value == "":
        return None
    try:
        return quote(_text(value, name, 200, single_line=True))
    except ValueError:
        raise ToolRefused(f"{name}: only printable ASCII can be searched for") from None


def _date(value: str | None, name: str) -> str | None:
    if not value:
        return None
    try:
        parsed = date.fromisoformat(value)
    except (TypeError, ValueError):
        raise ToolRefused(f"{name} must be a date such as 2026-12-05") from None
    return parsed.strftime("%d-%b-%Y")


def _summary(fetched: Fetched) -> dict[str, object]:
    return {
        "uid": fetched.uid,
        "flags": fetched.flags,
        "size": fetched.size,
        **parse_headers(fetched.data),
    }


def _narrowed(senders: Sequence[str]) -> list[str]:
    """IMAP search terms for "one of these senders is on the message".

    Only a first cut: IMAP matches substrings, so every hit is checked
    exactly afterwards. Nothing a token may see falls outside it, as a
    message only shows for a sender that is on it.
    """
    if not senders or len(senders) > MAX_NARROWED:
        return []
    terms = [
        [*key, quote(sender)]
        for sender in senders
        for key in (
            ["FROM"],
            ["TO"],
            ["CC"],
            ["BCC"],
            ["HEADER", "Delivered-To"],
            ["HEADER", "X-Original-To"],
        )
    ]
    *first, criteria = terms
    for term in reversed(first):
        criteria = ["OR", *term, *criteria]
    return criteria


@dataclass
class Tools:
    matrices: Matrices
    mailbox: Mailbox
    audit: Audit

    def _refuse(
        self,
        tool: str,
        token: str,
        refusals: Sequence[Refusal],
        message_id: str | None = None,
    ) -> NoReturn:
        """A matrix refused: one audit line, and what the agent hears. The
        token matrix's sentence comes first, and names the audit line's check."""
        self.audit.record(
            caller=token,
            tool=tool,
            result="refused",
            message_id=message_id,
            check=refusals[0].check,
        )
        raise ToolRefused(
            " ".join(str(refusal) for refusal in refusals),
            check=refusals[0].check,
            audited=True,
        )

    def _folder_checked(
        self,
        tool: str,
        token: str,
        folder: str,
        target: str | None = None,
        *,
        needs: str | None = None,
        message_id: str | None = None,
    ) -> str:
        """The folder, once the token matrix gives the token what `needs`
        needs on it: the tool itself, or `read` for the message a reply is to."""
        folder = _folder(folder)
        refusals = self.matrices.folder_refusals(needs or tool, token, folder, target)
        if refusals:
            self._refuse(tool, token, refusals, message_id)
        return folder

    def _message_checked(
        self,
        tool: str,
        token: str,
        folder: str,
        raw: bytes,
        target: str | None = None,
        *,
        needs: str | None = None,
        message_id: str | None = None,
    ) -> None:
        """Refuses unless the matrices let the token do this to the message."""
        refusals = self.matrices.message_refusals(
            needs or tool, token, folder, message_addresses(raw), target
        )
        if refusals:
            self._refuse(tool, token, refusals, message_id)

    def _visible(
        self, token: str, folder: str, criteria: Sequence[str], limit: int
    ) -> list[Fetched]:
        """The newest messages matching that the matrices let the token see."""
        narrowed = _narrowed(self.matrices.readers(token, folder))
        return self.mailbox.search(
            folder,
            [*narrowed, *criteria] or ["ALL"],
            limit,
            lambda fetched: self.matrices.sees(
                token, folder, message_addresses(fetched.data)
            ),
        )

    def _headers(self, folder: str, uid: int) -> bytes:
        """The headers of one message, as a list gives them."""
        found = self.mailbox.search(folder, ["UID", str(uid)], 1)
        if not found:
            raise ToolRefused(f"no message with uid {uid} in {folder}")
        return found[0].data

    # ── reading ─────────────────────────────────────────────────────────────

    def list_folders(self, token: str) -> str:
        return json.dumps(
            self.matrices.overview(token, self.mailbox.list_folders()),
            ensure_ascii=False,
        )

    def list_recent(self, token: str, folder: str = "INBOX", limit: int = 20) -> str:
        folder = self._folder_checked("list_recent", token, folder)
        messages = self._visible(token, folder, [], _limit(limit))
        return self._wrap_list(folder, messages)

    def search(
        self,
        token: str,
        folder: str = "INBOX",
        sender: str | None = None,
        recipient: str | None = None,
        subject: str | None = None,
        text: str | None = None,
        since: str | None = None,
        before: str | None = None,
        unseen: bool = False,
        limit: int = 20,
    ) -> str:
        folder = self._folder_checked("search", token, folder)
        criteria: list[str] = []
        for key, value, name in (
            ("FROM", sender, "sender"),
            ("TO", recipient, "recipient"),
            ("SUBJECT", subject, "subject"),
            ("TEXT", text, "text"),
        ):
            term = _search_term(value, name)
            if term:
                criteria += [key, term]
        for key, value, name in (
            ("SINCE", since, "since"),
            ("BEFORE", before, "before"),
        ):
            day = _date(value, name)
            if day:
                criteria += [key, day]
        if unseen:
            criteria.append("UNSEEN")
        messages = self._visible(token, folder, criteria, _limit(limit))
        if not messages:
            # Nothing to show for an address the call itself named: say which
            # sender has no read for it, without saying whether such mail exists.
            named = [
                address
                for address in (
                    normalize_address(value or "") for value in (sender, recipient)
                )
                if address
            ]
            refusals = self.matrices.unread_refusals(token, folder, named)
            if refusals:
                self._refuse("search", token, refusals)
        return self._wrap_list(folder, messages)

    def _wrap_list(self, folder: str, messages: list[Fetched]) -> str:
        summaries = [_summary(message) for message in messages]
        return (
            f"{len(summaries)} message(s) in {folder}, newest first, limited to "
            "what the matrices allow this token to see.\n"
            + wrap(json.dumps(summaries, ensure_ascii=False, indent=1))
        )

    def read(self, token: str, folder: str, uid: int) -> str:
        folder = self._folder_checked("read", token, folder)
        fetched = self.mailbox.fetch(folder, _uid(uid))
        if fetched is None:
            raise ToolRefused(f"no message with uid {uid} in {folder}")
        self._message_checked("read", token, folder, fetched.data)
        message = parse_message(fetched.data)
        message.update({"uid": fetched.uid, "flags": fetched.flags, "folder": folder})
        return wrap(json.dumps(message, ensure_ascii=False, indent=1))

    # ── changing ────────────────────────────────────────────────────────────

    def flag(
        self, token: str, folder: str, uid: int, flag: str, on: bool = True
    ) -> str:
        folder = self._folder_checked("flag", token, folder)
        if flag not in FLAGS:
            raise ToolRefused(f"flag must be one of: {', '.join(FLAGS)}")
        self._message_checked("flag", token, folder, self._headers(folder, _uid(uid)))
        self.mailbox.store(folder, uid, FLAGS[flag], bool(on))
        return f"{'set' if on else 'cleared'} {flag} on uid {uid} in {folder}"

    def move(self, token: str, folder: str, uid: int, target: str) -> str:
        target = _folder(target, "target")
        folder = self._folder_checked("move", token, folder, target)
        self._message_checked(
            "move", token, folder, self._headers(folder, _uid(uid)), target
        )
        self.mailbox.move(folder, uid, target)
        return f"moved uid {uid} from {folder} to {target}"

    # ── writing ─────────────────────────────────────────────────────────────

    def _compose(
        self,
        tool: str,
        token: str,
        sender: str,
        to: Sequence[str] | None,
        cc: Sequence[str] | None,
        bcc: Sequence[str] | None,
        subject: str,
        body: str,
        reply_folder: str | None,
        reply_uid: int | None,
    ):  # noqa: ANN202
        """Checks everything, then builds the message. Every refusal is audited."""
        message_ids: list[str] = []
        try:
            return self._checked(
                tool,
                token,
                sender,
                to,
                cc,
                bcc,
                subject,
                body,
                reply_folder,
                reply_uid,
                message_ids,
            )
        except ToolRefused as error:
            if not error.audited:
                self.audit.record(
                    caller=token,
                    tool=tool,
                    result="refused",
                    message_id=next(iter(message_ids), None),
                    check=error.check,
                )
            raise
        except Exception:
            # Bridge unreachable while reading the message replied to.
            self.audit.record(
                caller=token,
                tool=tool,
                result="failed",
                message_id=next(iter(message_ids), None),
            )
            raise

    def _checked(
        self,
        tool: str,
        token: str,
        sender: str,
        to: Sequence[str] | None,
        cc: Sequence[str] | None,
        bcc: Sequence[str] | None,
        subject: str,
        body: str,
        reply_folder: str | None,
        reply_uid: int | None,
        message_ids: list[str],
    ):  # noqa: ANN202
        """_compose's checks; the Message-ID goes into `message_ids` once made."""
        sender_address = normalize_address(sender) if isinstance(sender, str) else None
        if sender_address is None:
            raise ToolRefused(
                "sender must be a plain address such as someone@example.com"
            )
        recipients = {
            "to": _addresses(to, "to"),
            "cc": _addresses(cc, "cc"),
            "bcc": _addresses(bcc, "bcc"),
        }
        envelope = [*recipients["to"], *recipients["cc"], *recipients["bcc"]]
        if len(envelope) < NEEDS[tool].recipients:
            raise ToolRefused("a message needs at least one recipient")
        subject = _text(subject, "subject", MAX_SUBJECT, single_line=True)
        body = _text(body, "body", MAX_BODY, single_line=False)
        message_id = new_message_id(sender_address)
        message_ids.append(message_id)

        refusals = self.matrices.compose_refusals(tool, token, sender_address, envelope)
        if refusals:
            # The Message-ID is in the audit line: the agent gets the
            # sentence about its call and the closing line, nothing more.
            self._refuse(tool, token, refusals, message_id)

        in_reply_to = references = None
        if reply_uid is not None:
            # A reply also needs what seeing the message replied to needs.
            folder = self._folder_checked(
                tool,
                token,
                reply_folder or "INBOX",
                needs="read",
                message_id=message_id,
            )
            original = self.mailbox.fetch(folder, _uid(reply_uid))
            if original is None:
                raise ToolRefused(
                    f"no message with uid {reply_uid} in {folder} to reply to",
                    check="reply",
                )
            self._message_checked(
                tool,
                token,
                folder,
                original.data,
                needs="read",
                message_id=message_id,
            )
            parsed = parse_message(original.data)
            in_reply_to = parsed.get("message_id")
            references = parsed.get("references")

        message = build_message(
            sender=sender_address,
            to=recipients["to"],
            cc=recipients["cc"],
            bcc=recipients["bcc"],
            subject=subject,
            body=body,
            message_id=message_id,
            in_reply_to=in_reply_to,  # type: ignore[arg-type]
            references=references,  # type: ignore[arg-type]
            bcc_header=tool == "create_draft",
        )
        return message, message_id, sender_address, envelope

    def create_draft(
        self,
        token: str,
        sender: str,
        subject: str,
        body: str,
        to: Sequence[str] | None = None,
        cc: Sequence[str] | None = None,
        bcc: Sequence[str] | None = None,
        reply_folder: str | None = None,
        reply_uid: int | None = None,
    ) -> str:
        message, message_id, _, _ = self._compose(
            "create_draft",
            token,
            sender,
            to,
            cc,
            bcc,
            subject,
            body,
            reply_folder,
            reply_uid,
        )
        try:
            self.mailbox.append_draft(message, DRAFTS)
        except Exception:
            self.audit.record(
                caller=token,
                tool="create_draft",
                result="failed",
                message_id=message_id,
            )
            raise
        self.audit.record(
            caller=token,
            tool="create_draft",
            result="allowed",
            message_id=message_id,
        )
        return f"draft saved in {DRAFTS}, Message-ID {message_id}"

    def send(
        self,
        token: str,
        sender: str,
        subject: str,
        body: str,
        to: Sequence[str] | None = None,
        cc: Sequence[str] | None = None,
        bcc: Sequence[str] | None = None,
        reply_folder: str | None = None,
        reply_uid: int | None = None,
        acknowledged: bool = False,
    ) -> str:
        if acknowledged is not True:
            raise ToolRefused(
                "sending is final: show the user the message, then call send again with acknowledged=true"
            )
        message, message_id, sender_address, envelope = self._compose(
            "send", token, sender, to, cc, bcc, subject, body, reply_folder, reply_uid
        )
        try:
            self.mailbox.send(message, sender_address, envelope)
        except PartlySent as partly:
            # Sent all the same: the recipients Bridge took have it.
            self.audit.record(
                caller=token, tool="send", result="partial", message_id=message_id
            )
            return (
                f"sent, Message-ID {message_id}, but Bridge refused "
                f"{', '.join(partly.refused)}: the others have it, "
                "so don't send it again"
            )
        except Exception:
            self.audit.record(
                caller=token, tool="send", result="failed", message_id=message_id
            )
            raise
        self.audit.record(
            caller=token, tool="send", result="allowed", message_id=message_id
        )
        return f"sent, Message-ID {message_id}"
