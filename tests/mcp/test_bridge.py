"""The Bridge client's pieces that need no Bridge: pinning, folder names, IMAP
parsing, and what its SMTP refusals become."""

from __future__ import annotations

import smtplib
import tempfile
import unittest
from email.message import EmailMessage
from pathlib import Path
from unittest import mock

from proton_mcp.bridge import (
    Bridge,
    MailRefused,
    Pin,
    PinMismatch,
    decode_folder,
    encode_folder,
    parse_fetch,
    parse_list,
    quote,
)


class Pinning(unittest.TestCase):
    def setUp(self) -> None:
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.pin = Pin(Path(directory.name) / "state" / "bridge-cert.sha256")

    def test_trusts_the_first_and_only_that(self) -> None:
        self.pin.check(b"certificate one")
        self.assertTrue(self.pin.path.exists())
        self.pin.check(b"certificate one")
        with self.assertRaisesRegex(PinMismatch, "changed"):
            self.pin.check(b"certificate two")

    def test_no_certificate(self) -> None:
        with self.assertRaises(PinMismatch):
            self.pin.check(None)


class FolderNames(unittest.TestCase):
    def test_round_trip(self) -> None:
        for name in ("INBOX", "Folders/Werk", "Labels/Café & co", "日本"):
            self.assertEqual(decode_folder(encode_folder(name)), name)

    def test_rfc3501_example(self) -> None:
        self.assertEqual(
            decode_folder("~peter/mail/&U,BTFw-/&ZeVnLIqe-"), "~peter/mail/台北/日本語"
        )

    def test_quote(self) -> None:
        self.assertEqual(quote('a "b" \\c'), '"a \\"b\\" \\\\c"')
        with self.assertRaises(ValueError):
            quote("line\r\nbreak")


class Parsing(unittest.TestCase):
    def test_list(self) -> None:
        lines = [
            b'(\\HasNoChildren) "/" "INBOX"',
            b'(\\HasChildren \\Noselect) "/" "Folders"',
            b'(\\HasNoChildren) "/" "Folders/Caf&AOk-"',
            b"(\\HasNoChildren) NIL Sent",
            (b'(\\HasNoChildren) "/" {6}', b"Labels"),
        ]
        self.assertEqual(parse_list(lines), ["INBOX", "Folders/Café", "Sent", "Labels"])

    def test_fetch(self) -> None:
        response = [
            (
                b"1 (UID 41 FLAGS (\\Seen) RFC822.SIZE 900 BODY[HEADER.FIELDS (FROM)] {20}",
                b"From: a@example.org\r\n",
            ),
            b")",
            (b"2 (UID 42 BODY[] {5}", b"hello"),
            b" FLAGS (\\Flagged))",
        ]
        first, second = parse_fetch(response)
        self.assertEqual((first.uid, first.flags, first.size), (41, ["\\Seen"], 900))
        self.assertEqual(
            (second.uid, second.flags, second.data), (42, ["\\Flagged"], b"hello")
        )


class Searching(unittest.TestCase):
    """The search behind every list: newest first, and with `keep`, as far
    back as it takes to fill the limit."""

    def bridge(self, uids: list[int]) -> tuple[Bridge, list[str]]:
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        bridge = Bridge("a@example.com", "p", Pin(Path(folder.name) / "pin"))
        fetches: list[str] = []

        def uid(command: str, *arguments: str) -> tuple[str, list]:
            if command == "SEARCH":
                return "OK", [" ".join(str(uid) for uid in uids).encode()]
            fetches.append(arguments[0])
            response: list = []
            for number in arguments[0].split(","):
                response += [
                    (
                        f"1 (UID {number} FLAGS () BODY[HEADER.FIELDS (FROM)] {{4}}".encode(),
                        b"x\r\n\r\n",
                    ),
                    b")",
                ]
            return "OK", response

        connection = mock.Mock()
        connection.select.return_value = ("OK", [b"1"])
        connection.uid.side_effect = uid
        opened = mock.patch.object(Bridge, "imap")
        opened.start().return_value.__enter__.return_value = connection
        self.addCleanup(opened.stop)
        return bridge, fetches

    def test_the_newest_first(self) -> None:
        bridge, fetches = self.bridge([3, 1, 2, 5, 4])
        self.assertEqual(
            [item.uid for item in bridge.search("INBOX", ["ALL"], 2)], [5, 4]
        )
        self.assertEqual(fetches, ["5,4"])

    def test_keep_walks_back_until_the_limit_is_filled(self) -> None:
        bridge, fetches = self.bridge(list(range(1, 121)))
        found = bridge.search("INBOX", ["ALL"], 2, lambda item: item.uid % 60 == 0)
        self.assertEqual([item.uid for item in found], [120, 60])
        # Fifty, then a hundred: the batch doubles as the walk goes back.
        self.assertEqual([len(batch.split(",")) for batch in fetches], [50, 70])

    def test_keep_reads_bigger_batches_up_to_a_cap(self) -> None:
        bridge, fetches = self.bridge(list(range(1, 1001)))
        self.assertEqual(bridge.search("INBOX", ["ALL"], 5, lambda item: False), [])
        self.assertEqual(
            [len(batch.split(",")) for batch in fetches], [50, 100, 200, 400, 250]
        )

    def test_keep_that_accepts_nothing(self) -> None:
        bridge, _ = self.bridge([1, 2, 3])
        self.assertEqual(bridge.search("INBOX", ["ALL"], 5, lambda item: False), [])

    def test_an_empty_folder(self) -> None:
        bridge, fetches = self.bridge([])
        self.assertEqual(bridge.search("INBOX", ["ALL"], 5, lambda item: True), [])
        self.assertEqual(fetches, [])


class SendRefusals(unittest.TestCase):
    """What Bridge's SMTP refusals become: MailRefused, with Bridge's reason."""

    def refusal(self, error: Exception) -> str:
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        bridge = Bridge("a@example.com", "p", Pin(Path(folder.name) / "pin"))
        with mock.patch("proton_mcp.bridge.smtplib.SMTP") as smtp:
            connection = smtp.return_value.__enter__.return_value
            connection.sock.getpeercert.return_value = b"certificate"
            connection.send_message.side_effect = error
            with self.assertRaises(MailRefused) as caught:
                bridge.send(EmailMessage(), "a@example.com", ["b@example.com"])
        return str(caught.exception)

    def test_a_refused_sender(self) -> None:
        self.assertEqual(
            self.refusal(
                smtplib.SMTPSenderRefused(
                    554, b"5.0.0 Error: invalid return path", "a@example.com"
                )
            ),
            "Bridge refused the mail: invalid return path",
        )

    def test_refused_data(self) -> None:
        self.assertEqual(
            self.refusal(
                smtplib.SMTPDataError(
                    554, b"5.0.0 Error: The sender or recipient address is not valid."
                )
            ),
            "Bridge refused the mail: The sender or recipient address is not valid.",
        )

    def test_every_recipient_refused(self) -> None:
        self.assertEqual(
            self.refusal(
                smtplib.SMTPRecipientsRefused(
                    {
                        "b@example.com": (550, b"5.1.1 no such user"),
                        "c@example.com": (550, b"5.1.1 no such user"),
                    }
                )
            ),
            "Bridge refused the mail: no such user",
        )


if __name__ == "__main__":
    unittest.main()
