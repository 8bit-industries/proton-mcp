#!/usr/bin/env bash
# The Bridge container's entrypoint.
#
#   init  the first run, interactive: a gpg key and `pass` store for
#         Bridge's keychain, then Bridge's own command line, where you
#         `login` (2FA works), read the IMAP and SMTP password with `info`,
#         and `exit`.
#   run   the default: Bridge without a terminal, serving IMAP on
#         127.0.0.1:1143 and SMTP on 127.0.0.1:1025. socat relays them on
#         11143 and 11025, for the MCP server on the network the two share,
#         MAIL_NET_SUBNET.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
home=${HOME:?}                               # the vault volume
gnupg_home=${GNUPGHOME:-$home/.gnupg}        # where the keychain's gpg key lives
key_name=${BRIDGE_KEY_NAME:-proton-mcp bridge keychain}  # uid of that key
mode=${1:-run}
subnet=${MAIL_NET_SUBNET:-}                  # mail-net: the clients the relays take

export GNUPGHOME=$gnupg_home

# ── keychain ────────────────────────────────────────────────────────────────
# Bridge keeps its vault key in the system keychain; here that is `pass`,
# encrypted to a gpg key without a passphrase that never leaves the volume.
keychain() {
  if ! gpg --batch --list-secret-keys "$key_name" > /dev/null 2>&1; then
    mkdir -p "$GNUPGHOME"
    chmod 0700 "$GNUPGHOME"
    gpg --batch --pinentry-mode loopback --passphrase '' --quick-generate-key "$key_name" default default never
  fi
  if [ ! -f "$home/.password-store/.gpg-id" ]; then
    pass init "$key_name"
  fi
}

case "$mode" in
  init)
    keychain
    exec bridge --cli
    ;;
  run)
    if [ ! -f "$home/.password-store/.gpg-id" ]; then
      echo "Bridge is not set up yet: run 'docker compose run --rm mail init' first." >&2
      exit 1
    fi
    # The relays: STARTTLS runs end to end through them, to the certificate
    # the MCP server pins. Only clients from mail-net's subnet: the container
    # is on mail-egress too, where the host could reach it. Each runs in a
    # loop that waits for it and starts it again should it stop.
    if [ -z "$subnet" ]; then
      echo "MAIL_NET_SUBNET is not set: compose.yaml sets it." >&2
      exit 1
    fi
    relay() {
      while true; do
        socat "TCP-LISTEN:$1,fork,reuseaddr,range=$subnet" "TCP:127.0.0.1:$2" || true
        sleep 1
      done
    }
    relay 11143 1143 &
    relay 11025 1025 &
    exec bridge --noninteractive
    ;;
  *)
    echo "Usage: entrypoint.sh [init|run]" >&2
    exit 2
    ;;
esac
