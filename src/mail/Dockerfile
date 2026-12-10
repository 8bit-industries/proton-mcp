# Proton Mail Bridge, from Proton's own signed release, as an image.
#
# Proton publishes Bridge for Linux only as signed .deb and .rpm packages,
# for amd64 only. The fetch stage downloads the pinned .deb, checks Proton's
# signing key against a pinned fingerprint and the package against the key,
# and keeps only the command-line `bridge` binary: no Qt GUI.

# ── fetch ────────────────────────────────────────────────────────────────────
FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0 AS fetch

# src/mail/VERSION is the Bridge release, bumped by a pull request.
# src/mail/PROTON_SIGNING_KEY is the fingerprint of Proton's Bridge signing key, the
# same in the release on GitHub and on proton.me/download/bridge/; its long
# key ID, E2C75D68E6234B07, is the one Proton's verification guide names.

RUN apt-get update \
 && apt-get install --yes --no-install-recommends ca-certificates curl gnupg \
 && apt-get clean \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /fetch
COPY VERSION PROTON_SIGNING_KEY /fetch/
SHELL ["/bin/bash", "-o", "pipefail", "-c"]
RUN BRIDGE_VERSION=$(tr -d '[:space:]' < /fetch/VERSION) \
 && PROTON_SIGNING_KEY=$(tr -d '[:space:]' < /fetch/PROTON_SIGNING_KEY) \
 && [[ "${BRIDGE_VERSION}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
 && [[ "${PROTON_SIGNING_KEY}" =~ ^[0-9A-F]{40}$ ]] \
 && base="https://github.com/ProtonMail/proton-bridge/releases/download/v${BRIDGE_VERSION}" \
 && deb="protonmail-bridge_${BRIDGE_VERSION}-1_amd64.deb" \
 && curl --fail --silent --show-error --location --proto '=https' --tlsv1.2 \
      --remote-name "${base}/${deb}" \
      --remote-name "${base}/${deb}.sig" \
      --remote-name "${base}/bridge_pubkey.gpg" \
 && export GNUPGHOME=/fetch/gnupg && mkdir -m 0700 "${GNUPGHOME}" \
 && gpg --batch --quiet --import bridge_pubkey.gpg \
 && fingerprint=$(gpg --batch --with-colons --fingerprint | awk -F: '/^fpr:/ { print $10; exit }') \
 && if [ "${fingerprint}" != "${PROTON_SIGNING_KEY}" ]; then \
      echo "Unexpected signing key ${fingerprint}" >&2; exit 1; fi \
 && gpg --batch --status-fd 1 --verify "${deb}.sig" "${deb}" | grep --quiet "^\[GNUPG:\] VALIDSIG ${PROTON_SIGNING_KEY} " \
 && dpkg-deb --extract "${deb}" /fetch/root \
 && install -D -m 0755 /fetch/root/usr/lib/protonmail/bridge/bridge /out/bridge

# ── runtime ──────────────────────────────────────────────────────────────────
FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0

# What the `bridge` binary links against, and `pass` with gnupg: Bridge's
# keychain in a container without D-Bus. tini reaps and forwards signals.
# socat relays Bridge's loopback ports to the network shared with the MCP
# server: Bridge itself listens on 127.0.0.1 only.
# Then glibc's Debian security update (2.41-12+deb13u6), newer than the
# newest base image: by name, so nothing else changes. Drop it once the base
# has it.
RUN apt-get update \
 && apt-get install --yes --no-install-recommends \
      ca-certificates gnupg libfido2-1 libglib2.0-0t64 libsecret-1-0 pass socat tini \
 && apt-get install --yes --no-install-recommends --only-upgrade \
      libc-bin libc6 \
 && apt-get clean \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --create-home --home-dir /home/proton-mail --uid 10001 --user-group proton-mail \
 && ln -s /home/proton-mail /home/bridge

COPY --from=fetch /out/bridge /usr/local/bin/bridge
COPY --chmod=0755 entrypoint.sh /usr/local/bin/entrypoint.sh

# The vault, the gpg key and the password store all live under HOME, which
# compose mounts as a volume. HOME was /home/bridge before, and Bridge keeps
# its cache's absolute path in its vault: the link above keeps such a vault
# working.
ENV HOME=/home/proton-mail
USER proton-mail
WORKDIR /home/proton-mail

ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/entrypoint.sh"]
CMD ["run"]
