"""The two authorization matrices: loading, refusing bad files, and what they allow."""

from __future__ import annotations

import unittest

from proton_mcp.matrix import (
    READ,
    RO,
    RW,
    SEND,
    Addresses,
    MatrixError,
    normalize_address,
)

from .helpers import CLOSING, MAIL, SECRETS, TOKENS, matrices, with_row

OLD_MAIL = """sender \\ recipient, *@example.com, partner@example.org
agent@example.com,  to+cc,         to
"""

OLD_TOKENS = """token,      senders,              folders
accountant, invoices@example.com, INBOX+Archive
"""


class Loading(unittest.TestCase):
    def assert_refused(self, *fragments: str, **files: str) -> MatrixError:
        with self.assertRaises(MatrixError) as caught:
            matrices(**files)
        for fragment in fragments:
            self.assertIn(fragment, str(caught.exception))
        return caught.exception

    def test_loads_the_example(self) -> None:
        loaded = matrices()
        self.assertEqual(
            set(loaded.tokens.permissions), {"accountant", "triage", "reader", "clerk"}
        )
        self.assertIn("invoices@example.com", loaded.mail)
        self.assertEqual(
            loaded.mail.recipients, ("partner@example.org", "*@example.com", "*")
        )

    def test_semicolon_anywhere(self) -> None:
        error = self.assert_refused(
            "';' is not allowed",
            mail=with_row(MAIL, "invoices@example.com", "read;send, -, -"),
        )
        self.assertEqual(error.row, 2)

    # ── the mail matrix ─────────────────────────────────────────────────────

    def test_wrong_corner_cell(self) -> None:
        error = self.assert_refused(
            "found 'from'",
            "allowed: 'sender \\ recipient'",
            mail=MAIL.replace("sender \\ recipient", "from"),
        )
        self.assertEqual((error.row, error.column), (1, 1))

    def test_unknown_mail_cell(self) -> None:
        error = self.assert_refused(
            "mail-auth-matrix.csv: row 3, column 3",
            "found 'read+reply'",
            "allowed: read, send, read+send, '*' for both, '-' for none",
            mail=with_row(MAIL, "billing@example.com", "-, read+reply, -"),
        )
        self.assertEqual((error.row, error.column), (3, 3))

    def test_the_old_mail_cells_are_refused_with_what_to_write(self) -> None:
        error = self.assert_refused(
            "found 'to+cc'",
            "'to', 'cc' and 'bcc' are gone, write 'send' instead",
            "allowed: read, send, read+send",
            mail=OLD_MAIL,
            tokens="token \\ sender\n",
            secrets="",
        )
        self.assertEqual((error.row, error.column), (2, 2))

    def test_a_mail_value_twice(self) -> None:
        self.assert_refused(
            "found 'read+read'",
            mail=with_row(MAIL, "invoices@example.com", "read+read, read, -"),
        )

    def test_ragged_row(self) -> None:
        self.assert_refused(
            "has 3 cells, the header has 4", mail=MAIL + "x@example.com, read, send\n"
        )

    def test_duplicate_sender(self) -> None:
        self.assert_refused(
            "sender 'Invoices@example.com' appears twice",
            mail=MAIL + "Invoices@example.com, read, -, -\n",
        )

    def test_duplicate_recipient(self) -> None:
        self.assert_refused(
            "recipient 'PARTNER@example.org' appears twice",
            mail=MAIL.replace("*@example.com, *", "*@example.com, PARTNER@example.org"),
        )

    def test_recipient_that_is_no_pattern(self) -> None:
        error = self.assert_refused(
            "found '*.example.com'",
            "allowed: an address, '*@domain', '*' for everyone",
            mail=MAIL.replace("*@example.com", "*.example.com"),
        )
        self.assertEqual((error.row, error.column), (1, 3))

    def test_sender_that_is_no_address(self) -> None:
        self.assert_refused(
            "found 'billing'",
            "allowed: an address",
            mail=MAIL + "billing, read, -, -\n",
        )

    def test_sender_that_is_a_pattern(self) -> None:
        # *@domain is for a column: as a row it would match nobody.
        self.assert_refused(
            "found '*@example.com'",
            "allowed: an address",
            mail=MAIL + "*@example.com, read, -, -\n",
        )

    # ── the token matrix ────────────────────────────────────────────────────

    def test_the_old_token_layout_is_refused_with_what_to_write(self) -> None:
        error = self.assert_refused(
            "token-auth-matrix.csv: row 1, column 1",
            "found 'token'",
            "the token,senders,folders layout is gone",
            "INBOX:ro+Drafts:rw+send",
            "allowed: 'token \\ sender'",
            tokens=OLD_TOKENS,
        )
        self.assertEqual((error.row, error.column), (1, 1))

    def test_column_that_is_no_mail_matrix_row(self) -> None:
        error = self.assert_refused(
            "found 'nobody@example.com'",
            "not a row of the mail matrix",
            "allowed: a sender of the mail matrix, '*@domain'",
            tokens=TOKENS.replace("billing@example.com", "nobody@example.com"),
        )
        self.assertEqual((error.row, error.column), (1, 3))

    def test_domain_column_matching_no_row(self) -> None:
        error = self.assert_refused(
            "found '*@example.net'",
            "matches no row of the mail matrix",
            tokens=TOKENS.replace("billing@example.com", "*@example.net"),
        )
        self.assertEqual((error.row, error.column), (1, 3))

    def test_a_bare_star_is_no_sender_column(self) -> None:
        self.assert_refused(
            "found '*'",
            "not a row of the mail matrix",
            tokens=TOKENS.replace("billing@example.com", "*"),
        )

    def test_duplicate_column(self) -> None:
        self.assert_refused(
            "sender 'INVOICES@example.com' appears twice",
            tokens=TOKENS.replace("billing@example.com", "INVOICES@example.com"),
        )

    def test_bad_token_cells(self) -> None:
        allowed = (
            "allowed: folder:ro, folder:rw, '*:ro' or '*:rw' for every folder, "
            "and send, joined with '+'; '-' for none"
        )
        for cell, why in (
            ("INBOX", "'INBOX' has no ':ro' or ':rw'"),
            ("*", "'*' has no ':ro' or ':rw'"),
            ("INBOX:read", "'INBOX:read' ends in neither ':ro' nor ':rw'"),
            (":rw", "':rw' names no folder"),
            ("a:b:rw", "a folder name cannot hold '+', ',' or ':', as 'a:b' does"),
            ("My+Folder:rw", "'My' has no ':ro' or ':rw'"),
            ("INBOX:ro+inbox:rw", "folder 'inbox' twice"),
            ("send+send", "'send' twice"),
            ("INBOX:ro+", "an empty value next to a '+'"),
            (
                "reply",
                "'reply' has no ':ro' or ':rw'; 'send' is the only word without one",
            ),
        ):
            with self.subTest(cell=cell):
                error = self.assert_refused(
                    f"found '{cell}'",
                    why,
                    allowed,
                    tokens=with_row(TOKENS, "triage", f"{cell}, -"),
                )
                self.assertEqual((error.row, error.column), (3, 2))

    def test_comma_in_a_folder_name(self) -> None:
        self.assert_refused(
            "found 'a,b:rw'",
            "a folder name cannot hold '+', ',' or ':', as 'a,b' does",
            tokens=TOKENS.replace("triage,", 'triage,"a,b:rw",-\nignored,').replace(
                "ignored,         INBOX:rw+Trash:rw,       -\n", ""
            ),
        )

    def test_ragged_token_row(self) -> None:
        self.assert_refused(
            "has 2 cells, the header has 3",
            tokens=with_row(TOKENS, "triage", "INBOX:rw"),
        )

    def test_token_name(self) -> None:
        self.assert_refused(
            "found 'Triage'",
            "allowed: a-z, 0-9, '-' and '_'",
            tokens=TOKENS.replace("triage", "Triage"),
        )

    def test_token_without_secret(self) -> None:
        self.assert_refused(
            "token 'reader' has no secret", secrets=SECRETS.replace("reader=", "other=")
        )

    def test_secret_without_row(self) -> None:
        self.assert_refused(
            "secret 'spare' has no row",
            secrets=SECRETS + "spare=ssssssssssssssssssssssssssssssssssss\n",
        )

    def test_short_secret(self) -> None:
        self.assert_refused(
            "shorter than 32", secrets=SECRETS.replace("r" * 40, "short")
        )

    def test_error_never_shows_a_secret(self) -> None:
        error = self.assert_refused(
            "appears twice", secrets=SECRETS + "reader=" + "z" * 40 + "\n"
        )
        self.assertNotIn("z" * 40, str(error))

    def test_no_sender_columns_yet(self) -> None:
        loaded = matrices(
            tokens="token \\ sender\naccountant\n",
            secrets=SECRETS.splitlines()[0] + "\n",
        )
        self.assertEqual(loaded.tokens.permissions["accountant"].senders, {})


