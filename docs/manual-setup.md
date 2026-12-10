# 🔧 Manual setup

What the installer does, step by step. Prefer the installer: it does the
same, checks every step, and is safe to run again.

You need [Docker](https://docs.docker.com/get-docker/) with Compose, a paid
Proton Mail plan, and a copy of this repository.

## 1️⃣ Sign in to Proton

Build the containers and open Proton Mail Bridge's own prompt. Every
`docker compose` command runs from `src/`, where `compose.yaml` is:

```bash
cd src
docker compose build
docker compose run --rm mail init
```

1. **Type `login`** and sign in with your Proton account. 2FA works.
2. **Type `info`**
   and note the IMAP/SMTP username and password it shows.
3. **Type `exit`.** The sign-in is kept in the `mail-vault` volume.

> 🔒 That password is the bridge's own, not your Proton password. It only
> opens your mailbox through the bridge.

## 2️⃣ Write the secrets

Each secret is a file in `~/.config/proton-mcp`:

```bash
mkdir -p -m 0700 ~/.config/proton-mcp
cd ~/.config/proton-mcp
printf '%s\n' 'you@example.com' > proton_address
printf '%s\n' 'the-password-info-showed' > proton_bridge_password
printf 'claude-code=%s\n' "$(openssl rand -hex 32)" > auth_tokens
chmod 0600 proton_address proton_bridge_password auth_tokens
cd -
```

`auth_tokens` holds a `name=key` line per agent. Each key is at least 32
characters.

> ℹ️ Another folder: set `PROTON_MCP_CONFIG` to it in `src/.env`, next to
> `compose.yaml`.

> ℹ️ The server runs as the owner of these files, user and group 1000 by
> default. If `id -u` or `id -g` says otherwise, set `PROTON_MCP_UID` and
> `PROTON_MCP_GID` in `src/.env`.

## 3️⃣ Write the access rules

Start from the examples:

```bash
cp ../config/mail-auth-matrix.example.csv ~/.config/proton-mcp/mail-auth-matrix.csv
cp ../config/token-auth-matrix.example.csv ~/.config/proton-mcp/token-auth-matrix.csv
```

Edit both. Every agent in `auth_tokens` needs a row of the same name in
`token-auth-matrix.csv`, and every row needs an agent:

```csv
token \ sender, invoices@example.com,     jobs@example.com,   support@example.com
claude-code,    INBOX:rw+Drafts:rw+send,  -,                  INBOX:ro
```

What every cell means: [Authorization matrices](authorization-matrices.md).

Check the result before you rely on it:

```bash
docker compose run --rm server matrix show mail
docker compose run --rm server matrix show token
docker compose run --rm server check claude-code invoices@example.com someone@example.com
```

## 4️⃣ Start it

```bash
docker compose up -d
```

## 5️⃣ Connect your agent

Give your agent the address and its key. For
[Claude Code](https://docs.claude.com/en/docs/claude-code/overview):

```bash
claude mcp add --transport http proton http://127.0.0.1:8080/mcp \
  --header "Authorization: Bearer $(sed -n 's/^claude-code=//p' ~/.config/proton-mcp/auth_tokens)"
```

> ⚠️ Agents must connect on port 8080. To publish another port, pass it to
> the server too: `command: ["serve", "--public-port", "8443"]`.

> ℹ️ Every send, draft and refused call logs one line, with the message's
> Message-ID: `docker compose logs server`. Search Proton Mail for that ID
> to find the message.
