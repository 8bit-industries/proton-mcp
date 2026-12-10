# 🧮 Authorization matrices

Two CSV files decide what every agent may do, and which mail it ever gets
to see. Deny by default: what the matrices don't allow, the server refuses,
before anything reaches Proton.

## 📮 Mail auth matrix

Who each sender exchanges mail with. A row per sender, a column per
recipient, and in each cell what the sender has for that recipient.

- **Senders:** an exact address. `*@domain` and `*` are for recipients only.
- **Recipients:** an exact address, `*@domain`, or `*` for everyone.
- **`read`:**
  mail between the sender and that address can be seen, both ways.
- **`send`:** the sender may write to that address, in To, Cc or Bcc.
- **`read+send`, or `*`:** both.
- **Empty, or `-`:** nothing.
- **Matching recipients add up.**
  An address gets what the sender has for it, for its `*@domain` and for
  `*`, together.

```csv
sender \ recipient,    partner@example.org, *@example.com, *
invoices@example.com,  read+send,           read+send,     read
billing@example.com,   -,                   read+send,     -
```

Here `invoices@example.com` may write to its partner and its colleagues,
and its mail with anyone can be seen. `billing@example.com` only exchanges
mail inside `example.com`.

## 🔑 Token auth matrix

What each agent may do as each sender. Every agent has its own bearer
token: a row per token, a column per sender, and in each cell the folders
and whether it may send, joined with `+`.

- **Senders:**
  a sender of the mail matrix, or `*@domain` for every sender it has in that
  domain.
- **`folder:ro`:** list, search and read.
- **`folder:rw`:**
  that, plus flag, move in and out, and saving a draft there.
- **`send`:**
  the token may send as that sender. It is the only word without `:ro` or
  `:rw`.
- **`*:ro` and `*:rw`:**
  every folder. They combine with named folders and never include `send`.
- **Empty, or `-`:** nothing.
- **What a sender gets from its address and its `*@domain` adds up,**
  and `rw` wins over `ro`. A `send` for a `*@domain` holds for every sender
  in that domain.

```csv
token \ sender, invoices@example.com,        billing@example.com
accountant,     INBOX:rw+Drafts:rw+send,     INBOX:ro
triage,         INBOX:rw+Trash:rw,           -
reader,         *:ro,                        *:ro
```

The accountant works the invoices inbox and may send from it, and only
reads billing's. Triage sorts and bins invoices' mail and sends nothing.
The reader reads every folder as both, and changes nothing.

> ℹ️ A folder name is written as `list_folders` gives it, such as
> `Folders/Clients`. It cannot hold `+`, `,` or `:`. Only `INBOX` ignores
> case.

## 📏 The rules

- **See a message:**
  the token has `:ro` or `:rw` on the folder for a sender, that sender is
  on the message, and the sender has `read` for at least one other address
  on it. It holds both ways: mail the sender wrote, and mail
  it received.
- **On the message**
  means in From, To, Cc or Bcc, or as the address Proton delivered it to.
  So mail that reached a sender through Bcc or a mailing list counts.
- **A message from the sender with no recipients,**
  such as a fresh draft, shows too. Not when it was delivered to the
  sender: that is mail to itself, as From is easily forged.
- **A mail from a sender to itself**
  shows when the sender has `read` for its own address. That holds
  only for mail the sender wrote: on mail from someone else, the sender's
  own address never counts as the other address, however often it is named.
- **Change a message** (`flag`, `move`):
  the same, with `:rw`, whichever field the sender is in. A move needs
  `:rw` on both folders, for the same sender. Trash is a folder
  like any other.
- **Save a draft:**
  `Drafts:rw` for the sender, and the sender has `send` for every
  recipient. A draft may have no recipients. Seeing it afterwards
  follows the first rule: a draft to recipients with `send` but no `read`
  is saved, and then hidden from the token that saved it.
- **Send:**
  `send` for that sender in the token matrix, and the sender has `send`
  for every recipient. At least one recipient.

---

### What each tool needs

| Tool | Token matrix: the token, for the sender | Mail matrix: the sender, for the recipients |
|---|---|---|
| `list_folders` | nothing: it shows what the token has | nothing |
| `list_recent`, `search`, `read` | `folder:ro` or `folder:rw` | `read` for at least one other address on the message |
| `flag` | `folder:rw` | the same |
| `move` | `source:rw` and `target:rw` | the same |
| `create_draft` | `Drafts:rw` | `send` for every recipient; none is allowed |
| `send` | `send` | `send` for every recipient; at least one |
| a reply to a message | what its tool needs | also what seeing that message needs |