class MailMatrix(unittest.TestCase):
    def setUp(self) -> None:
        self.mail = matrices().mail

    def test_matching_columns_add_up(self) -> None:
        # partner: its own column, and '*'.
        self.assertEqual(
            self.mail.grants("invoices@example.com", "partner@example.org"),
            frozenset({READ, SEND}),
        )
        # billing: '-' for partner, and nothing in '*'.
        self.assertEqual(
            self.mail.grants("billing@example.com", "partner@example.org"), frozenset()
        )

    def test_star_column_is_everyone(self) -> None:
        self.assertEqual(
            self.mail.grants("invoices@example.com", "someone@elsewhere.net"),
            frozenset({READ}),
        )
        self.assertEqual(
            self.mail.grants("billing@example.com", "someone@elsewhere.net"),
            frozenset(),
        )

    def test_star_cell_is_both(self) -> None:
        mail = matrices(mail=with_row(MAIL, "billing@example.com", "*, -, -")).mail
        self.assertEqual(
            mail.grants("billing@example.com", "partner@example.org"),
            frozenset({READ, SEND}),
        )

    def test_case_does_not_matter(self) -> None:
        self.assertEqual(
            self.mail.grants("BILLING@example.com", "A@EXAMPLE.COM"),
            frozenset({READ, SEND}),
        )

    def test_subdomain_does_not_match(self) -> None:
        self.assertEqual(
            self.mail.grants("billing@example.com", "a@mail.example.com"), frozenset()
        )

    def test_unknown_sender_has_nothing(self) -> None:
        self.assertEqual(
            self.mail.grants("nobody@example.com", "a@example.com"), frozenset()
        )


