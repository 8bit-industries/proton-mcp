# ⚛️ proton-mcp

**Your inbox, in reach of your AI agents. Out of reach of everything else.**

proton-mcp lets AI agents work with your
[Proton Mail](https://proton.me/mail): read, search, draft and send. It is a
zero-trust gateway: every agent gets its own key and only the access you
give it. Your Proton password and your mail never leave your machine.

> 🚧 Mail works today. Calendar and Drive are on the [roadmap](#-roadmap).

## 🧭 Contents

- [Why proton-mcp](#-why-proton-mcp)
- [How it works](#-how-it-works)
- [Getting started](#-getting-started)
  - [Before you start](#-before-you-start)
  - [Install](#-install)
  - [Configuring auth](#-configuring-auth)
  - [Connect your agent](#-connect-your-agent)
  - [Update, pin or remove](#-update-pin-or-remove)
  - [Versions](#️-versions)
- [Development](#️-development)
- [Roadmap](#-roadmap)
- [License](#-license)

---

### 🗂️ Repository layout

| Path           | Contents                                          |
| -------------- | ------------------------------------------------- |
| `install.sh`   | The installer                                     |
| `compose.yaml` | The containers and their networks                 |
| `config/`      | Example access rules                              |
| `src/mail/`    | Proton Mail Bridge, as a container                |
| `src/mcp/`     | The MCP server, in Python                         |
| `src/proxy/`   | The proxy in front of the server                  |
| `tests/`       | The tests                                         |
| `docs/`        | Security details and the manual setup             |
| `.github/`     | The pipeline: checks, scans and releases          |

---

## ✨ Why proton-mcp

- 🧮 **You decide what each agent may do.**
  Two simple spreadsheets set who may write to whom, and which folders each
  agent may open. Everything else is refused.
  [Authorization matrices](docs/authorization-matrices.md)
- 🕸️ **Isolated by design.**
  The MCP server has no internet access. It only reaches Proton through the
  bridge, on a private network. [Network segmentation](docs/network-segmentation.md)
- 🔐 **Hardened.**
  A key per agent, verified Proton software, read-only containers, and no
  delete button for agents. [Hardening](docs/hardening.md)
- 📨 **Several addresses.**
  One Proton account can send as several addresses, each with its own rules.
  [Multiple senders](docs/multiple-senders.md)
- 🕵️ **Private.**
  Mail stays on your machine. The audit log records every send, but never a
  recipient, subject or message.

## 🧩 How it works

Your agent talks to the MCP server. The server checks the agent's key and
your access rules, then passes the request to Proton Mail Bridge, which
talks to Proton.

```mermaid
%%{init: {"flowchart": {"subGraphTitleMargin": {"top": 4, "bottom": 18}}, "themeCSS": ".node rect, .cluster rect, .edgeLabel, .labelBkg { filter: none !important; box-shadow: none !important; } .edgeLabel, .edgeLabel p, .labelBkg { background-color: transparent !important; }"}}%%
flowchart LR
    agent["🤖 AI agent"]

    subgraph host["🐳 Docker"]
        proxy["🚪 Proxy<br/>127.0.0.1:8080"]
        subgraph server-net["🔒 server-net · internal"]
            server["🧮 MCP server<br/>key · access rules"]
        end
        subgraph mail-net["🔒 mail-net · internal"]
            mail["📬 Proton Mail Bridge"]
        end
    end

    proton["☁️ Proton"]

    agent -- "MCP over HTTP" --> proxy
    proxy --> server
    server -- "IMAP · SMTP<br/>pinned TLS" --> mail
    mail -- "mail-egress" --> proton

    classDef box fill:transparent,stroke:#4A27B8,stroke-width:2px
    classDef net fill:transparent,stroke:#5F37E1,stroke-width:1px,stroke-dasharray:4 3
    class agent,proxy,server,mail,proton box
    class host,server-net,mail-net net
    linkStyle default stroke:#5F37E1,stroke-width:2px
```

Agents can list folders, list recent mail, search, read, draft, send, flag
and move. They can't delete.

## 🚀 Getting started

### ✅ Before you start

- **A paid Proton Mail plan.** Proton Mail Bridge needs one.
- **[Docker](https://docs.docker.com/get-docker/) with Compose,**
  on a 64-bit Intel or AMD machine (amd64): Proton ships the bridge for
  that only.
- **An AI agent that speaks MCP,**
  such as [Claude Code](https://docs.claude.com/en/docs/claude-code/overview),
  [opencode](https://opencode.ai) or
  [GitHub Copilot CLI](https://github.com/features/copilot/cli).

---

### 📦 Install

Run one command. The installer guides you through each step on screen:

```bash
curl -fsSL https://github.com/8bit-industries/proton-mcp/releases/latest/download/install.sh | bash
```

It will:

1. **Check** that Docker and the other tools are there.
2. **Download** the latest release and verify its checksum. No git needed.
3. **Build** the containers.
4. **Sign in to Proton** once, with your password and 2FA.
5. **Create a key** for each agent.
6. **Open the access rules**
   in your editor (see
   [Configuring auth](#-configuring-auth)).
7. **Start** proton-mcp and test it.
8. **Connect your agents:** Claude Code, opencode or GitHub Copilot CLI.

> ℹ️ Run it again anytime: it updates to the latest release, keeps your
> settings, and changes nothing without asking.

> 🔒 Your Proton password goes to Proton only. proton-mcp keeps the
> bridge's own local password, which opens your mailbox through the bridge
> alone.

---

### 🔐 Configuring auth

Two CSV files control access. The installer opens both in your editor,
starting from these examples. They live in `~/.config/proton-mcp`.

**1. Mail rules** (`mail-auth-matrix.csv`): who each of your addresses may
exchange mail with. A row per address of yours, a column per contact.

```csv
sender \ recipient,    partner@example.org, *@example.com, *
invoices@example.com,  read+send,           read+send,     read
billing@example.com,   -,                   read+send,     -
```

| Cell        | Means                                                |
| ----------- | ---------------------------------------------------- |
| `read`      | Mail between the two can be seen                     |
| `send`      | Your address may write to them                       |
| `read+send` | Both                                                 |
| `-`         | Nothing                                              |

A contact is an address, `*@domain` for a whole domain, or `*` for
everyone. Here `invoices@` writes to its partner and its colleagues, and can
see its mail with anyone. `billing@` only works within `example.com`.

**2. Agent rules** (`token-auth-matrix.csv`): what each agent may do as
each of your addresses. A row per agent key, a column per address.

```csv
token \ sender, invoices@example.com,        billing@example.com
accountant,     INBOX:rw+Drafts:rw+send,     INBOX:ro
triage,         INBOX:rw+Trash:rw,           -
reader,         *:ro,                        *:ro
```

| Cell        | Means                                                |
| ----------- | ---------------------------------------------------- |
| `INBOX:ro`  | Read the folder: list, search, read                  |
| `INBOX:rw`  | Also flag, move and save drafts there                |
| `*:ro`      | Read every folder (`*:rw` to change them)            |
| `send`      | Send as this address                                 |
| `-`         | Nothing                                              |

Join rights with `+`. Here the accountant handles invoices and may send
from it, and only reads billing. Triage sorts invoices' inbox and sends
nothing. The reader reads everything and changes nothing.

> ✅ Anything not in the files is refused. Start small: you can always
> allow more.

> ⚠️ Separate cells with `,` only. A spreadsheet that saves with `;`, as
> Dutch and other locales do, gives a file the server refuses.

> ℹ️ The server checks both files when it starts, and won't start on a
> mistake: it names the file, row and column. After a change, run
> `docker compose restart server`, or rerun the installer.

Every rule, with more examples: [Authorization matrices](docs/authorization-matrices.md).

---

### 🤖 Connect your agent

The installer connects Claude Code, opencode and GitHub Copilot CLI for you.
For another agent, give it:

- **The address:** `http://127.0.0.1:8080/mcp`, over HTTP.
- **The key:**
  the header `Authorization: Bearer <key>`. The installer puts this
  machine's key in `PROTON_MCP_TOKEN`.

Then ask your agent something like "What's new in my inbox?".

---

### 🔄 Update, pin or remove

| Command                                                                 | Does                                |
| ----------------------------------------------------------------------- | ----------------------------------- |
| `curl -fsSL …/install.sh \| bash`                                       | Updates to the latest release       |
| `curl -fsSL …/install.sh \| PROTON_MCP_VERSION=v0.1.0 bash`             | Installs that release               |
| `curl -fsSL …/install.sh \| PROTON_MCP_DIR=/opt/proton-mcp bash`        | Installs into that folder           |
| `curl -fsSL …/install.sh \| bash -s -- --yes`                           | Runs without questions              |
| `curl -fsSL …/install.sh \| bash -s -- --uninstall`                     | Removes proton-mcp, part by part    |

`…` is `https://github.com/8bit-industries/proton-mcp/releases/latest/download`.
By default proton-mcp lives in `~/.8bit/proton-mcp`. To set it up by hand
instead: [Manual setup](docs/manual-setup.md).

---

### 🏷️ Versions

Releases follow [Semantic Versioning](https://semver.org), worked out from
[Conventional Commits](https://www.conventionalcommits.org): a breaking
change raises the major, a feature the minor, a fix or speed-up the patch.
Other changes, such as docs, wait for the next release.

---

## 🛠️ Development

Python dependencies are pinned with their hashes in `src/mcp/uv.lock`, by
[uv](https://docs.astral.sh/uv/). The tests never reach Proton.

```bash
cd src/mcp && uv sync
cd ../.. && src/mcp/.venv/bin/python -m unittest discover -s tests/mcp -t .
bats tests/install.bats .github/actions/build-tarball/package.bats
```

The shell tests need [Bats](https://github.com/bats-core/bats-core). After
changing `pyproject.toml`, run `uv lock` and commit the lock with it.

## 🔭 Roadmap

- **Mail** through Proton Mail Bridge: available.
- **Calendar:** under research.
- **Drive** through Proton's Drive CLI, once it can sign in without a screen.
- **Kubernetes:** a pod per container, with network policies.

## 📜 License

Free for noncommercial use under the
[PolyForm Noncommercial License 1.0.0](LICENSE.md): personal use, hobby
projects, research, and charitable, educational and public organisations.
Commercial use needs a license from 8bit industries.

Required Notice: Copyright 8bit industries
