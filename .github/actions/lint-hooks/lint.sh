#!/usr/bin/env bash
# lint-hooks: the 'Lint hooks' step of action.yml, and its pre-commit hook.
#
# Fails when a pipeline lacks a job every pipeline has, or when the
# repository's .pre-commit-config.yaml and its pipelines hold different
# checks.
#
# Every pipeline, each .github/workflows/pipeline.*.yaml, calls the
# reusable workflows of detect-changes, scan, lint and security-gate. Its
# checks are the subjects its calls of job.scan.yaml, job.lint.yaml and
# job.test.yaml run: a scan or lint unless switched off, a test only when
# switched on, the image scan never, as it needs an image built in the run.
# A hook counts by its alias, or its id without one, named as the check's
# action is: scan-secrets, lint-shell.
#
# Every hook runs before a push only, none before a commit. Each check hook
# of a tool's own repository or `repo: local` must also be what the
# pipeline runs: over the whole repository (always_run, no file names), at
# the version its action pins, with the same files of .github/configs/. The hooks of 8bit-industries/actions run
# the actions' own scripts, and their pin must be main's commit: ACTIONS_SHA
# on a runner, or else `git ls-remote`.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the copy of the actions it runs from.
actions_sha=${ACTIONS_SHA:-}                       # main's commit of 8bit-industries/actions, when the caller knows it
actions_copy=${ACTIONS_COPY:-false}                # true when the pipeline runs a copy of the actions, not the repository
config=.pre-commit-config.yaml                     # the repository's hooks
required=(detect-changes scan lint security-gate)  # the jobs every pipeline has
action_path=$(cd "$(dirname "$0")" && pwd)         # this action's folder
actions=$(cd "$action_path/.." && pwd)             # the actions it runs with, which hold the pins
actions_repo=https://github.com/8bit-industries/actions # the actions' repository

# ── helpers ─────────────────────────────────────────────────────────────────
problems=0

# repo_of: a jq function, the repository URL of a hook's `repo` as one
# form: https, lower case, without `.git` or a trailing slash, so an SSH URL
# of the actions counts as theirs.
repo_of='def repo_of: tostring | ascii_downcase
  | sub("^(ssh://)?git@github\\.com[:/]"; "https://github.com/")
  | sub("\\.git$"; "") | sub("/+$"; "");'

# json FILE: the YAML file as JSON, with mikefarah's yq (the runners') or
# the Python one, whichever is installed. mikefarah's reads a rev of digits
# alone (or with one e) as a number and writes it back rounded, so every
# number is kept as the text it was written as.
json() {
  if [[ $(yq --version 2>&1) == *mikefarah* ]]; then
    yq -o=json '(.. | select(tag == "!!int" or tag == "!!float")) tag = "!!str"' "$1"
  else
    yq '.' "$1"
  fi
}

# problem <message>: one more problem with the config, as an annotation.
problem() {
  echo "::error file=$config::$1"
  problems=$((problems + 1))
}

# pin <check>: the version the check's action pins, from its action.yml;
# empty when it can't be read. Fails for a check without a pin.
pin() {
  local pattern
  case $1 in
    scan-secrets)      pattern='GITLEAKS_VERSION:[[:space:]]*"?([^"[:space:]]+)' ;;
    scan-workflows)    pattern='[[:space:]]version:[[:space:]]*"?([^"[:space:]]+)' ;;
    scan-dependencies) pattern='uses:[[:space:]]*google/osv-scanner-action/[^#]*#[[:space:]]*([^[:space:]]+)' ;;
    scan-iac)          pattern='[[:space:]]version:[[:space:]]*"?([^"[:space:]]+)' ;;
    lint-workflows)    pattern='rhysd/actionlint:([^@[:space:]]+)@' ;;
    lint-python)       pattern='[[:space:]]version:[[:space:]]*"?([^"[:space:]]+)' ;;
    *) return 1 ;;
  esac
  if [[ -f $actions/$1/action.yml ]]; then
    sed -nE "s|.*$pattern.*|\1|p" "$actions/$1/action.yml" | head -n 1
  fi
}