class TokenMatrix(unittest.TestCase):
    def setUp(self) -> None:
        self.tokens = matrices().tokens.permissions

    def test_folders_per_sender(self) -> None:
        accountant = self.tokens["accountant"]
        invoices = accountant.sender("invoices@example.com")
        billing = accountant.sender("billing@example.com")
        self.assertEqual((invoices.access("INBOX"), billing.access("INBOX")), (RW, RO))
        self.assertEqual(
            (invoices.access("Drafts"), billing.access("Drafts")), (RW, None)
        )
        self.assertTrue(invoices.allows("INBOX", RO))
        self.assertFalse(billing.allows("INBOX", RW))

    def test_inbox_is_case_insensitive_and_nothing_else(self) -> None:
        clerk = self.tokens["clerk"].sender("billing@example.com")
        self.assertEqual(clerk.access("inbox"), RW)
        self.assertEqual(clerk.access("Archive"), RO)
        self.assertIsNone(clerk.access("archive"))

    def test_dash_is_nothing(self) -> None:
        self.assertNotIn("billing@example.com", self.tokens["triage"].senders)
        self.assertEqual(
            self.tokens["triage"].readers("INBOX"), ["invoices@example.com"]
        )

    def test_star_is_every_folder_and_never_send(self) -> None:
        reader = self.tokens["reader"]
        for sender in ("invoices@example.com", "billing@example.com"):
            self.assertEqual(reader.sender(sender).access("Anything"), RO)
            self.assertFalse(reader.sender(sender).send)
        loaded = matrices(tokens=with_row(TOKENS, "reader", "*:rw, *:rw"))
        self.assertFalse(
            loaded.tokens.permissions["reader"].sender("invoices@example.com").send
        )

    def test_star_combines_with_named_folders(self) -> None:
        loaded = matrices(tokens=with_row(TOKENS, "reader", "*:ro+INBOX:rw, -"))
        reader = loaded.tokens.permissions["reader"].sender("invoices@example.com")
        self.assertEqual((reader.access("INBOX"), reader.access("Sent")), (RW, RO))

    def test_send_is_per_sender(self) -> None:
        accountant = self.tokens["accountant"]
        self.assertTrue(accountant.sender("invoices@example.com").send)
        self.assertFalse(accountant.sender("billing@example.com").send)

    def test_domain_column_is_every_row_of_that_domain_and_adds_up(self) -> None:
        loaded = matrices(
            mail=MAIL + "x@example.org, -, -, -\n",
            tokens="token \\ sender, *@EXAMPLE.com, billing@example.com\n"
            "accountant, INBOX:ro+send, INBOX:rw+Drafts:rw\n",
            secrets=SECRETS.splitlines()[0] + "\n",
        )
        accountant = loaded.tokens.permissions["accountant"]
        self.assertEqual(
            set(accountant.senders), {"invoices@example.com", "billing@example.com"}
        )
        # send in a *@domain column holds for every row of that domain.
        self.assertTrue(accountant.sender("invoices@example.com").send)
        self.assertTrue(accountant.sender("billing@example.com").send)
        # rw in the exact column beats ro in the domain column.
        self.assertEqual(accountant.sender("billing@example.com").access("INBOX"), RW)
        self.assertEqual(accountant.sender("invoices@example.com").access("INBOX"), RO)
        self.assertFalse(accountant.sender("x@example.org"))


