"""Building outgoing messages and reading incoming ones."""

from __future__ import annotations

import unittest
from datetime import UTC, datetime
from email.message import EmailMessage

from proton_mcp.mime import (
    build_message,
    html_to_text,
    new_message_id,
    parse_headers,
    parse_message,
)


def compose(**overrides) -> EmailMessage:  # noqa: ANN003
    arguments = {
        "sender": "agent@example.com",
        "to": ["a@example.com"],
        "cc": ["c@example.com"],
        "bcc": ["b@example.com"],
        "subject": "Hello",
        "body": "Body text",
        "message_id": "<id-1@example.com>",
        "now": datetime(2026, 12, 5, 12, 0, tzinfo=UTC),
    }
    arguments.update(overrides)
    return build_message(**arguments)


class Building(unittest.TestCase):
    def test_headers(self) -> None:
        message = compose()
        self.assertEqual(message["From"], "agent@example.com")
        self.assertEqual(message["To"], "a@example.com")
        self.assertEqual(message["Cc"], "c@example.com")
        self.assertEqual(message["Message-ID"], "<id-1@example.com>")
        self.assertIsNone(message["Reply-To"])
        self.assertIsNone(message["Bcc"], "a send keeps Bcc in the envelope only")

    def test_draft_keeps_bcc_header(self) -> None:
        self.assertEqual(compose(bcc_header=True)["Bcc"], "b@example.com")

    def test_reply_threading(self) -> None:
        message = compose(
            in_reply_to="<orig@example.org>", references="<first@example.org>"
        )
        self.assertEqual(message["In-Reply-To"], "<orig@example.org>")
        self.assertEqual(
            message["References"], "<first@example.org> <orig@example.org>"
        )

    def test_subject_cannot_add_a_header(self) -> None:
        with self.assertRaises(ValueError):
            compose(subject="Hi\r\nBcc: evil@example.net")

    def test_message_id_uses_the_sender_domain(self) -> None:
        self.assertTrue(new_message_id("agent@example.com").endswith("@example.com>"))


class Reading(unittest.TestCase):
    def test_plain_body_and_attachments(self) -> None:
        message = EmailMessage()
        message["From"] = "Someone <someone@example.org>"
        message["To"] = "agent@example.com"
        message["Subject"] = "Report"
        message["Date"] = "Fri, 04 Dec 2026 10:00:00 +0100"
        message["Message-ID"] = "<m1@example.org>"
        message.set_content("Plain text")
        message.add_alternative("<p>HTML text</p>", subtype="html")
        message.add_attachment(
            b"12345", maintype="application", subtype="pdf", filename="report.pdf"
        )
        parsed = parse_message(message.as_bytes())
        self.assertEqual(parsed["from"], ["someone@example.org"])
        self.assertEqual(parsed["body"].strip(), "Plain text")
        self.assertEqual(parsed["date"], "2026-12-04T10:00:00+01:00")
        self.assertEqual(
            parsed["attachments"],
            [{"filename": "report.pdf", "content_type": "application/pdf", "size": 5}],
        )

    def test_html_only(self) -> None:
        message = EmailMessage()
        message["Subject"] = "x"
        message.set_content(
            "<html><head><style>p{}</style></head><body><p>One</p><p>Two &amp; three</p><script>x()</script></body></html>",
            subtype="html",
        )
        self.assertEqual(
            parse_message(message.as_bytes())["body"], "One\n\nTwo & three"
        )

    def test_headers_only(self) -> None:
        raw = b"From: a@example.org\r\nSubject: =?utf-8?q?Caf=C3=A9?=\r\nDate: Fri, 04 Dec 2026 10:00:00 -0000\r\n\r\n"
        parsed = parse_headers(raw)
        self.assertEqual(parsed["subject"], "Café")
        self.assertEqual(parsed["date"], "2026-12-04T10:00:00+00:00")

    def test_html_to_text(self) -> None:
        self.assertEqual(html_to_text("<div>a<br>b</div>"), "a\nb")


if __name__ == "__main__":
    unittest.main()
