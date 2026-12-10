"""Building outgoing messages and reading incoming ones.

Outgoing: From, To, Cc, Subject, Date and a Message-ID we make, plus
In-Reply-To and References for a reply. Never Reply-To or any header the
agent chooses. Bcc goes only into the SMTP envelope of a send, and into the
header of a draft, where the person who sends it needs to see it.

Incoming: the plain-text body (HTML reduced to text when there is none),
headers decoded, dates with their time zone, and attachments by name and
size only: their content is never handed to the agent. And the addresses on
a message, for the matrices to decide whether a token may see it.
"""

from __future__ import annotations

from collections.abc import Sequence
from datetime import UTC, datetime
from email import policy
from email.message import EmailMessage
from email.parser import BytesParser
from email.utils import format_datetime, getaddresses, make_msgid, parsedate_to_datetime
from html.parser import HTMLParser

from .matrix import Addresses

MAX_BODY_CHARS = 100_000


def new_message_id(sender: str) -> str:
    return make_msgid(domain=sender.rpartition("@")[2])


def build_message(
    *,
    sender: str,
    to: Sequence[str],
    cc: Sequence[str] = (),
    bcc: Sequence[str] = (),
    subject: str,
    body: str,
    message_id: str,
    in_reply_to: str | None = None,
    references: str | None = None,
    bcc_header: bool = False,
    now: datetime | None = None,
) -> EmailMessage:
    message = EmailMessage(policy=policy.SMTP)
    message["From"] = sender
    if to:
        message["To"] = ", ".join(to)
    if cc:
        message["Cc"] = ", ".join(cc)
    if bcc and bcc_header:
        message["Bcc"] = ", ".join(bcc)
    # The policy refuses a header value with a line break, so a subject
    # cannot smuggle in a header of its own.
    message["Subject"] = subject
    message["Date"] = format_datetime(now or datetime.now(UTC))
    message["Message-ID"] = message_id
    if in_reply_to:
        message["In-Reply-To"] = in_reply_to
        message["References"] = (
            f"{references} {in_reply_to}".strip() if references else in_reply_to
        )
    message.set_content(body)
    return message


class _TextFromHTML(HTMLParser):
    _SKIP = {"script", "style", "head", "title"}
    _BREAK = {
        "br",
        "p",
        "div",
        "li",
        "tr",
        "h1",
        "h2",
        "h3",
        "h4",
        "h5",
        "h6",
        "blockquote",
    }

    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.parts: list[str] = []
        self._skipping = 0

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        if tag in self._SKIP:
            self._skipping += 1
        elif tag in self._BREAK:
            self.parts.append("\n")

    def handle_endtag(self, tag: str) -> None:
        if tag in self._SKIP and self._skipping:
            self._skipping -= 1
        elif tag in self._BREAK:
            self.parts.append("\n")

    def handle_data(self, data: str) -> None:
        if not self._skipping:
            self.parts.append(data)


def html_to_text(html: str) -> str:
    parser = _TextFromHTML()
    parser.feed(html)
    parser.close()
    lines = [" ".join(line.split()) for line in "".join(parser.parts).splitlines()]
    text = "\n".join(lines)
    while "\n\n\n" in text:
        text = text.replace("\n\n\n", "\n\n")
    return text.strip()


def _date(value: str | None) -> str | None:
    if not value:
        return None
    try:
        parsed = parsedate_to_datetime(value)
    except (TypeError, ValueError):
        return None
    if parsed.tzinfo is None:
        # RFC 5322 "-0000": the time is UTC, its zone unknown.
        parsed = parsed.replace(tzinfo=UTC)
    return parsed.isoformat()


def _addresses(message: EmailMessage, name: str) -> list[str]:
    values = message.get_all(name, [])
    return [
        address
        for _, address in getaddresses([str(value) for value in values])
        if address
    ]


def message_addresses(raw: bytes) -> Addresses:
    """Who is on a message, from its headers: what the matrices check, never
    what the agent is handed."""
    message = BytesParser(policy=policy.default).parsebytes(raw, headersonly=True)

    def lower(name: str) -> tuple[str, ...]:
        return tuple(address.lower() for address in _addresses(message, name))

    written_by = lower("From")
    return Addresses(
        written_by=written_by,
        named=(*written_by, *lower("To"), *lower("Cc"), *lower("Bcc")),
        delivered_to=(*lower("Delivered-To"), *lower("X-Original-To")),
    )


def parse_headers(raw: bytes) -> dict[str, object]:
    """The summary of a message from its headers alone."""
    message = BytesParser(policy=policy.default).parsebytes(raw, headersonly=True)
    return {
        "from": _addresses(message, "From"),
        "to": _addresses(message, "To"),
        "cc": _addresses(message, "Cc"),
        "subject": str(message.get("Subject", "")),
        "date": _date(message.get("Date")),
        "message_id": str(message.get("Message-ID", "")).strip() or None,
    }


def parse_message(raw: bytes) -> dict[str, object]:
    message = BytesParser(policy=policy.default).parsebytes(raw)
    result = parse_headers(raw)
    result["references"] = str(message.get("References", "")).strip() or None
    plain = message.get_body(preferencelist=("plain",))
    html = message.get_body(preferencelist=("html",))
    body = ""
    if plain is not None:
        body = plain.get_content()
    elif html is not None:
        body = html_to_text(html.get_content())
    truncated = len(body) > MAX_BODY_CHARS
    result["body"] = body[:MAX_BODY_CHARS]
    result["body_truncated"] = truncated
    attachments = []
    for part in message.iter_attachments():
        payload = part.get_payload(decode=True) or b""
        attachments.append(
            {
                "filename": part.get_filename(),
                "content_type": part.get_content_type(),
                "size": len(payload),
            }
        )
    result["attachments"] = attachments
    return result
