# 🔧 Manual setup

Everything `install.sh` does, step by step. Prefer the installer: it does
the same, checks each step and is safe to run again.

You need [Docker](https://docs.docker.com/get-docker/) with Compose, on an
amd64 machine: Proton releases the bridge for Linux on amd64 only.

## 🔐 Authenticate with Proton

Build the images and start the bridge's own command line:

```bash
docker compose build
docker compose run --rm mail init
```

At its prompt, type `login` to authenticate with your Proton account (2FA
works), then `info` shows the IMAP and SMTP username and password the bridge
made. Note both, then `exit`. The authentication stays in the `mail-vault`
volume.

> 🔒 That password is the bridge's own, not your Proton password. It opens
> your mailbox through the bridge only.

## 🔑 Write the secrets

Each secret is a file in `~/.config/proton-mcp`, next to the matrices and
outside the checkout:

```bash
mkdir -p -m 0700 ~/.config/proton-mcp
cd ~/.config/proton-mcp
printf '%s\n' 'you@example.com' > proton_address
printf '%s\n' 'the-password-info-showed' > proton_bridge_password
printf 'claude-code=%s\n' "$(openssl rand -hex 32)" > auth_tokens
chmod 0600 proton_address proton_bridge_password auth_tokens
cd -
```

> ℹ️ Elsewhere: set `PROTON_MCP_CONFIG` to the folder in a `.env` file
> beside `compose.yaml`, and use that folder in every step below.

`auth_tokens` holds one `name=value` line per agent; each value is at least
32 characters.

> ℹ️ The MCP server runs as the owner of these files, uid and gid 1000 by
> default. If `id -u` or `id -g` says otherwise, set `PROTON_MCP_UID` and
> `PROTON_MCP_GID` in a `.env` file beside `compose.yaml`.

## 📮 Write the authorization matrices

Start from the examples, beside the secrets:

```bash
cp config/mail-auth-matrix.example.csv ~/.config/proton-mcp/mail-auth-matrix.csv
cp config/token-auth-matrix.example.csv ~/.config/proton-mcp/token-auth-matrix.csv
```

`mail-auth-matrix.csv` says who each sender exchanges mail with. Each row
is a sender, each column a recipient (an exact address, `*@domain`, or `*`
for everyone), and each cell `read`, `send`, `read+send`, or `*` for both.
`read` shows the mail between the two; `send` lets the sender write to the
recipient. Empty or `-` grants nothing, and matching recipients add up.

```csv
sender \ recipient,    partner@example.org, *@example.com, *
invoices@example.com,  read+send,           read+send,     read
billing@example.com,   -,                   read+send,     -
```

`token-auth-matrix.csv` says what each token may do as each sender. Each
row is a token, each column a sender of the mail matrix (or `*@domain` for
every sender in that domain), and each cell `folder:ro`, `folder:rw` and
`send`, joined with `+`. `:ro` lists, searches and reads; `:rw` also flags,
moves and saves drafts; `*:ro` and `*:rw` are every folder.

```csv
token \ sender, invoices@example.com,     billing@example.com
claude-code,    INBOX:rw+Drafts:rw+send,  INBOX:ro
```

> ℹ️ Every line of `auth_tokens` needs a row of the same name here, and
> every row a line there. Replace the example's rows with your own.

[Authorization matrices](authorization-matrices.md) has every rule.

> ⚠️ Separate cells with `,` only. A spreadsheet set to Dutch or another
> locale that writes `;` makes a file the server refuses.

> ℹ️ The server reads both files when it starts, and refuses to start on a
> mistake, naming the file, row and column, the value it found and the
> values allowed. After a change, run `docker compose restart server`.

Check what a token may do before you rely on it:

```bash
docker compose run --rm server matrix show mail
docker compose run --rm server matrix show token
docker compose run --rm server check claude-code invoices@example.com someone@example.com
```

## 🚀 Run it

```bash
docker compose up -d
```

Then give your agent the endpoint and its token, for example
[Claude Code](https://docs.claude.com/en/docs/claude-code/overview):

```bash
claude mcp add --transport http proton http://127.0.0.1:8080/mcp \
  --header "Authorization: Bearer $(sed -n 's/^claude-code=//p' ~/.config/proton-mcp/auth_tokens)"
```

> ⚠️ Clients must connect on port 8080. To publish another host port, also
> pass it to the server: `command: ["serve", "--public-port", "8443"]`.

> ℹ️ Each send and draft logs one line, with its Message-ID, and so does
> every call a matrix refuses:
> `docker compose logs server`. Search for that ID in Proton Mail to find the
> message.