def on(sender: str, *to: str, delivered: tuple[str, ...] = ()) -> Addresses:
    return Addresses(written_by=(sender,), named=(sender, *to), delivered_to=delivered)


class Seeing(unittest.TestCase):
    def setUp(self) -> None:
        self.matrices = matrices()

    def sees(self, token: str, addresses: Addresses, folder: str = "INBOX") -> bool:
        return self.matrices.sees(token, folder, addresses)

    def test_both_ways(self) -> None:
        self.assertTrue(
            self.sees("clerk", on("colleague@example.com", "billing@example.com"))
        )
        self.assertTrue(
            self.sees("clerk", on("billing@example.com", "colleague@example.com"))
        )

    def test_the_sender_in_any_field_and_one_other_with_read(self) -> None:
        # billing in Cc; someone@example.org has no read, colleague has.
        self.assertTrue(
            self.sees(
                "clerk",
                on(
                    "someone@example.org",
                    "colleague@example.com",
                    "billing@example.com",
                ),
            )
        )

    def test_no_other_address_with_read(self) -> None:
        self.assertFalse(
            self.sees("clerk", on("someone@example.org", "billing@example.com"))
        )

    def test_the_sender_must_be_on_it(self) -> None:
        self.assertFalse(
            self.sees("clerk", on("colleague@example.com", "other@example.com"))
        )

    def test_delivered_to_places_the_sender_and_is_no_other_address(self) -> None:
        delivered = ("billing@example.com",)
        self.assertTrue(
            self.sees(
                "clerk",
                on("colleague@example.com", "list@example.net", delivered=delivered),
            )
        )
        self.assertFalse(
            self.sees(
                "clerk",
                on("someone@example.org", "list@example.net", delivered=delivered),
            )
        )
        # read for itself does not show mail that only reached it.
        self.assertFalse(
            self.sees(
                "clerk",
                Addresses(written_by=(), named=(), delivered_to=delivered),
            )
        )

    def test_a_fresh_draft_shows(self) -> None:
        self.assertTrue(self.sees("clerk", on("billing@example.com"), "Drafts"))

    def test_mail_to_self_needs_read_on_itself(self) -> None:
        to_self = on("billing@example.com", "billing@example.com")
        self.assertTrue(self.sees("clerk", to_self))
        without = matrices(mail=with_row(MAIL, "billing@example.com", "-, send, -"))
        self.assertFalse(without.sees("clerk", "INBOX", to_self))

    def test_delivered_mail_from_the_sender_alone_is_no_draft(self) -> None:
        # From is easily forged: a message delivered to the sender that names
        # nobody else is mail to itself, and needs read for itself.
        billing = "billing@example.com"
        delivered = on(billing, delivered=(billing,))
        self.assertTrue(self.sees("clerk", delivered))
        without = matrices(mail=with_row(MAIL, billing, "-, send, -"))
        self.assertFalse(without.sees("clerk", "INBOX", delivered))
        # A draft is never delivered, and still shows.
        self.assertTrue(without.sees("clerk", "Drafts", on(billing)))

    def test_the_sender_named_twice_is_no_other_address(self) -> None:
        # read for itself shows mail the sender wrote to itself, never mail
        # from someone else that names the sender more than once.
        outsider = on(
            "someone@example.org", "billing@example.com", "billing@example.com"
        )
        self.assertFalse(self.sees("clerk", outsider))
        only_named = Addresses(
            written_by=(), named=("billing@example.com", "billing@example.com")
        )
        self.assertFalse(self.sees("clerk", only_named))

    def test_mail_to_self_with_someone_else_on_it(self) -> None:
        also = on("billing@example.com", "billing@example.com", "someone@example.org")
        self.assertTrue(self.sees("clerk", also))
        without = matrices(mail=with_row(MAIL, "billing@example.com", "-, send, -"))
        self.assertFalse(without.sees("clerk", "INBOX", also))

    def test_the_folder_is_per_sender(self) -> None:
        # accountant has Drafts for invoices only.
        self.assertTrue(self.sees("accountant", on("invoices@example.com"), "Drafts"))
        self.assertFalse(self.sees("accountant", on("billing@example.com"), "Drafts"))

    def test_unknown_token_sees_nothing(self) -> None:
        self.assertFalse(
            self.sees("nobody", on("colleague@example.com", "billing@example.com"))
        )


