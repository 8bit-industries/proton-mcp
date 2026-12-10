#!/usr/bin/env bash
# The build-tarball action's Package step: the assets of a release, from
# the commit checked out. proton-mcp.tar.gz holds the tracked files under
# proton-mcp/, with a VERSION file holding the tag and FILES listing them;
# proton-mcp.tar.gz.sha256 its checksum, which install.sh checks before it
# unpacks anything; and install.sh itself, which
# releases/latest/download/install.sh serves.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment, set by action.yml.
version=${VERSION:?}  # the version, without v: 1.2.0, or 1.2.0-pr.12.3 on a pull request
out=${OUT_DIR:?}      # where the assets go, empty or new

# ── tarball ─────────────────────────────────────────────────────────────────
# The tracked files only, as git has them, so nothing of the build lands in
# it. Owner and order fixed, and the commit's time on every file, so the same
# commit gives the same bytes.
staging=$(mktemp -d)
trap 'rm -rf "$staging"' EXIT
git archive --format=tar --prefix=proton-mcp/ HEAD | tar -x -C "$staging"
printf 'v%s\n' "$version" > "$staging/proton-mcp/VERSION"
# FILES: every file of the release, itself included, so install.sh can tell
# them from the installation's own when a newer release replaces them.
(cd "$staging/proton-mcp" && { find . \( -type f -o -type l \) | sed 's|^\./||'; echo FILES; } | LC_ALL=C sort -u > FILES)
mkdir -p "$out"
tar -c -C "$staging" --sort=name --owner=0 --group=0 --numeric-owner \
  --mtime="@$(git log -1 --format=%ct)" proton-mcp | gzip -n > "$out/proton-mcp.tar.gz"

# ── checksum and installer ──────────────────────────────────────────────────
(cd "$out" && sha256sum proton-mcp.tar.gz > proton-mcp.tar.gz.sha256)
cp install.sh "$out/install.sh"
ls -l "$out"
cat "$out/proton-mcp.tar.gz.sha256"