# configs <check>: the files of .github/configs/ the check's action reads.
configs() {
  case $1 in
    scan-secrets)      echo .gitleaks.toml ;;
    scan-workflows)    echo zizmor.yml ;;
    scan-dependencies) echo osv-scanner.toml ;;
    scan-iac)          echo trivy.yaml .trivyignore ;;
    lint-workflows)    echo actionlint.yaml ;;
    lint-python)       echo ruff.toml ;;
  esac
}

# ── pipelines ───────────────────────────────────────────────────────────────
# Each pipeline's four jobs, its checks, and the globs its checks leave out.
shopt -s nullglob
pipelines=(.github/workflows/pipeline.*.yaml .github/workflows/pipeline.*.yml)

if [[ ${#pipelines[@]} -eq 0 ]]; then
  echo "No pipeline: nothing to check."
  exit 0
fi

checks=""
excludes=""
for pipeline in "${pipelines[@]}"; do
  pipeline_json=$(json "$pipeline")

  # The reusable workflows it calls: detect-changes, scan, lint, test, ...
  called=$(jq -r '.jobs // {} | .[] | .uses // ""
    | capture("job\\.(?<verb>[a-z-]+)\\.ya?ml") | .verb' <<< "$pipeline_json")
  for verb in "${required[@]}"; do
    if ! grep -qxF "$verb" <<< "$called"; then
      echo "::error file=$pipeline::no job calls job.$verb.yaml: every pipeline has detect-changes, scan, lint and security-gate"
      problems=$((problems + 1))
    fi
  done

  checks+=$(jq -r '
    { scan: ["secrets", "workflows", "dependencies", "code", "iac"],
      lint: ["workflows", "shell", "markdown", "python", "agents", "hooks"],
      test: ["shell", "python", "node"] } as $subjects
    | .jobs // {} | .[]
    | (.uses // "" | capture("job\\.(?<verb>scan|lint|test)\\.ya?ml") | .verb) as $verb
    | (.with // {}) as $with
    | $subjects[$verb][]
    | select(if $verb == "test" then $with[.] == true else $with[.] != false end)
    | "\($verb)-\(.)"' <<< "$pipeline_json")$'\n'

  # The globs its scan, lint and test leave out: `<check>\t<glob>`.
  excludes+=$(jq -r '
    { lint: {"shell-exclude": "lint-shell"},
      test: {"shell-exclude": "test-shell", "python-exclude": "test-python"},
      scan: {"dependencies-exclude": "scan-dependencies"} } as $inputs
    | .jobs // {} | .[]
    | (.uses // "" | capture("job\\.(?<verb>scan|lint|test)\\.ya?ml") | .verb) as $verb
    | (.with // {}) as $with
    | $inputs[$verb] | to_entries[]
    | .value as $check | ($with[.key] // "") | tostring | split("\n")[]
    | gsub("^\\s+|\\s+$"; "") | select(length > 0)
    | "\($check)\t\(.)"' <<< "$pipeline_json")$'\n'
done
checks=$(sort -u <<< "$checks" | sed '/^$/d')

# ── hooks ───────────────────────────────────────────────────────────────────
# A hook for every check, and no hook for a check no pipeline runs.
if [[ ! -f $config ]]; then
  echo "::error::no $config: copy it from template.pre-commit-config.yaml of the lint-hooks action"
  exit 1
fi

hooks=$(json "$config" | jq -r '.repos[]?.hooks[]? | .alias // .id' | grep -E '^(scan|lint|test)-' | sort -u || true)

while IFS= read -r check; do
  if [[ -n $check ]] && ! grep -qxF "$check" <<< "$hooks"; then
    problem "$check: the pipeline runs it, but no hook does"
  fi
done <<< "$checks"
while IFS= read -r hook; do
  if [[ -n $hook ]] && ! grep -qxF "$hook" <<< "$checks"; then
    problem "$hook: a hook runs it, but no pipeline does"
  fi
done <<< "$hooks"

# ── stages ──────────────────────────────────────────────────────────────────
# pre-commit installs the push hook alone, every hook runs before a push by
# default, and no check hook runs at another stage.
stages=$(json "$config" | jq -r '
  def only_push: . == ["pre-push"];
  (if (.default_install_hook_types // ["pre-commit"]) | only_push then empty
   else "default_install_hook_types: set it to [pre-push], so `pre-commit install` sets up the push hook alone" end),
  (if (.default_stages // []) | only_push then empty
   else "default_stages: set it to [pre-push], so every hook runs before a push only" end),
  (.repos[]? | .hooks[]? | (.alias // .id) as $check
   | select($check | test("^(scan|lint|test)-"))
   | select(.stages != null and ((.stages - ["pre-push", "push"]) | length) > 0)
   | "\($check) (\(.id)): it runs before a \(.stages | join(", ")); checks run before a push only, so remove its stages")')
while IFS= read -r message; do
  if [[ -n $message ]]; then problem "$message"; fi
done <<< "$stages"

# ── tool hooks ──────────────────────────────────────────────────────────────
# Each check hook but those of 8bit-industries/actions, and those that run
# one of its scripts from this checkout, one line each: check, id, rev,
# whether it runs before a push, whether it runs on every file, language,
# entry and args, split by \x1f. Each must run on every file before a push,
# at its action's version, with the same configs.
sep=$'\x1f'
tool_hooks=$(json "$config" | jq -r --arg actions "$actions_repo" --arg sep "$sep" "$repo_of"'
  (.default_stages // null) as $default
  | .repos[]? | select((.repo | repo_of) != $actions)
  | (.rev // "") as $rev
  | .hooks[]? | (.alias // .id) as $check
  | select($check | test("^(scan|lint|test)-"))
  | select((.entry // "") | startswith(".github/actions/") | not)
  | ((.stages // $default) | . == null or any(.[]; . == "pre-push" or . == "push")) as $push
  | [$check, .id, $rev, $push, (.always_run == true and .pass_filenames == false),
     (.language // ""), (.entry // ""), ((.args // []) | join(" "))]
  | map(tostring) | join($sep)')

while IFS=$sep read -r check id rev push whole language entry args; do
  [[ -n $check ]] || continue

  if [[ $push == true && $whole != true ]]; then
    problem "$check ($id): a push checks only the changed files; set always_run: true and pass_filenames: false"
  fi

  # The version: the repository's rev, or the image's tag for a local image.
  # A rev frozen at a commit counts by the release in its `# frozen:` comment.
  version=$rev
  if [[ $rev =~ ^[0-9a-f]{40}$ ]]; then
    frozen=$(sed -nE "s/^[[:space:]]*rev:[[:space:]]*['\"]?${rev}['\"]?[[:space:]]*#[[:space:]]*frozen:[[:space:]]*([^[:space:]]+).*/\1/p" "$config" | head -n 1)
    version=${frozen:-$rev}
  fi
  # An image's tag, without its digest, and not a registry's port.
  if [[ $language == docker_image ]]; then
    image=${entry%% *}
    image=${image%%@*}
    version=""
    [[ ${image##*/} == *:* ]] && version=${image##*:}
  fi
  if [[ -n $version ]] && want=$(pin "$check"); then
    if [[ -z $want ]]; then
      problem "$check ($id): can't read the version $actions/$check/action.yml pins"
    elif [[ ${version#v} != "${want#v}" ]]; then
      problem "$check ($id): the hook runs $version, its action pins $want; set the hook to $want"
    fi
  fi

  for file in $(configs "$check"); do
    path=.github/configs/$file
    if [[ -f $path && " $entry $args" != *"$path"* ]]; then
      problem "$check ($id): the repository has $path and the hook doesn't read it; pass it as the pipeline does"
    elif [[ ! -f $path && " $entry $args" == *"$path"* ]]; then
      problem "$check ($id): the hook reads $path, which the repository doesn't have; remove it from the hook's args"
    fi
  done
done <<< "$tool_hooks"

# ── exclusions ──────────────────────────────────────────────────────────────
# The globs every hook of the shell lint, the shell and Python tests and the
# dependency scan leaves out, its own and those of 8bit-industries/actions alike: its
# args, or osv-scanner's --x-exclude=g: ones. They must be the pipelines'.
hook_excludes=$(json "$config" | jq -r '
  .repos[]? | .hooks[]? | (.alias // .id) as $check
  | select($check == "lint-shell" or $check == "test-shell" or $check == "test-python" or $check == "scan-dependencies")
  | (.args // [])[] | tostring
  | if $check == "scan-dependencies" then capture("^--x-exclude=g:(?<glob>.*)$").glob else . end
  | "\($check)\t\(.)"')
for check in lint-shell test-shell test-python scan-dependencies; do
  grep -qxF "$check" <<< "$hooks" || continue
  want=$(grep -F "$check"$'\t' <<< "$excludes" | cut -f 2- | sort -u || true)
  got=$(grep -F "$check"$'\t' <<< "$hook_excludes" | cut -f 2- | sort -u || true)
  arg=''
  if [[ $check == scan-dependencies ]]; then arg='--x-exclude=g:'; fi
  while IFS= read -r glob; do
    if [[ -n $glob ]]; then problem "$check: the pipeline leaves out $glob and the hook doesn't; add $arg$glob to its args"; fi
  done < <(comm -23 <(printf '%s\n' "$want") <(printf '%s\n' "$got"))
  while IFS= read -r glob; do
    if [[ -n $glob ]]; then problem "$check: the hook leaves out $glob, which the pipeline checks; remove $arg$glob from its args"; fi
  done < <(comm -13 <(printf '%s\n' "$want") <(printf '%s\n' "$got"))
done

# ── pins ────────────────────────────────────────────────────────────────────
# The pins of 8bit-industries/actions, against main's commit.
actions_pins=$(json "$config" | jq -r --arg actions "$actions_repo" "$repo_of"'
  .repos[]? | select((.repo | repo_of) == $actions) | .rev // ""')
if [[ -n $actions_pins && $actions_copy == true ]]; then
  echo "The pipeline runs a copy of the actions: its pins of $actions_repo are not compared with main."
elif [[ -n $actions_pins ]]; then
  main=$actions_sha
  if [[ -n $main ]]; then
    echo "main's commit of $actions_repo, from ACTIONS_SHA: $main"
  else
    main=$(GIT_TERMINAL_PROMPT=0 git ls-remote "$actions_repo" refs/heads/main 2> /dev/null | cut -f 1) || main=""
    echo "main's commit of $actions_repo, from git ls-remote: ${main:-none}"
  fi
  if [[ -z $main ]]; then
    problem "can't learn main's commit of $actions_repo: set ACTIONS_SHA, or give git access to it"
  else
    while IFS= read -r rev; do
      if [[ $rev != "$main" ]]; then
        problem "$actions_repo is pinned at $rev, main is $main: pre-commit autoupdate --freeze --repo $actions_repo"
      fi
    done <<< "$actions_pins"
  fi
fi

# ── verdict ─────────────────────────────────────────────────────────────────
if [[ $problems -gt 0 ]]; then
  echo "$problems problems with the pipelines and $config."
  exit 1
fi
echo "Every pipeline has its four jobs, and $config runs their checks over the whole repository, as their actions do: $(tr '\n' ' ' <<< "$checks")"
