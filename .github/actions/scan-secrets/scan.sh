#!/usr/bin/env bash
# scan-secrets: the 'Scan history' step of action.yml.
#
# The repository's own .github/configs/secret-scanner.public.toml or
# secret-scanner.toml when it has one, otherwise the shared default in
# .github/configs, beside these actions: secret-scanner.public.toml in a
# public repository, which also fails on a private repository's name.
# Neither scan reads what default.ignore beside this script and the
# repository's .github/configs/secret-scanner.ignore leave out.
#
# The scan-secrets pre-commit hook runs it too, before a commit: the same
# history scan as the Pipeline, with the same gitleaks and config, and then
# what is staged, which no commit holds yet.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}  # this action's directory
runner_temp=${RUNNER_TEMP:?}         # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}     # file the step's outputs are appended to
# true: scan the staged changes too, after the history. Unset on a runner;
# the scan-secrets pre-commit hook sets it.
staged=${STAGED:-false}
tool=${TOOL:-gitleaks}  # tool and version, for the line above its output; its name when unset
visibility=${VISIBILITY-} # public, private or internal, as Prepare found it; empty when unknown

# ── helpers ─────────────────────────────────────────────────────────────────
# tool_start and tool_end, the lines around the tool's own output; cover,
# which names what the exclusions leave out; regex and toml, which write a
# path into the staged scan's config.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"
# shellcheck source=../../scripts/exclusions.sh
. "$action_path/../../scripts/exclusions.sh"

# regex <text>: the text as a Go regular expression that matches it
# literally.
regex() { printf '%s' "$1" | sed 's/[][\\.+*?(){}|^$]/\\&/g'; }

# toml <text>: the text inside a TOML basic string, "…".
toml() {
  local text=${1//\\/\\\\}
  printf '%s' "${text//\"/\\\"}"
}

# ── config ──────────────────────────────────────────────────────────────────
# The repository's own secret-scanner.public.toml, which a repository about
# to go public copies from the org default, then its own
# secret-scanner.toml, then the shared default: the public one in a public
# repository. own_config, as Prepare tests it, so the heading and the scan
# agree; a Copy's copied defaults are not the repository's own. A Copy has
# the public default copied as secret-scanner.toml, and no
# secret-scanner.public.toml beside it.
defaults="$action_path/../../configs"
if own_config secret-scanner.public.toml; then
  config=.github/configs/secret-scanner.public.toml
elif own_config secret-scanner.toml; then
  config=.github/configs/secret-scanner.toml
elif [ "$visibility" = public ] && [ -f "$defaults/secret-scanner.public.toml" ]; then
  config="$defaults/secret-scanner.public.toml"
else
  config="$defaults/secret-scanner.toml"
fi
echo "Config: $config"

# ── reports ─────────────────────────────────────────────────────────────────
# Where the SARIF goes, set as the step's output before the scanner
# runs, so the Report step finds it on a failure too.
reports="$runner_temp/$(basename "$action_path").reports"
mkdir -p "$reports"
echo "reports=${reports}" >> "$github_output"

# ── paths ───────────────────────────────────────────────────────────────────
# The paths Prepare wrote, then each glob of the exclusions as a pathspec
# that leaves out what it matches (`:(exclude,glob)`, as Prepare matched
# them), in the one --log-opts string gitleaks splits on spaces: a path or a
# glob with a space cannot be given. Giving --log-opts replaces gitleaks' own
# (`--full-history --all`), so they are repeated: every branch and tag the
# checkout fetched is scanned.
prefix="$runner_temp/$(basename "$action_path")"
mapfile -d '' -t paths < "$prefix.paths"
mapfile -d '' -t globs < "$prefix.globs"
for path in "${paths[@]}"; do
  case "$path" in
    *[[:space:]]*) echo "::error::a path with a space cannot be scanned: '${path}'"; exit 2 ;;
  esac
done
for glob in "${globs[@]}"; do
  case "$glob" in
    *[[:space:]]*) echo "::error::an exclusion with a space cannot be given to the scan: '${glob}'"; exit 2 ;;
  esac
done
pathspecs=("${paths[@]}" "${globs[@]/#/:(exclude,glob)}")
log_opts="--full-history --all -- ${pathspecs[*]}"

# ── scan ────────────────────────────────────────────────────────────────────
# gitleaks over the history of the paths, secrets redacted. Before a
# repository's first commit there is none, only what is staged.
status=0
tool_start "$tool"
if [ "$staged" != true ] || git rev-parse -q --verify HEAD > /dev/null; then
  gitleaks git --config "$config" --redact --verbose --exit-code 1 --log-opts "$log_opts" \
    --report-format sarif --report-path "$reports/secrets.sarif" || status=$?
fi

# ── staged ──────────────────────────────────────────────────────────────────
# Then what the commit being made would add, into a report of its own beside
# the history's. --log-level warn keeps a clean scan quiet.
#
# gitleaks reads the staged diff whole, without pathspecs. When the
# exclusions leave anything out, it reads a config of its own instead, which
# extends the one above and allows every path they leave out: each file,
# or each directory they leave out whole, as Prepare split them from the
# index, which holds what is staged.
staged_config=$config
if [ "$staged" = true ] && [ -s "$prefix.excluded" ]; then
  staged_config="$prefix.staged.toml"
  {
    printf '# scan-secrets: %s, and what the exclusions leave out.\n' "$config"
    printf '[extend]\npath = "%s"\n\n' "$(toml "$(realpath "$config")")"
    printf '[[allowlists]]\ndescription = "left out by default.ignore and .github/configs/secret-scanner.ignore"\npaths = [\n'
    while IFS= read -r -d '' entry; do
      case "$entry" in
        ./) pattern="^" ;;
        */) pattern="^$(regex "$entry")" ;;
        *) pattern="^$(regex "$entry")\$" ;;
      esac
      printf '  "%s",\n' "$(toml "$pattern")"
    done < <(cover "$prefix.excluded" "$prefix.included" "${paths[@]}")
    printf ']\n'
  } > "$staged_config"
  echo "Staged config: $staged_config, extending $config"
fi
if [ "$staged" = true ]; then
  gitleaks git --pre-commit --staged --config "$staged_config" --redact --verbose --exit-code 1 \
    --no-banner --log-level warn --report-format sarif --report-path "$reports/secrets-staged.sarif" \
    || { code=$?; if [ "$status" -eq 0 ] || [ "$code" -gt "$status" ]; then status=$code; fi; }
fi
tool_end
exit "$status"
