#!/usr/bin/env bash
# lint-agents: the 'Lint agent files' step of action.yml.
#
# Holds the AGENTS.md at the root of the repository to the template, the
# repository's own .github/configs/agent-linter.md when it has one,
# otherwise the shared default in .github/configs, beside these actions, and
# fails on every CLAUDE.md: agents read AGENTS.md. Only the root AGENTS.md
# is held to the template; one deeper in the tree, such as one a framework
# writes, is not. The findings go to the Report step as SARIF.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?} # this action's directory
runner_temp=${RUNNER_TEMP:?}        # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}    # file the step's outputs are appended to
repository=${REPOSITORY-}           # owner/name, as Prepare found it; empty when unknown
tool=${TOOL:-agent-linter}          # the tool, for the line above its output

# ── helpers ─────────────────────────────────────────────────────────────────
# tool_start and tool_end, the lines around the tool's own output, and
# own_config, the test that picks the configuration.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"

# ── template ────────────────────────────────────────────────────────────────
# The repository's own .github/configs/agent-linter.md or, without one, the
# shared default, the same for a public and a private repository.
config=.github/configs/agent-linter.md
if ! own_config agent-linter.md; then config="$action_path/../../configs/agent-linter.md"; fi
echo "Config: $config"

# ── reports ─────────────────────────────────────────────────────────────────
# Where the SARIF goes, set as the step's output before the lint runs, so
# the Report step finds it on a failure too.
reports="$runner_temp/$(basename "$action_path").reports"
mkdir -p "$reports"
echo "reports=${reports}" >> "$github_output"

# ── files ───────────────────────────────────────────────────────────────────
# Of the tracked files Prepare left in after the exclusions, every
# CLAUDE.md; and the root AGENTS.md.
prefix="$runner_temp/$(basename "$action_path")"
mapfile -d '' -t tracked < "$prefix.included"
agents=""
claude=()
for file in "${tracked[@]}"; do
  case "$file" in
    CLAUDE.md | */CLAUDE.md) claude+=("$file") ;;
  esac
done
# The root AGENTS.md whatever the paths and exclusions: they narrow where
# CLAUDE.md is looked for, but the repository has one AGENTS.md to hold to
# the template.
if git ls-files --error-unmatch -- AGENTS.md > /dev/null 2>&1; then agents=AGENTS.md; fi

# ── lint ────────────────────────────────────────────────────────────────────
# One finding per line, `<file>\t<line>\t<rule>\t<message>`. template.awk
# exits 2 when it cannot read the template, which fails the step with its
# own message.
findings="$reports/agents.tsv"
: > "$findings"
tool_start "$tool"
if [ -z "$agents" ]; then
  printf 'AGENTS.md\t1\tAGENTS001\tno AGENTS.md at the root of the repository\n' >> "$findings"
else
  status=0
  awk -v template="$config" -v repository="${repository#*/}" \
    -f "$action_path/template.awk" "$agents" > "$reports/template.tsv" || status=$?
  if [ "$status" -ne 0 ]; then tool_end; exit "$status"; fi
  sed 's/^/AGENTS.md\t/' "$reports/template.tsv" >> "$findings"
  rm -f "$reports/template.tsv"
fi
for file in "${claude[@]}"; do
  printf '%s\t1\tAGENTS002\ta CLAUDE.md: agents read AGENTS.md, so its instructions go there\n' "$file" >> "$findings"
done
cut -f 1,2,4 "$findings" | sed 's/\t/:/; s/\t/: /'
tool_end

# ── SARIF ───────────────────────────────────────────────────────────────────
# One result per finding, every one an error.
jq -R -s '{
  version: "2.1.0",
  "$schema": "https://json.schemastore.org/sarif-2.1.0.json",
  runs: [{
    tool: { driver: {
      name: "agent-linter",
      rules: [
        { id: "AGENTS001", shortDescription: { text: "The repository has an AGENTS.md at its root" } },
        { id: "AGENTS002", shortDescription: { text: "The repository has no CLAUDE.md" } },
        { id: "AGENTS003", shortDescription: { text: "The headings of AGENTS.md are the template'"'"'s" } },
        { id: "AGENTS004", shortDescription: { text: "Each section of AGENTS.md has the template'"'"'s text" } }
      ]
    } },
    results: [split("\n")[] | select(length > 0) | split("\t") | {
      ruleId: .[2],
      level: "error",
      message: { text: .[3] },
      locations: [{ physicalLocation: {
        artifactLocation: { uri: .[0] },
        region: { startLine: (.[1] | tonumber) }
      } }]
    }]
  }]
}' "$findings" > "$reports/agents.sarif"
count=$(wc -l < "$findings")
rm -f "$findings"
if [ "$count" -gt 0 ]; then exit 1; fi
