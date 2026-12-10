# 📨 Multiple senders

One Proton account can hold many addresses, and an agent can send and read
as any of them that you allow. This page shows how the layers fit together,
and how to add a sender.

> ℹ️ Run `docker compose` commands from the `src` folder of your
> installation, where `compose.yaml` is: `cd ~/.8bit/proton-mcp/src`.

## 🧱 Three layers decide

A send goes through only when all three allow it:

| Layer | Decides |
|---|---|
| Proton and Bridge | Which addresses can send at all: every address on your Proton account |
| Mail auth matrix | Which of those may write to whom, and whose mail with them shows |
| Token auth matrix | What each token may do as each sender: its folders, and whether it sends |

The server checks both matrices before anything reaches Bridge. An address
on your Proton account that no matrix names is refused; an address in the
matrices that isn't on your Proton account is refused by Proton.

> ℹ️ The server always signs in to Bridge with the one username and
> password from its secrets. The matrices decide which From address a token
> may use, not the login.

## 📥 Receiving: catch-all

A catch-all on your domain delivers mail for any address there to the
mailbox it points to. It lands in that mailbox's INBOX.

A token sees a message only as a sender that is on it. So mail sent to
`sales@example.com` shows once that address has a row in the mail matrix,
with `read` for whoever writes to it, and a token has `INBOX:ro` in its
column of the token matrix.

> ℹ️ A row needs no `send`. A catch-all doesn't let you send anyway: only an
> address that exists in your Proton account can be a sender.

## ➕ Add a sender

1. **In Proton:**
   Settings → Identity and addresses: add the address, for example
   `support@example.com`, to the same account.
2. **In Bridge:**
   it picks up the new address, usually by itself. If not, restart the
   stack: `docker compose restart mail`.
3. **In the mail auth matrix:**
   a row for the address: `send` for the recipients it may write to, `read`
   for those whose mail with it may be seen.
4. **In the token auth matrix:**
   a column for the address, and in it, for each token that may use it, its
   folders and `send`.
5. **Check it:**
   run `./install.sh` again. It validates both matrices, and in the Test
   stage "Send a test mail?" lets you pick the new sender.

```csv
sender \ recipient,   *@example.com, *@example.org
hello@example.com,    read+send,     send
support@example.com,  read+send,     read+send
```

```csv
token \ sender, hello@example.com,   support@example.com
agents,         INBOX:ro+Sent:ro,    INBOX:rw+Drafts:rw+send
```

> ℹ️ A `*@example.com` column in the token matrix covers both senders at
> once, and every sender you add to that domain later.

## 🔀 Combined or split mode

Bridge has two modes for an account with more than one address:

- **Combined (the default):**
  one IMAP and SMTP login for every address, and one mailbox with all their
  mail. This is the mode proton-mcp needs.
- **Split:**
  a login and a mailbox per address. The server uses one login only, so it
  sends and reads as that address alone.

Bridge's `info` shows one username and password in combined mode, and one
per address in split mode. Switch modes in Bridge's own shell, with the
running Bridge stopped first, since both would use the same vault:

```bash
docker compose stop mail
docker compose run --rm mail init
```

Type `change mode` there, then `exit`, and start the stack again with
`docker compose up -d`.

> ⚠️ If a test mail from a new sender is refused while the matrices allow
> it, the address is missing from your Proton account, or Bridge is in
> split mode.
