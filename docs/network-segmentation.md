# 🕸️ Network segmentation

Microsegmentation, locally: every container gets exactly the network paths
it needs, and not one more. Today that is [Docker
networks](https://docs.docker.com/engine/network/); in production it becomes
Kubernetes NetworkPolicies.

## 🗺️ The layout

| Network | Members | Allows |
|---|---|---|
| `ingress` | proxy | Your agents → `127.0.0.1:8080` |
| `server-net` (internal) | proxy, server | Proxy → MCP server |
| `mail-net` (internal) | server, mail | MCP server → Proton Mail Bridge |
| `mail-egress` | mail | Bridge → Proton |

- **The MCP server has no internet.**
  It sits on internal networks only, so a compromised or misled server
  can't phone home or leak mail.
- **Backends never meet.**
  Each backend gets its own `<name>-net` and its own `<name>-egress`. Mail,
  Calendar and Drive can't reach each other, only the server reaches them.
- **Nothing listens on your network.**
  The only published port is `8080`, on `127.0.0.1`.

## 🧗 How we got here

### One pod

The first version ran Bridge and the server as one pod: one shared network
namespace. Bridge only listens on `127.0.0.1`, so that kept IMAP and SMTP on
loopback. Secure, but it can't scale: a container can share only one other
container's namespace, and Calendar and Drive would have had to join mail's.

---

### A network per backend

Each backend now has an internal network shared with the server only.
Because Bridge still listens on loopback, the mail container relays its
IMAP and SMTP with [socat](http://www.dest-unreach.org/socat/) on ports
`11143` and `11025`. TLS runs end to end through the relay, to the
certificate the server pins.

The relays take clients from mail-net's subnet only, `10.143.25.0/28`, so
nothing on `mail-egress`, the host included, reaches Bridge. Should that
subnet clash with one of yours, set `PROTON_MCP_MAIL_SUBNET` in `src/.env`.

---

### Cutting the server off

A network that publishes a port can't be internal, so the server could
still reach the internet. Turning off NAT on that network didn't help:
Docker Desktop routes traffic out through its own VM regardless. The fix is
a tiny proxy: the one container on a network with a way out, forwarding
`8080` to the server. Debian slim, socat, read-only, no capabilities.

> ℹ️ Docker networks work both ways: the mail container can reach the
> server's port. The server refuses any call without a valid token.

---

## ☸️ In production

Docker networks are the local approximation. On Kubernetes the same intent
becomes NetworkPolicies: default deny, server → mail only on `11143` and
`11025`, each backend's egress only to Proton, and the server reachable
from ingress only.
