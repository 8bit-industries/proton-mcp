# The proxy: the one container on a network with a way out, so the published
# port reaches the MCP server while the server itself stays on internal
# networks only. socat passes the TCP stream through as it is.

FROM debian:trixie-slim@sha256:353279db7fe205451ab3aaf24621c31ce51c344b72fc8a1e9e8003dc03833747

# socat brings in libssl: openssl's Debian security update (3.5.10), and
# glibc's (2.41-12+deb13u6), newer than the newest base image, by name as
# the server's. Drop each once the base has it.
RUN apt-get update \
 && apt-get install --yes --no-install-recommends socat \
 && apt-get install --yes --no-install-recommends --only-upgrade \
      libc-bin libc6 libssl3t64 openssl-provider-legacy \
 && apt-get clean \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --no-create-home --uid 10002 --user-group proton-proxy

USER proton-proxy

ENTRYPOINT ["socat", "TCP-LISTEN:8080,fork,reuseaddr", "TCP:server:8080"]
