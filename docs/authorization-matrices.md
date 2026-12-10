# 🧮 Authorization matrices

Two CSV files decide what every agent may do, and which mail it can see.
What they don't allow is refused, before anything reaches Proton.

| File                    | Decides                                        |
| ----------------------- | ---------------------------------------------- |
| `mail-auth-matrix.csv`  | Who each of your addresses may exchange mail with |
| `token-auth-matrix.csv` | What each agent may do as each of your addresses |

Both live in `~/.config/proton-mcp`. The installer opens them in your
editor and checks them for you.

> ℹ️ Run `docker compose` commands from the `src` folder of your
> installation, where `compose.yaml` is: `cd ~/.8bit/proton-mcp/src`.

## 📮 Mail rules

A row per address of yours (the sender), a column per contact (the
recipient).

```csv
sender \ recipient,    *@example.com, partner@example.org, *
invoices@example.com,  read+send,     read+send,           read
jobs@example.com,      read+send,     -,                   read
support@example.com,   read+send,     read+send,           read+send
```

| Cell                | Means                                      |
| ------------------- | ------------------------------------------ |
| `read`              | Mail between the two can be seen, both ways |
| `send`              | The sender may write to them (To, Cc or Bcc) |
| `read+send` or `*`  | Both                                       |
| `-` or empty        | Nothing                                    |

- **Senders** are exact addresses.
- **Recipients** are an address, `*@domain` for a domain, or `*` for anyone.
- **Columns add up.**
  An address gets what the sender has for it, for its domain and for `*`,
  together.

Here `invoices@` writes to colleagues and the partner, and its mail with
anyone can be seen. `jobs@` reads mail from anyone and only writes to
colleagues. `support@` works with anyone.

## 🔑 Agent rules

Every agent has its own key, a bearer token. A row per token, a column per
sender.

```csv
token \ sender, invoices@example.com,     jobs@example.com,   support@example.com
finance,        INBOX:rw+Drafts:rw+send,  -,                  -
hr,             -,                        INBOX:rw+Trash:rw,  -
product-owner,  INBOX:ro,                 -,                  *:ro
```

| Cell             | Means                                         |
| ---------------- | --------------------------------------------- |
| `folder:ro`      | List, search and read that folder             |
| `folder:rw`      | Also flag, move in and out, and save drafts   |
| `*:ro`, `*:rw`   | The same, for every folder                    |
| `send`           | Send as this sender                           |
| `-` or empty     | Nothing                                       |

- **Join rights with `+`,** as in `INBOX:rw+Drafts:rw+send`.
- **A column may be `*@domain`,**
  for every sender of that domain in the mail rules. Rights from the address
  and its domain add up, and `rw` wins over `ro`.
- **`*:ro` and `*:rw` never include `send`.**

Here finance handles the invoices inbox and may send from it. HR sorts and
bins applications to `jobs@` and sends nothing. The product owner reads all
of `support@` and the invoices inbox, and changes nothing.

> ℹ️ Write a folder name as `list_folders` shows it, such as
> `Folders/Clients`. It can't hold `+`, `,` or `:`. Only `INBOX` ignores
> case.

## 📏 What each action needs

An action needs both files to agree: the token's right on the folder, and
the sender's right for the people on the message.

| Action                          | Agent rules (token, for the sender) | Mail rules (sender, for the people)          |
| ------------------------------- | ----------------------------------- | -------------------------------------------- |
| `list_folders`                  | Nothing                             | Nothing                                      |
| `list_recent`, `search`, `read` | `folder:ro` or `folder:rw`          | `read` for someone else on the message       |
| `flag`                          | `folder:rw`                         | The same                                     |
| `move`                          | `rw` on both folders                | The same                                     |
| `create_draft`                  | `Drafts:rw`                         | `send` for every recipient; none is fine     |
| `send`                          | `send`                              | `send` for every recipient; at least one     |
| Reply                           | What its action needs               | Also what seeing the original needs          |

The fine print:

- **"On the message"**
  means From, To, Cc, Bcc, or the address Proton delivered it to. So mail
  that reached you through Bcc or a mailing list counts.
- **Seeing works both ways:** mail the sender wrote and mail it received.
- **A draft with no recipients**
  shows to its sender. Mail delivered to a sender with no other recipients
  doesn't, since From is easily forged.
- **Mail from a sender to itself**
  shows when the sender has `read` for its own address. On mail from
  someone else, the sender's own address never counts as "someone else".
- **A draft to someone with `send` but no `read`**
  is saved, and then hidden from the token that saved it.
- **Trash is a folder like any other.**

## 🪪 What an agent knows

An agent calls `list_folders` to learn its own rights, and nothing about
other agents:

```json
{
  "folders": ["INBOX", "Drafts"],
  "senders": [
    {
      "sender": "invoices@example.com",
      "send": true,
      "folders": {"Drafts": "rw", "INBOX": "rw"},
      "recipients": {
        "*@example.com": "read+send",
        "partner@example.org": "read+send",
        "*": "read"
      }
    }
  ]
}
```

`list_recent` and `search` say their results are limited by the rules, so
an empty list isn't mistaken for an empty folder.

## 🚨 When a call is refused

The agent gets one sentence about its own call and the file that can allow
it. Nothing about other tokens, senders or messages.

```text
Token 'hr' has no send permission on jobs@example.com. The user can allow this in token-auth-matrix.csv; the server reads it at startup.
Sender invoices@example.com cannot send to someone@example.org. The user can allow this in mail-auth-matrix.csv; the server reads it at startup.
Token 'hr' cannot see this message. The user can allow this in mail-auth-matrix.csv; the server reads it at startup.
```

- **Both files refuse:** both sentences, agent rules first.
- **A hidden message**
  is never described: no address, subject or header.
- **A search for an address with nothing to show**
  says the sender has no `read` for it, not whether such mail exists.
- **Every refusal is logged** in the audit log, with which file refused.

## 🛡️ Fail closed

- **Checked at startup.**
  A mistake stops the server, naming the file, row, column, the value found
  and the values allowed. It never runs on a half-read policy.
- **Shown to you, not the agent:** `docker compose logs server`.
- **Test before you trust:**
  `docker compose run --rm server matrix show token` prints a file as the
  server reads it, and `check <token> <sender> <recipient>` says whether a
  token may send.

```text
proton-mcp: /etc/proton-mcp/mail-auth-matrix.csv: row 2, column 2: found 'to+cc': 'to', 'cc' and 'bcc' are gone, write 'send' instead; allowed: read, send, read+send, '*' for both, '-' for none
```

> ⚠️ Separate cells with `,` only. A spreadsheet that saves with `;`, as
> Dutch and other locales do, gives a file the server refuses.

> ⚠️ A file in an older layout is refused, with what to write instead.
> Rewrite it by hand: nothing is converted for you.

> ℹ️ The server reads both files when it starts. After a change, run
> `docker compose restart server`.

## 🤔 Why a CSV grid

Lists of rules in YAML or JSON are easy to get subtly wrong and hard to
review. A grid shows every decision in its own cell, with nothing implied.
A CSV opens in any spreadsheet or editor, and a change shows line by line
in a pull request.