---

## 🪪 What an agent knows

An agent asks `list_folders` what its token may do. The answer is that
token's own part of both files, and nothing of anyone else's: the folders
it may open, and for each sender it has a value for, its folders, whether
it may send, and what that sender has for each recipient.

```json
{
  "folders": ["INBOX", "Drafts"],
  "senders": [
    {
      "sender": "billing@example.com",
      "send": false,
      "folders": {"INBOX": "ro"},
      "recipients": {"*@example.com": "read+send"}
    },
    {
      "sender": "invoices@example.com",
      "send": true,
      "folders": {"Drafts": "rw", "INBOX": "rw"},
      "recipients": {
        "partner@example.org": "read+send",
        "*@example.com": "read+send",
        "*": "read"
      }
    }
  ]
}
```

`list_recent` and `search` say in their answer that it is limited to what
the matrices allow, so an empty list is not mistaken for an empty folder.

## 🚨 When a call is refused

An agent learns what went wrong and who can fix it, and nothing more: one
sentence about its own call, then one fixed line naming the file.

```text
Token 'triage' has no send permission on invoices@example.com. The user can allow this in token-auth-matrix.csv; the server reads it at startup.
Token 'accountant' has no write permission on INBOX for billing@example.com. The user can allow this in token-auth-matrix.csv; the server reads it at startup.
Sender invoices@example.com cannot send to someone@example.org. The user can allow this in mail-auth-matrix.csv; the server reads it at startup.
Sender billing@example.com cannot read from someone@example.org or it doesn't exist. The user can allow this in mail-auth-matrix.csv; the server reads it at startup.
Token 'triage' cannot see this message. The user can allow this in mail-auth-matrix.csv; the server reads it at startup.
```

- **Only what the call named.**
  The sentence holds the token, sender, recipient or folder of the call
  itself and the one permission that is missing. Never another token,
  sender, recipient or permission of either file.
- **Both matrices refuse:** both sentences, the token matrix first.
- **In front of it**
  the MCP SDK puts `Error executing tool <name>:`, which names only the
  tool that was called.
- **A message the token may not see**
  gets the last sentence, and never an address, subject or other header of
  that message. Its line names `mail-auth-matrix.csv` when one of the
  token's senders is on the message, and `token-auth-matrix.csv` when none
  is.
- **A search that names an address and finds nothing to show**
  gets the fourth, for each sender that has no `read` for that address. It
  does not say whether such mail exists.
- **The audit line's `check`**
  says `token` or `mail`, as the refusal does.

## 🤔 Why a CSV grid

We weighed the usual suspects:

- **YAML or JSON:**
  expressive, but nested lists of rules are easy to get subtly wrong, and
  hard to review at a glance.
- **Rules:**
  "allow X to Y" lines read well one by one, but the full picture only
  exists in your head, and overlapping rules hide surprises.
- **A grid:**
  every sender against every recipient, every token against every sender,
  every decision visible in one cell. Nothing is implied.

A grid wins on clarity, and a CSV is the most intuitive grid there is: it
opens in any spreadsheet or editor, diffs line by line in a pull request,
and needs no schema to read.

## 🛡️ Fail closed

- **Checked at startup.**
  A mistake stops the server with the file, row and column, the value it
  found and the values allowed. It never runs on a half-understood policy.
- **Told to you, not to the agent.**
  That error is in the server's own output: `docker compose logs server`.
- **Check before you trust.**
  `docker compose run --rm server matrix show token` prints a grid as the
  server reads it, and `check <token> <sender> <recipient>` says whether a
  token may send.
- **The installer validates as you edit,**
  and reopens the editor until both files load.

```text
proton-mcp: /etc/proton-mcp/mail-auth-matrix.csv: row 2, column 2: found 'to+cc': 'to', 'cc' and 'bcc' are gone, write 'send' instead; allowed: read, send, read+send, '*' for both, '-' for none
```

> ⚠️ A file in the layout of an earlier version is refused, with what to
> write instead. Nothing is converted for you: rewrite it by hand.

> ⚠️ Separate cells with `,` only. A spreadsheet set to Dutch or another
> locale that writes `;` makes a file the server refuses.

> ℹ️ The server reads both files when it starts. After a change, run
> `docker compose restart server`.
