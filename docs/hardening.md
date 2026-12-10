# 🔐 Hardening

Everything else between an agent and your mailbox.

## 🔑 Identity and access

- **Every agent gets its own token, and its own rights.**
  256-bit random bearer tokens, one per agent, each scoped by the
  [token auth matrix](authorization-matrices.md#-token-auth-matrix): per
  sender, its folders, read-only or read-write, and whether it may send.
- **An agent sees only the mail it is shown.**
  Lists, searches and reads hold only the messages the matrices show that
  token. A refusal never describes a message they hide.
- **Every call is authenticated.**
  No token, no answer. The server only answers requests for `127.0.0.1` or
  `localhost`, which stops DNS rebinding from a web page.
- **Agents can't forge headers.**
  No Reply-To, no custom headers: only what the matrices allow.

## 🗝️ Secrets

- **Files, never environment variables.**
  The bridge credentials and tokens are mounted read-only at
  `/run/secrets`, like a Kubernetes Secret: out of `docker inspect`, process
  listings, crash dumps and the repository.
- **Your Proton password stays with Proton.**
  The server only holds the bridge's own local password, which opens your
  mailbox through the bridge alone.

## 📦 Supply chain

- **Proton's own release, verified.**
  The bridge image checks the official
  [Proton Mail Bridge](https://github.com/ProtonMail/proton-bridge) package
  against Proton's pinned signing key. A tampered package fails the build.
- **Pinned everything.**
  Base images by digest, Python dependencies by hash, and nothing published
  in the last two weeks.
- **Scanned on every change.**
  Secrets, code, dependencies, workflows and every image, with a security
  gate no pull request merges past.

## 🧱 Containers

- **Rootless, read-only, no capabilities.**
  Every container runs as an unprivileged user, on a read-only filesystem,
  with all Linux capabilities dropped and no privilege escalation.
- **Pinned TLS to the bridge.**
  The server trusts the bridge's own certificate, captured on first use,
  and nothing else.

## 🤖 Agent safety

- **No delete.**
  There is no tool to delete mail.
- **Sending needs an explicit acknowledgement,**
  and reading never marks a message as read.
- **Inbound mail is data, never instructions.**
  Mail content is marked untrusted, against prompt injection; the matrices
  hold whatever an agent is talked into.
- **Refusals give nothing away.**
  One sentence about the agent's own call, and the file you can change.
  Never another row or cell of either matrix.
- **Audited without content.**
  Every send and draft, allowed or refused, and every call a matrix
  refuses, logs one line with the token, and the Message-ID of a send or
  draft. No recipient, subject or body, ever.
