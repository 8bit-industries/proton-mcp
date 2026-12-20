#!/usr/bin/env bash
# lint-shell: its pre-commit hook.
#
# lint.sh, as the action runs it, so it picks the same files and reads the
# same .shellcheckrc, with the image of shellcheck at the release the
# action pins.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# The hook's args are the globs the pipeline's shell-exclude leaves out;
# lint.sh reads them.
action_path=$(cd "$(dirname "$0")" && pwd) # this action's folder
# The release SHELLCHECK_VERSION of action.yml names, pinned by its digest.
image=docker.io/koalaman/shellcheck:v0.12.0@sha256:58f379f5dc85dd049c9795f66706745f7cf9c8638f5149f4a5b87c0d42de4149

if ! command -v docker > /dev/null; then
  echo "error: the shell lint needs Docker" >&2
  exit 1
fi

# ── shellcheck ──────────────────────────────────────────────────────────────
# A shellcheck for lint.sh to find first on the PATH, which runs the image
# over the repository, mounted read-only and labelled for SELinux.
shim=$(mktemp -d)
trap 'rm -rf "$shim"' EXIT
cat > "$shim/shellcheck" <<SHIM
#!/usr/bin/env bash
exec docker run --rm -v "\$PWD:/mnt:ro,z" -w /mnt $image "\$@"
SHIM
chmod +x "$shim/shellcheck"

# ── lint ────────────────────────────────────────────────────────────────────
PATH="$shim:$PATH" "$action_path/lint.sh" "$@"
