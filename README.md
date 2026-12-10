# ⚛️ proton-mcp

**Your inbox, in reach of your AI agents. Out of reach of everything else.**

proton-mcp is a zero-trust gateway between AI agents and
[Proton Mail](https://proton.me/mail). Agents read, search, draft and send
through an [MCP](https://modelcontextprotocol.io) server; your Proton
account, password and mailbox never leave your machine. Calendar and Drive
follow.

> 🚧 Mail works today. Calendar and Drive are on the [roadmap](#-roadmap).

## 🧭 Contents

- [Privacy and security](#-privacy-and-security)
- [How it works](#-how-it-works)
- [Getting started](#-getting-started)
  - [Versions](#️-versions)
- [Development](#️-development)
- [Roadmap](#-roadmap)
- [License](#-license)

---

### 🗂️ Repository layout

| Path           | Contents                                                                   |
| -------------- | -------------------------------------------------------------------------- |
| `src/mail/`    | The mail bridge image: Proton's signed release, verified                   |
| `src/mcp/`     | The MCP server, in Python                                                  |
| `src/proxy/`   | The proxy that publishes the server's port                                 |
| `tests/mcp/`   | Its tests, following the paths of `src/mcp/`                               |
| `config/`      | Example authorization matrices; yours live in `~/.config/proton-mcp`       |
| `docs/`        | How it is secured, topic by topic, and the manual setup                    |
| `install.sh`   | The installer: one screen per stage, from prerequisites to a tested server |
| `compose.yaml` | The containers, each backend on a network of its own                       |
| `AGENTS.md`    | Instructions for coding agents                                             |
| `.github/`     | The Pipeline: build, test, scans, lints, the security gate and releases    |

---

## 🔒 Privacy and security

Defense in depth, deny by default, least privilege at every layer.

- 🕸️ **Network segmentation.**
  Every backend sits on a private network of its own. The MCP server has no
  route to the internet; backends never reach each other.
  [Network segmentation](docs/network-segmentation.md)
- 🧮 **Authorization matrices.**
  Two spreadsheets decide everything: who each sender exchanges mail with,
  and what each agent may do as each sender. Anything not in them is
  refused, and an agent only sees the mail they show it.
  [Authorization matrices](docs/authorization-matrices.md)
- 📨 **Multiple senders.**
  One Proton account can send as several addresses: each token gets only
  the senders you give it, each with its own folders.
  [Multiple senders](docs/multiple-senders.md)
- 🔐 **Hardened by design.**
  Per-agent tokens, secrets as files, a verified Proton release, pinned TLS,
  rootless read-only containers and no delete button for agents.
  [Hardening](docs/hardening.md)
- 🕵️ **Privacy first.**
  Mail is processed on your machine only. The audit log records every send
  without a single recipient, subject or body.

## 🧩 How it works

Every request passes the proxy, the bearer token and both authorization
matrices before it reaches Proton. Each hop is a private network of its
own, and the MCP server has no way to the internet.

```mermaid
%%{init: {"flowchart": {"subGraphTitleMargin": {"top": 4, "bottom": 18}}, "themeCSS": ".node rect, .cluster rect, .edgeLabel, .labelBkg { filter: none !important; box-shadow: none !important; } .edgeLabel, .edgeLabel p, .labelBkg { background-color: transparent !important; }"}}%%
flowchart LR
    agent["🤖 AI agent"]

    subgraph host["🐳 Docker"]
        proxy["🚪 Proxy<br/>127.0.0.1:8080"]
        subgraph server-net["🔒 server-net · internal"]
            server["🧮 MCP server<br/>bearer token · matrices"]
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

Agents get a small, deliberate toolset: list folders, list recent mail,
search, read, draft, send, flag and move. There is no delete.

## 🚀 Getting started

One command. The installer walks you through every step on screen, and
needs no git: it downloads the latest
[release](https://github.com/8bit-industries/proton-mcp/releases) and
checks it against its SHA-256 before it unpacks anything.

```bash
curl -fsSL https://github.com/8bit-industries/proton-mcp/releases/latest/download/install.sh | bash
```

> ℹ️ The installer is idempotent: rerun it anytime; it changes nothing
> without asking. By hand instead: [Manual setup](docs/manual-setup.md).

> ℹ️ Rerun, it updates to the latest release and keeps every file of your
> own in the folder, such as `.env`. Your secrets and authorization
> matrices live outside the installation folder.

<br/>

| Flag          | Does                                                                                                                          |
| ------------- | ----------------------------------------------------------------------------------------------------------------------------- |
| `--yes`       | Keeps every saved file, asks nothing and sends no mail                                                                        |
| `--uninstall` | Removes proton-mcp, asking for each part: agents, containers, volumes, images, the token, secrets and the installation folder |
| `--help`      | Shows the flags                                                                                                               |

To pass a flag, put it after `bash -s --`:

```bash
curl -fsSL https://github.com/8bit-industries/proton-mcp/releases/latest/download/install.sh | bash -s -- --yes
```

| Variable             | Does                                                                         |
| -------------------- | ---------------------------------------------------------------------------- |
| `PROTON_MCP_VERSION` | Installs that release instead of the latest, such as `v0.1.0`                |
| `PROTON_MCP_DIR`     | Installs into that folder, without asking; the default is `~/.8bit/proton-mcp` |

```bash
curl -fsSL https://github.com/8bit-industries/proton-mcp/releases/latest/download/install.sh | PROTON_MCP_VERSION=v0.1.0 bash
```

---

### 🏷️ Versions

Every release follows [Semantic Versioning](https://semver.org), worked
out from the [Conventional Commits](https://www.conventionalcommits.org)
merged since the last one: a breaking change raises the major, a feature
the minor and a fix or a performance improvement the patch. Any other
change, such as docs, tests or a refactor, makes no release of its own.
Each release holds the source as `proton-mcp.tar.gz`, its checksum and the
installer.

---

## 🛠️ Development

The MCP server's dependencies are pinned in `src/mcp/uv.lock` with their
hashes, by [uv](https://docs.astral.sh/uv/). The tests use the standard
library's `unittest` and never reach Proton:

```bash
cd src/mcp && uv sync
cd ../.. && src/mcp/.venv/bin/python -m unittest discover -s tests/mcp -t .
```

The installer's release download and the release packaging have
[Bats](https://github.com/bats-core/bats-core) tests,
`tests/install.bats` and `.github/actions/build-tarball/package.bats`:

```bash
bats tests/install.bats .github/actions/build-tarball/package.bats
```

After a change to `pyproject.toml`, run `uv lock` and commit the lock with
it. `exclude-newer` in `pyproject.toml` keeps out anything published in the
last two weeks: move it forward when you upgrade.

## 🔭 Roadmap

- **Mail** through Proton Mail Bridge: first.
- **Calendar:** how to reach it is still to be researched.
- **Drive** through Proton's Drive CLI, once a headless sign-in is proven.
- **Kubernetes:**
  a pod per container, its volume and Secrets, and a NetworkPolicy per
  backend.

## 📜 License

proton-mcp is free for noncommercial use under the
[PolyForm Noncommercial License 1.0.0](LICENSE.md): personal use, hobby
projects, research, and charitable, educational and public organisations.
Any commercial use needs a commercial license from 8bit industries.

Required Notice: Copyright 8bit industries
