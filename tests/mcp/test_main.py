"""The command line: matrix show, check, and a refusal to start on a bad file."""

from __future__ import annotations

import contextlib
import io
import unittest

from proton_mcp.__main__ import main

from .helpers import MAIL, Files, with_row


class CommandLine(unittest.TestCase):
    def run_main(self, *args: str, mail: str = MAIL) -> tuple[int, str, str]:
        files = Files(mail=mail)
        self.addCleanup(files.cleanup)
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = main(
                ["--config", str(files.config), "--secrets", str(files.secrets), *args]
            )
        return code, out.getvalue(), err.getvalue()

    def test_show_mail(self) -> None:
        code, out, _ = self.run_main("matrix", "show", "mail")
        self.assertEqual(code, 0)
        self.assertEqual(
            out.splitlines()[0].split(),
            [
                "sender",
                "\\",
                "recipient",
                "partner@example.org",
                "*@example.com",
                "*",
            ],
        )
        self.assertEqual(
            out.splitlines()[1].split(), ["billing@example.com", "-", "read+send", "-"]
        )

    def test_show_token_hides_secrets(self) -> None:
        code, out, _ = self.run_main("matrix", "show", "token")
        self.assertEqual(code, 0)
        self.assertEqual(
            [line.split() for line in out.splitlines()],
            [
                [
                    "token",
                    "\\",
                    "sender",
                    "invoices@example.com",
                    "billing@example.com",
                ],
                ["accountant", "Drafts:rw+INBOX:rw+send", "INBOX:ro"],
                ["clerk", "-", "Archive:ro+Drafts:rw+INBOX:rw+send"],
                ["reader", "*:ro", "*:ro"],
                ["triage", "INBOX:rw+Trash:rw", "-"],
            ],
        )
        self.assertNotIn("aaaa", out)

    def test_check(self) -> None:
        self.assertEqual(
            self.run_main(
                "check", "accountant", "invoices@example.com", "a@example.com"
            )[:2],
            (
                0,
                "allowed: 'accountant' may send as invoices@example.com to a@example.com\n",
            ),
        )
        self.assertEqual(
            self.run_main(
                "check", "accountant", "invoices@example.com", "x@elsewhere.net"
            )[:2],
            (
                1,
                "refused (mail): invoices@example.com cannot send to x@elsewhere.net\n",
            ),
        )
        self.assertEqual(
            self.run_main("check", "triage", "invoices@example.com", "a@example.com")[
                :2
            ],
            (
                1,
                "refused (token): 'triage' has no send permission on invoices@example.com\n",
            ),
        )
        self.assertEqual(
            self.run_main("check", "accountant", "invoices", "x@elsewhere.net")[0], 2
        )

    def test_bad_file_names_where(self) -> None:
        code, _, err = self.run_main(
            "matrix",
            "show",
            "mail",
            mail=with_row(MAIL, "invoices@example.com", "to+cc, read, -"),
        )
        self.assertEqual(code, 2)
        self.assertIn(
            "mail-auth-matrix.csv: row 2, column 2: found 'to+cc': 'to', 'cc' and "
            "'bcc' are gone, write 'send' instead; allowed: read, send, read+send, "
            "'*' for both, '-' for none",
            err,
        )


if __name__ == "__main__":
    unittest.main()
