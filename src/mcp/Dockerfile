# The MCP server: Python with the dependencies uv.lock pins, as an
# unprivileged user. uv is only in the build stage.

FROM ghcr.io/astral-sh/uv:0.13.9@sha256:d3b601f0c7b118bc1753febf7c41cc80981df678445e0254284eecf84db79a7d AS uv

# ── build ────────────────────────────────────────────────────────────────────
FROM python:3.14-slim-trixie@sha256:f184ac0582d6fbb935f7398493e0e2dc0a378afb0ee0ce9fe9cf42529e419f76 AS build

COPY --from=uv /uv /usr/local/bin/uv
# The lock's exact versions, each checked against its hash; wheels only, so
# no package runs a build script; the image's own Python, never a download.
ENV UV_PROJECT_ENVIRONMENT=/opt/venv \
    UV_COMPILE_BYTECODE=1 \
    UV_LINK_MODE=copy \
    UV_PYTHON_DOWNLOADS=never
WORKDIR /app
COPY pyproject.toml uv.lock ./
RUN uv sync --frozen --no-dev --no-build

# ── runtime ──────────────────────────────────────────────────────────────────
FROM python:3.14-slim-trixie@sha256:f184ac0582d6fbb935f7398493e0e2dc0a378afb0ee0ce9fe9cf42529e419f76

# openssl's (3.5.10) and glibc's (2.41-12+deb13u6) Debian security
# updates, newer than the newest base image: by name, so nothing else
# changes. Drop each once the base has it. Then the base image's own pip,
# which nothing runs: the server's packages are in /opt/venv, which has no
# pip. Then the user: compose runs it as the owner of the secret files
# instead, so the state folder is writable by any user, sticky like /tmp.
RUN apt-get update \
 && apt-get install --yes --no-install-recommends --only-upgrade \
      libc-bin libc6 libssl3t64 openssl openssl-provider-legacy \
 && apt-get clean \
 && rm -rf /var/lib/apt/lists/* \
 && python -m pip uninstall --yes --no-cache-dir --root-user-action=ignore pip \
 && useradd --no-create-home --uid 10002 --user-group mcp \
 && install -d -m 1777 /var/lib/proton-mcp

COPY --from=build /opt/venv /opt/venv
COPY proton_mcp /app/proton_mcp

ENV PATH=/opt/venv/bin:$PATH \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1
WORKDIR /app
USER mcp

ENTRYPOINT ["python", "-m", "proton_mcp"]
CMD ["serve"]