class Refusals(unittest.TestCase):
    def setUp(self) -> None:
        self.matrices = matrices()

    def test_compose_both_matrices_token_first(self) -> None:
        refusals = self.matrices.compose_refusals(
            "send", "triage", "billing@example.com", ["someone@example.org"]
        )
        self.assertEqual([refusal.check for refusal in refusals], ["token", "mail"])
        self.assertEqual(
            [str(refusal) for refusal in refusals],
            [
                "Token 'triage' has no send permission on billing@example.com."
                + CLOSING["token"],
                "Sender billing@example.com cannot send to someone@example.org."
                + CLOSING["mail"],
            ],
        )

    def test_only_the_first_recipient_without_send_is_named(self) -> None:
        refusals = self.matrices.compose_refusals(
            "send",
            "clerk",
            "billing@example.com",
            ["a@example.com", "x@elsewhere.net", "y@elsewhere.net"],
        )
        self.assertEqual(
            [refusal.sentence for refusal in refusals],
            ["Sender billing@example.com cannot send to x@elsewhere.net."],
        )

    def test_explain(self) -> None:
        self.assertEqual(
            self.matrices.explain("clerk", "Billing@example.com", "A@example.com"),
            "allowed: 'clerk' may send as billing@example.com to a@example.com",
        )
        self.assertEqual(
            self.matrices.explain("triage", "invoices@example.com", "a@example.com"),
            "refused (token): 'triage' has no send permission on invoices@example.com",
        )
        self.assertEqual(
            self.matrices.explain("clerk", "billing@example.com", "x@elsewhere.net"),
            "refused (mail): billing@example.com cannot send to x@elsewhere.net",
        )
        self.assertEqual(
            self.matrices.explain("nobody", "billing@example.com", "a@example.com"),
            "refused (token): there is no token 'nobody'",
        )


class Addressing(unittest.TestCase):
    def test_plain_addresses_only(self) -> None:
        self.assertEqual(normalize_address(" A@Example.COM "), "a@example.com")
        for bad in (
            "Name <a@example.com>",
            "a@example.com, b@example.com",
            "a@localhost",
            "a b@example.com",
            "@example.com",
            "*@example.com",
        ):
            self.assertIsNone(normalize_address(bad), bad)


if __name__ == "__main__":
    unittest.main()
