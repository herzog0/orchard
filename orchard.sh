#!/usr/bin/env bash
# orchard installer - https://teodoro.sh/orchard.sh
#
# Installs, updates, or removes the orchard-bootstrap Claude Code skill at
# ~/.claude/skills/orchard-bootstrap/. Menu-driven via fzf, a required
# dependency - offers to install it if it's missing. macOS and Linux only.
#
# Usage:
#   curl -fsSL https://teodoro.sh/orchard.sh | bash
#   curl -fsSL https://raw.githubusercontent.com/herzog0/orchard/main/orchard.sh | bash
#
# Requires an interactive terminal (the menu and its confirmations read from
# /dev/tty) - this can't be driven from a fully non-interactive/headless shell.
#
# GENERATED FILE - do not hand-edit. Rebuilt by scripts/generate_installer.py
# from the live SKILL.md/references/ in this repo.
set -euo pipefail

SKILL_DIR="$HOME/.claude/skills/orchard-bootstrap"
OLD_SKILL_DIR="$HOME/.claude/skills/orchard"

# -----------------------------------------------------------------------
# One-time rename migration: the skill used to install as "orchard" - if
# that old path exists and isn't just a leftover symlink/copy of the new one,
# flag it once so it doesn't sit around invisibly alongside the new name.
# -----------------------------------------------------------------------
if [ -e "$OLD_SKILL_DIR" ] && [ "$OLD_SKILL_DIR" != "$SKILL_DIR" ]; then
  echo "Found an old install at $OLD_SKILL_DIR - this skill is now named"
  echo "orchard-bootstrap and installs to $SKILL_DIR instead."
  printf "Remove the old one now? [y/N] "
  read -r reply </dev/tty || reply=""
  case "$reply" in
    y|Y|yes|YES) rm -rf "$OLD_SKILL_DIR"; echo "Removed $OLD_SKILL_DIR." ;;
    *) echo "Leaving $OLD_SKILL_DIR in place - remove it yourself whenever you like." ;;
  esac
  echo ""
fi

# -----------------------------------------------------------------------
# OS detection - macOS and Linux only, nothing else is supported.
# -----------------------------------------------------------------------
case "$(uname -s)" in
  Darwin) ORCHARD_OS=macos ;;
  Linux)  ORCHARD_OS=linux ;;
  *)
    echo "orchard's installer only supports macOS and Linux." >&2
    exit 1
    ;;
esac

# -----------------------------------------------------------------------
# fzf - the installer's first dependency, and a mandatory one: every option
# below (create / update / clean up) is chosen through an fzf menu, so there
# is nothing this script can usefully do without it.
# -----------------------------------------------------------------------
fzf_install_cmd() {
  if [ "$ORCHARD_OS" = macos ]; then
    command -v brew >/dev/null 2>&1 && { echo "brew install fzf"; return 0; }
  else
    if command -v apt-get >/dev/null 2>&1; then echo "sudo apt-get install -y fzf"; return 0; fi
    if command -v dnf >/dev/null 2>&1; then echo "sudo dnf install -y fzf"; return 0; fi
    if command -v pacman >/dev/null 2>&1; then echo "sudo pacman -S --noconfirm fzf"; return 0; fi
    if command -v zypper >/dev/null 2>&1; then echo "sudo zypper install -y fzf"; return 0; fi
    if command -v apk >/dev/null 2>&1; then echo "sudo apk add fzf"; return 0; fi
  fi
  return 1
}

if ! command -v fzf >/dev/null 2>&1; then
  echo "orchard requires fzf for its install/update/clean-up menu - it's not on your PATH."
  if cmd="$(fzf_install_cmd)"; then
    echo ""
    echo "Install it now with:"
    echo "  $cmd"
    printf "Proceed? [y/N] "
    read -r reply </dev/tty || reply=""
    case "$reply" in
      y|Y|yes|YES) ;;
      *) echo "fzf is required to continue - aborting." >&2; exit 1 ;;
    esac
    eval "$cmd"
    command -v fzf >/dev/null 2>&1 || { echo "fzf install did not succeed - aborting." >&2; exit 1; }
    echo "fzf installed."
  else
    echo "No supported package manager found for fzf on this system." >&2
    echo "Install it yourself (https://github.com/junegunn/fzf#installation), then re-run this installer." >&2
    exit 1
  fi
fi

# -----------------------------------------------------------------------
# The generation registry - written by the /orchard-bootstrap skill itself (inside a
# Claude Code session, per SKILL.md step 4), not by this installer. It lives
# outside SKILL_DIR on purpose: removing the orchard-bootstrap skill must never orphan
# it, since it's what lets a later "clean up" find per-project CLIs/skills
# orchard generated, long after the skill that made them may itself be gone.
# One row per bootstrap: alias, project root, CLI dir, that dir's git root,
# its path relative to the git root, comma-separated companion skill dirs,
# the "[orchard] initial generation" marker commit's SHA, creation date.
# -----------------------------------------------------------------------
ORCHARD_REGISTRY="$HOME/.claude/orchard/generated.tsv"

registry_has_entries() {
  [ -f "$ORCHARD_REGISTRY" ] || return 1
  awk -F'\t' '$1 != "" && $1 !~ /^#/ { found=1 } END { exit !found }' "$ORCHARD_REGISTRY"
}

# -----------------------------------------------------------------------
# Menu - contextual on whether orchard is already installed and on whether
# the registry above has anything a "clean up" could act on. Never offers
# "update" against nothing; "clean up" always removes only what's picked,
# never a git worktree, and never anything a project-specific CLI wasn't
# itself confirmed to have generated.
# -----------------------------------------------------------------------
menu=()
if [ -e "$SKILL_DIR" ]; then
  menu+=("Update - overwrite $SKILL_DIR with the current published version")
else
  menu+=("Create - install the orchard-bootstrap skill to $SKILL_DIR")
fi
if [ -e "$SKILL_DIR" ] || registry_has_entries; then
  menu+=("Clean up - remove the orchard-bootstrap skill and/or per-project CLIs/skills it generated")
fi

choice="$(printf '%s\n' "${menu[@]}" | fzf --prompt="orchard> " --height=40% --reverse --header="Enter: choose   Esc: cancel")"
[ -n "${choice:-}" ] || { echo "Cancelled."; exit 0; }

if [[ "$choice" == "Clean up"* ]]; then
  labels=(); kinds=(); aliases=(); project_roots=(); cli_dirs=(); git_roots=(); rel_paths=(); skills_csvs=(); marker_shas=()

  if [ -e "$SKILL_DIR" ]; then
    labels+=("orchard-bootstrap skill itself - $SKILL_DIR")
    kinds+=("SKILL"); aliases+=(""); project_roots+=(""); cli_dirs+=(""); git_roots+=(""); rel_paths+=(""); skills_csvs+=(""); marker_shas+=("")
  fi

  if [ -f "$ORCHARD_REGISTRY" ]; then
    # shellcheck disable=SC2034  # r_created is read for column alignment, not displayed
    while IFS=$'\t' read -r r_alias r_project r_clidir r_gitroot r_relpath r_skills r_marker r_created; do
      case "$r_alias" in ""|"#"*) continue ;; esac
      labels+=("${r_alias} CLI for ${r_project} - ${r_clidir}")
      kinds+=("PROJECT")
      aliases+=("$r_alias"); project_roots+=("$r_project"); cli_dirs+=("$r_clidir")
      git_roots+=("$r_gitroot"); rel_paths+=("$r_relpath"); skills_csvs+=("$r_skills"); marker_shas+=("$r_marker")
    done < "$ORCHARD_REGISTRY"
  fi

  picks="$(printf '%s\n' "${labels[@]}" | fzf --multi --prompt="clean up> " --height=40% --reverse --header="Tab: mark   Enter: confirm   Esc: cancel")"
  [ -n "${picks:-}" ] || { echo "Cancelled."; exit 0; }

  removed=(); left_alone=()

  while IFS= read -r label; do
    idx=-1
    for i in "${!labels[@]}"; do
      [ "${labels[$i]}" = "$label" ] && { idx=$i; break; }
    done
    [ "$idx" -ge 0 ] || continue

    if [ "${kinds[$idx]}" = "SKILL" ]; then
      echo ""
      echo "--- orchard-bootstrap skill - $SKILL_DIR ---"
      echo "This removes $SKILL_DIR only - never a git worktree, never anything under"
      echo "the registry entries above."
      printf "Remove it? [y/N] "
      read -r reply </dev/tty || reply=""
      case "$reply" in
        y|Y|yes|YES) rm -rf "$SKILL_DIR"; removed+=("$SKILL_DIR"); ;;
        *) left_alone+=("$SKILL_DIR (skipped by choice)") ;;
      esac
      continue
    fi

    alias_="${aliases[$idx]}"; project="${project_roots[$idx]}"; clidir="${cli_dirs[$idx]}"
    gitroot="${git_roots[$idx]}"; relpath="${rel_paths[$idx]}"; skillscsv="${skills_csvs[$idx]}"; marker="${marker_shas[$idx]}"

    echo ""
    echo "--- ${alias_} (project: ${project}) ---"

    if [ ! -d "$clidir" ]; then
      echo "$clidir no longer exists - clearing its registry entry only."
      awk -F'\t' -v a="$alias_" 'BEGIN{OFS="\t"} $1 != a' "$ORCHARD_REGISTRY" > "${ORCHARD_REGISTRY}.tmp" && mv "${ORCHARD_REGISTRY}.tmp" "$ORCHARD_REGISTRY"
      continue
    fi

    foreign=""
    if [ -n "$gitroot" ] && [ -n "$marker" ] && git -C "$gitroot" cat-file -e "${marker}^{commit}" 2>/dev/null; then
      foreign="$(git -C "$gitroot" log --format='%s' "${marker}..HEAD" -- "$relpath" 2>/dev/null | grep -v '^\[orchard\]' || true)"
    else
      foreign="(unable to verify - marker commit not found; treating as unsafe)"
    fi

    if [ -n "$foreign" ]; then
      echo "SKIPPING - this has commits orchard did not make:"
      while IFS= read -r line; do echo "    $line"; done <<< "$foreign"
      echo "Remove it yourself once you're sure, then re-run clean up to clear the registry entry:"
      echo "  rm -rf \"$clidir\""
      IFS=',' read -ra sdirs <<< "$skillscsv"
      for sd in "${sdirs[@]}"; do
        [ -n "$sd" ] && echo "  rm -rf \"$sd\""
      done
      left_alone+=("$clidir (has non-orchard commits - see command printed above)")
      continue
    fi

    printf "Remove %s and its skill directories (%s)? [y/N] " "$clidir" "$skillscsv"
    read -r reply </dev/tty || reply=""
    case "$reply" in
      y|Y|yes|YES)
        rm -rf "$clidir"
        removed+=("$clidir")
        IFS=',' read -ra sdirs <<< "$skillscsv"
        for sd in "${sdirs[@]}"; do
          [ -n "$sd" ] && { rm -rf "$sd"; removed+=("$sd"); }
        done
        awk -F'\t' -v a="$alias_" 'BEGIN{OFS="\t"} $1 != a' "$ORCHARD_REGISTRY" > "${ORCHARD_REGISTRY}.tmp" && mv "${ORCHARD_REGISTRY}.tmp" "$ORCHARD_REGISTRY"
        if [ "$gitroot" != "$clidir" ]; then
          echo "Note: $clidir lived inside $gitroot, a repo you track for other things too -"
          echo "this deletion is now an uncommitted change there; commit it yourself if you want."
        fi
        ;;
      *) left_alone+=("$clidir (skipped by choice)") ;;
    esac
  done <<< "$picks"

  echo ""
  echo "=== Clean up report ==="
  if [ "${#removed[@]}" -gt 0 ]; then
    echo "Removed:"
    for p in "${removed[@]}"; do echo "  $p"; done
  else
    echo "Removed: nothing."
  fi
  if [ "${#left_alone[@]}" -gt 0 ]; then
    echo "Left alone:"
    for p in "${left_alone[@]}"; do echo "  $p"; done
  fi
  echo ""
  echo "This never touched your shell rc file. If any of the above had an alias"
  echo "registered for it, remove its line or block yourself - orchard never edits a shell"
  echo "rc file except to append a new alias, with your confirmation, at generation time."
  exit 0
fi

if [ -d "$SKILL_DIR" ]; then
  echo "orchard already present at $SKILL_DIR - overwriting with the current version."
fi

mkdir -p "$SKILL_DIR/references"

mkdir -p "$(dirname "$SKILL_DIR/SKILL.md")"
cat > "$SKILL_DIR/SKILL.md" <<'ORCHARD_EOF'
---
name: orchard-bootstrap
description: Bootstrap a project-specific worktree-isolation CLI, a short shell alias for it, and a matching family of alias-prefixed parallel-agent skills (task launcher, ticket launcher, PR reviewers, and two skills that let you retune the review checklist or the PR-description template by describing the change in a sentence) for the CURRENT project - by auditing its stack, proposing an isolation strategy, and generating fresh, stack-appropriate code, never copying another project's boostctl or skills verbatim. Use when the user wants isolated parallel dev environments (worktrees with their own ports/env/db, or their own dependency install if there's no runtime service) for a new or existing project, or asks to replicate a "boostctl"-style setup elsewhere. One-time setup skill, not a recurring dev-loop skill - once it's done, the generated CLI and skills are what you use day to day.
---

# orchard-bootstrap — meta-bootstrapper for isolated parallel dev environments

Turns "I want what boostctl gave that other project" into a CLI, its alias,
and a skill family built **for this project's actual stack** - not a port of
someone else's code. This skill's job is the interview and the generation;
it never becomes part of the thing it builds.

**What this produces, concretely:**

1. A worktree-isolation CLI, sized to what the project actually needs -
   full port/service isolation for a containerized multi-service app, or
   just independent worktrees + independent dependency installs for a
   library or CLI project with no runtime service to isolate. The CLI
   always ships with an fzf-backed interactive picker for choosing among
   several active worktrees/reviews/PRs, falling back to a plain numbered
   menu when fzf isn't installed - typing full commands by hand always
   works either way. Most of the CLI is copied verbatim from this skill's
   own `lib/*.sh` files, not authored token-by-token per bootstrap - see
   [references/cli-architecture.md](references/cli-architecture.md)'s
   "Shared library vs. generated fresh" and this skill's step 4. Only the
   genuinely project-specific pieces (config values, the file-taxonomy audit,
   DB seeding, a compose override) are actually written fresh.
2. A short shell alias for that CLI, registered in the user's shell rc file
   as a small wrapper function (so the CLI's `cd` can move the shell) -
   the thing they'll actually type day to day, same as `bcl` for `boostctl`.
   Every generation is tracked so it can be safely torn down later - see
   [references/cli-architecture.md](references/cli-architecture.md)'s
   Mechanism 11 and this skill's step 7.
3. Up to six alias-prefixed companion skills - free-text task launcher,
   ticket launcher, batch PR reviewer, single PR/branch reviewer, and two
   "tune this by describing the change" skills that edit the review
   checklist or the PR-description template in place - each written fresh
   against this project's own tracker, branch, and PR conventions.

**Naming convention - not optional.** Every generated skill's name is the
alias prefixed onto a role name, with no bare/unsuffixed exception:
`<alias>-free-ask`, `<alias>-address-tickets`, `<alias>-review-prs`,
`<alias>-pr-review`, `<alias>-update-review-criteria`,
`<alias>-update-pr-template`. This is what makes a related family of skills
show up together and be findable by prefix - a `review-prs` with no prefix
looks like an unrelated skill six months later. See
[references/companion-skills-template.md](references/companion-skills-template.md)
for the full naming table and the placeholders each generated file needs
filled in.

See [references/cli-architecture.md](references/cli-architecture.md) for the
CLI's generic design (the parts that transfer across stacks) and
[references/companion-skills-template.md](references/companion-skills-template.md)
for the skill family's generic shape. [references/audit-checklist.md](references/audit-checklist.md)
is the detection checklist for step 1 below.

**Non-negotiable, for this skill itself:**

- **Never copy another project's actual script or skill file content into
  this one.** Read a prior example only for its *pattern* (already distilled
  into the references/ files above) - the generated code must be written
  fresh against what step 1 actually finds in *this* repo. **This does not
  cover this skill's own `lib/*.sh` files** (cli-architecture.md's "Shared
  library vs. generated fresh") - those are authored once, generically, with
  no stack awareness at all, specifically so they're copied verbatim into
  every project rather than re-authored. Copying them isn't the violation
  this rule exists to prevent; regenerating their content from scratch every
  time would just be spending tokens to reproduce the same file.
- **Never generate anything before the user has confirmed the audit findings
  and the proposed isolation strategy** (step 2). That decision is
  foundational and expensive to unwind once branches, directories, and
  skills exist that assume it.
- **Default all generated tooling to personal, uncommitted state** - a
  sibling directory next to the repo for the CLI (matching how a personal
  toolchain normally lives outside the tracked tree), and
  `~/.claude/skills/` for the companion skills - unless the user explicitly
  asks to make it team-shared and committed. Ask, don't assume, in step 3.
- **Every generated skill must state its own non-negotiables in full.** A
  generated skill can never assume the reader has read this one - "never
  push", "never open a PR", any ambient-state pinning ritual, and the
  project's own attribution/commit-style rules must all be spelled out
  explicitly in the file this skill writes, not implied by inheritance.
- **Don't build machinery the project doesn't need.** If step 1 finds no
  runtime service at all, do not generate a port/registry/slot system - that
  is solving a problem this project doesn't have. Isolation still means
  something (independent worktree, independent dependency install, no
  branch stepping on another), it just doesn't need ports.
- **Never make an optional tool a hard dependency.** The interactive picker
  (fzf) is detected at runtime and degrades to a plain numbered menu when
  it isn't installed - `command -v fzf || die` (refusing to run at all
  without it) is exactly the shape to avoid. A missing optional tool must
  never block the CLI from working by typed commands.
- **The shell rc file is the user's, not this skill's.** Registering the
  alias (step 4) edits `~/.zshrc`/`~/.bashrc`/the fish config - a global file
  outside the project, loaded by every terminal the user opens. **Ask before
  touching it** - show the exact block, wait for an explicit yes, and check
  first whether an alias or function of that name already exists (a name collision with
  something the user already relies on is worse than skipping the alias)
  rather than appending blindly. This file is never edited any other way,
  in either direction: teardown (step 7) never removes a line from it either
  - it only ever prints the block and asks the user to remove it themselves.
  Never rely on the alias inside a generated skill's own command
  invocations - see [references/companion-skills-template.md](references/companion-skills-template.md)'s
  `{{CLI_BIN}}` vs `{{CLI_ALIAS}}` distinction for why.

---

## Procedure

### 0. Preflight

Confirm you're being run *in* the target project, not in this skill's own
directory or in an unrelated repo:

```bash
git rev-parse --show-toplevel
git status -sb
```

A dirty tree isn't a blocker - note it and leave it alone, same as any other
skill would.

Check whether something like this already exists before building a second
one:

```bash
find . -maxdepth 2 -iname "*ctl" -o -iname "*.worktree*" 2>/dev/null
ls ~/.claude/skills 2>/dev/null | grep -i "$(basename "$(git rev-parse --show-toplevel)")"
```

If a prior tool already covers this repo, tell the user and ask whether
they want to extend it instead of starting over.

### 1. Audit the target project (read-only)

Work through [references/audit-checklist.md](references/audit-checklist.md)
end to end. Do not skip sections because they seem inapplicable - a "no
Docker found" result is itself the answer that shapes step 2.

Produce a findings report covering:

- **Stack & runtime** - language(s), package manager, containerization or
  none, any devshell/version manager in play (nix, asdf, mise, direnv)
- **Runtime services**, if any - what a docker-compose file (or
  equivalent) actually stands up, and their default ports
- **Config/env files** that would need to diverge per worktree, plus a full
  inventory of top-level gitignored entries - this is the raw material for
  step 2's SHARE/COPY/MOUNT/SKIP classification
- **Scratch/output directory candidates** - does the project already have an
  established gitignored convention (`var/`, `tmp/`, `.cache/`, ...) that
  would be a legitimate home for this tooling's own artifacts (PR
  descriptions, saved reviews), or is there nothing suitable, meaning one
  gets created fresh. See
  [references/cli-architecture.md](references/cli-architecture.md)'s
  Mechanism 8 - this is never assumed, it's confirmed in step 3.
- **Test invocation** - the actual command(s), where they need to run (host
  vs. a specific container), and anything that makes a clean run misleading
  (a lint hook that silently no-ops, a flag that's required but easy to
  forget)
- **Data/seed mechanism**, if any - fixtures, seed scripts, a restorable
  dump, or nothing to seed at all
- **Ticket tracker** - GitHub issues, Linear, Jira, or none; template
  conventions inferred from real existing tickets, not assumed
- **Branch/PR conventions** - default base branch, existing branch naming
  pattern, PR title/body style, whether `gh` is available and authenticated
- **Host resource signal**, only if containerized - available memory/CPU,
  so a per-stack cost estimate can be given later instead of invented

### 2. Propose the isolation strategy - and stop for confirmation

Based on step 1, propose one of:

- **Full isolation** (runtime services exist): a slot/offset port model,
  a registry file, a lockfile for slot allocation, and a classification of
  every gitignored top-level entry into SHARE / COPY / MOUNT / SKIP with a
  one-line reason each. See
  [references/cli-architecture.md](references/cli-architecture.md).
- **Light isolation** (no runtime service, e.g. a library or CLI project):
  just `git worktree` + an independent dependency install per worktree
  (separate `node_modules`/`venv`/`vendor`/build cache) and a small registry
  for bookkeeping - no ports, no compose, no slot math.
- Something in between, if step 1 found e.g. a single local process to run
  but no multi-service stack - say so and propose the minimal isolation
  that actually matters here.

Present this as one clear proposal - what gets isolated, what gets shared,
what the CLI's commands will be - and get explicit confirmation before
writing anything. Use `AskUserQuestion` if there's a genuine fork (e.g. "port
offsets vs. one shared dev server with per-worktree DB schemas") rather than
picking silently.

### 3. Targeted questions - only what step 1 couldn't resolve

Ask about, at minimum:

- **CLI bin name** - default `<repo-slug>ctl`, but confirm; this is the
  actual script name/path, used inside every generated skill's command
  invocations (never the alias - see `{{CLI_BIN}}` in
  [references/companion-skills-template.md](references/companion-skills-template.md)).
- **CLI alias** - a short, memorable name (2-5 characters is typical, e.g.
  `bcl` for `boostctl`), independent of the bin name. This becomes both the
  registered shell alias and the prefix on every companion skill's name -
  get it right now, since renaming it later means renaming every generated
  skill directory too. Propose one derived from the repo/project name and
  confirm rather than picking silently; this is the single most
  user-facing naming choice in the whole kit.
- **Where the CLI and its state live** - default a sibling directory next
  to the repo (personal, uncommitted), matching the "personal, not
  team-shared" default from this skill's non-negotiables above. Ask
  explicitly if the user wants it inside the repo and committed instead.
- **Branch naming prefix** - default derived from the user's own initials
  or `git config user.name`, matching whatever pattern step 1 found in
  existing branches.
- **Attribution / commit-style rules** for generated commits and PR
  descriptions (co-author trailers, em dashes, message format) - a
  different project may have different house rules than this user's other
  projects; don't assume, ask or read the target repo's own CONTRIBUTING/
  CLAUDE.md if one exists.
- **Per-stack resource ceiling**, only if containerized - propose a number
  from step 1's host signal, confirm rather than inventing one.
- **Scratch/output directory** - present step 1's finding as an explicit
  choice: nest inside an existing gitignored convention, or create a new
  purpose-named directory and add it to `.gitignore` with a comment. Never
  default silently into reusing something gitignored for an unrelated
  reason - see cli-architecture.md's Mechanism 8. This is where every
  generated skill's PR-description and review artifacts will live.
- **Interactive picker (fzf)** - check whether `fzf` is already on the
  user's PATH (step 1's audit should have looked). If not, ask whether to
  install it now - `brew install fzf` on macOS, or whatever Linux package
  manager step 1 detected - before generating the CLI. Show the exact
  install command and get confirmation; never install anything unprompted,
  same as the shell-rc-file edit in step 4. Either answer is fine: the
  generated CLI always includes the picker abstraction from
  [references/cli-architecture.md](references/cli-architecture.md)'s
  Mechanism 10, falling back to a plain numbered menu when fzf isn't
  present, so nothing about the CLI's shape depends on this answer.
- **Which companion skills to generate**, out of the six roles in
  [references/companion-skills-template.md](references/companion-skills-template.md).
  Default to all six, but two are conditional: drop `address-tickets` (and,
  since it edits `address-tickets`'/`free-ask`'s PR-description
  template, consider dropping `update-pr-template` too if there's no
  templated PR flow at all) if step 1 found no ticket tracker; the two
  `update-*` skills only make sense once their target skill exists, so
  never generate one without its target.
- **Team-shared vs. personal** for the whole kit, restated as one explicit
  question if it wasn't already settled above.

### 4. Generate

- **Copy this skill's own `lib/*.sh` files verbatim** into the CLI's
  directory first - `cp` them directly from this skill's own directory
  (wherever it's installed - `~/.claude/skills/orchard-bootstrap/lib/`),
  never retype or re-author their contents. Always copy `ui.sh`,
  `picker.sh`, `registry.sh`, `worktree.sh`, `table.sh`, `cd.sh`; copy
  `slots.sh` only if
  Mechanism 1 applies (runtime services exist), `artifacts.sh` only once a
  reviewer or launcher role is generated, `pr.sh` only once a launcher role
  is generated. See cli-architecture.md's "Shared library vs. generated
  fresh" - this is what keeps a bootstrap cheap: the model authors the small
  project-specific `config.sh` and the stack-specific pieces, not hundreds
  of lines of picker/registry/lock boilerplate every single time.
- Write `config.sh` with this project's real values for whatever the copied
  `lib/*.sh` files need (`MAIN_ROOT`, `REGISTRY`/`REGISTRY_LOCK`, `REG_COLS`,
  `SERVICE_NAMES`/`SERVICE_BASES`/`SLOT_STRIDE`/`RESERVED_PORTS` if
  `slots.sh` was copied, `TABLE_COLS`/`TABLE_HEADERS`, `ARTIFACT_DIR`, `REMOTE`) - see cli-architecture.md's
  Config section for the exact contract each variable must satisfy.
- Write the project-specific entrypoint and any stack-specific command
  modules (the file-taxonomy audit, the ambient-override guard if one
  applies, DB seeding if there's a database, the docker-compose override
  generator if the stack is containerized) fresh, following
  [references/cli-architecture.md](references/cli-architecture.md) -
  include only the mechanisms step 2 actually called for. Always include
  Mechanism 8 (the scratch/output directory) once any launcher or reviewer
  role is generated, and Mechanism 9 (`review`/`pr` list/show/open/path
  commands, backed by the copied `artifacts.sh`) once a reviewer role is
  generated - a saved-review convention with no way to browse it is a gap
  the user will hit on the very first batch review. Mechanism 10 (the
  interactive picker) is the copied `picker.sh` - nothing to author here
  beyond making sure the entrypoint sources it. If step 3 confirmed
  installing fzf now, run that confirmed install command as part of this
  step; if the user declined, generate the CLI exactly the same way - step
  5's smoke test just exercises the fallback path instead. Dispatch `table`
  to the copied `table.sh`'s `cmd_table` and `cd` to the copied `cd.sh`'s
  `cmd_cd`, end `new` with `cd_into_worktree` (all Mechanism 7), and list
  both commands in the entrypoint's help.
- If step 3 called for a new scratch directory rather than reusing an
  existing one, create it and add it to `.gitignore` with a one-line
  comment explaining its purpose, as part of this step - don't leave it to
  be created implicitly the first time a skill writes into it. `.gitignore`
  is a tracked file the whole team shares - show the exact line and get
  confirmation before writing it, same as the shell-rc edit above.
- Write a short README next to it: commands, the file-taxonomy table, and
  the *why* behind each isolation choice (so a future reader - the user in
  six months, or a teammate - can extend it without re-deriving the design).
- **Register the shell alias.** Detect the user's shell (`$SHELL`) to find
  the right rc file (`~/.zshrc`, `~/.bashrc`/`~/.bash_profile`,
  `~/.config/fish/config.fish`). Check whether an alias or function of that
  name already exists there first - a collision means picking a different
  alias, not overwriting someone else's. Show the exact block to be added -
  the wrapper function from cli-architecture.md's "The shell wrapper", with
  the alias and the CLI bin's absolute path filled in - and get confirmation
  before appending it; this is a global file outside the project (see this
  skill's non-negotiables above). After writing it, tell the user to `source`
  the rc file or open a new terminal; don't assume the current shell picks it
  up.
- Write each confirmed companion skill to
  `~/.claude/skills/<alias>-<role>/SKILL.md` - every role, including the
  free-text launcher (`free-ask`), gets the alias prefix; there is no
  bare-alias skill name (`free-ask`, `address-tickets`, `review-prs`,
  `pr-review`, `update-review-criteria`, `update-pr-template`) - see the
  naming table in
  [references/companion-skills-template.md](references/companion-skills-template.md).
  Fill every placeholder with this project's real answers from steps 1-3,
  using `{{CLI_BIN}}` (never `{{CLI_ALIAS}}`) inside every actual command
  invocation the generated file contains - an alias is an interactive-shell
  convenience, not reliably available to a non-interactive command a
  sub-agent runs. Each file must stand alone: state its own non-negotiables
  in full, per this skill's own rules above.
- Never invent a value a placeholder needs - if something wasn't covered in
  steps 1-3, go back and ask rather than guessing it into the generated
  file.
- **Mark this generation for safe future teardown**, per
  [references/cli-architecture.md](references/cli-architecture.md)'s
  Mechanism 11: `git init` the CLI's directory if nothing already tracks it,
  or commit into whatever repo already does (never re-init over existing
  history); either way, commit the newly written files with a message
  carrying the `[orchard] initial generation` marker prefix. Append one row
  to `~/.claude/orchard/generated.tsv` (create it if missing) - alias,
  project root, CLI directory, that directory's git root, its path relative
  to the git root, the companion skill directories, the marker commit's SHA,
  today's date. This registry is what a future teardown (step 7) uses to
  find and safely remove what was generated here - it lives outside both
  this skill's own directory and the target project, so neither removing
  Orchard itself nor anything in the project orphans it.

### 5. Validate

Provision exactly one real worktree through the new CLI as a smoke test:

- Confirm the worktree is independent (its own branch, its own
  dependency install or its own port set - whichever applies)
- Confirm nothing about the main checkout moved or was touched
- If services are involved, confirm the new worktree's stack actually comes
  up and is reachable, and that a command run inside it doesn't collide
  with the main checkout's
- Run `table` and confirm the new worktree's row shows its live branch and
  the values `TABLE_COLS` names
- Run `CLI_CD_FILE=<a temp file> <bin> cd <the new worktree>` and confirm
  the temp file now holds that worktree's path

Ask before removing the smoke-test worktree - don't clean it up
unilaterally, the user may want to keep using it.

### 6. Report

Two explicit, itemized lists - never a summarizing paragraph that makes the
user reconstruct what actually happened:

- **Created** - every path written from scratch: the CLI directory, its
  README, each companion skill's path, the registry row appended in step 4.
- **Edited** - every pre-existing file this touched: the shell rc file (name
  it, and quote the exact block appended), `.gitignore` if a line was added
  for a new scratch directory.

Follow with the isolation strategy chosen and why, and the exact next
command to try (e.g. `/<alias>-free-ask <a small real task>`). Note that
skills registered mid-session may need a session restart to show up, and
that the alias needs a new terminal (or a manual `source`) before it works
interactively.

### 7. Teardown (only when explicitly asked)

Only runs when the user explicitly asks to remove a previously generated
CLI/skill-family for a project - never inferred, never offered unprompted
mid-bootstrap. Per
[references/cli-architecture.md](references/cli-architecture.md)'s
Mechanism 11:

1. **Look up the registry row** (`~/.claude/orchard/generated.tsv`) for the
   named project/alias. If there's no row, say so and stop - there's
   nothing this skill's own bookkeeping can safely act on (the user can
   still remove things by hand; this step just isn't the one doing it
   without a record to check against).
2. **Run the safety check** from Mechanism 11: scoped `git log` between the
   marker commit and `HEAD`, restricted to the CLI's own path. Anything
   without the `[orchard]` marker prefix - or a marker commit that no longer
   resolves at all - means stop. Never delete in that case.
3. **If clean**: remove the CLI directory and every companion skill
   directory the registry row lists, then remove that row from the
   registry. If the CLI lived inside a pre-existing repo the user tracks for
   other things, say so and note the deletion is now an uncommitted change
   in *their* repo - not this skill's place to commit on their behalf.
4. **If dirty (or unverifiable)**: touch nothing. Print the exact `rm -rf`
   commands for the CLI directory and each companion skill directory, name
   which commits made it unsafe (or that the marker commit itself is gone),
   and stop there.
5. **Never remove the shell wrapper block.** Whether step 3 or step 4 applied,
   print the exact block and the rc file it lives in, and tell the user to
   remove it themselves - teardown edits nothing in a shell rc file, ever,
   the same non-negotiable as step 4's registration side.
6. **Report itemized**, same shape as step 6: what was **removed** (exact
   paths), what was **found but left alone** (exact paths, and why), and the
   exact wrapper block the user still needs to remove by hand.
ORCHARD_EOF

mkdir -p "$(dirname "$SKILL_DIR/references/cli-architecture.md")"
cat > "$SKILL_DIR/references/cli-architecture.md" <<'ORCHARD_EOF'
# Isolation CLI - generic architecture

This is the pattern to adapt, not code to copy. Every mechanism below solves
a named problem; include a mechanism only when the target project actually
has that problem (see SKILL.md step 2).

## The core problem

Multiple worktrees of the same repo, worked on in parallel (by parallel
sub-agents or just by one person context-switching), must not clash on:
anything with a port, anything with a shared name a process registers under,
anything gitignored that one worktree needs but `git worktree add` doesn't
carry over, and anything destructive one worktree could do to state another
worktree - or the main checkout - depends on.

## Shared library vs. generated fresh - and why this split exists

Bootstrapping a project used to mean composing the *entire* CLI as output
tokens, mechanism by mechanism, every single time - most of which (the UI
helpers, the picker, the registry+lock, worktree resolution, port
arithmetic, artifact browsing, the PR command) is exactly the same logic
regardless of what stack it's protecting. That's expensive for no reason:
regenerating provably-generic code from scratch burns tokens on output
nobody needed to be different this time, and risks subtle regressions a
copy never has.

So this skill ships that generic part as **literal, ready-to-use files** -
this repo's own `lib/*.sh` - and step 4 **copies them verbatim** into every
generated project rather than asking the model to author their contents
again. Only the genuinely project-specific pieces are still written fresh
per audit: `config.sh` (the small set of values below), the file-taxonomy
audit (Mechanism 3 - literally which files, unique to every project by
definition), the ambient-override guard (Mechanism 4, if the stack has one),
DB seeding (Mechanism 5, if there's a database), and the docker-compose
override generator (part of Mechanism 1, if the stack is containerized).
This is *not* a violation of "never copy another project's actual script
into this one" (see SKILL.md's non-negotiables) - that rule is about not
carrying one target project's stack-specific logic into a different
project's stack; the files below were authored once, generically, with no
stack awareness at all, specifically so they're safe to copy everywhere.

`lib/` files, and the mechanism each backs:

| File | Mechanism | Ships when |
|---|---|---|
| `lib/ui.sh` | colors, prompts, `die`/`warn`/`ask`/`ask_yn`/`need` | always |
| `lib/picker.sh` | 10 - the fzf/numbered-menu picker | always |
| `lib/registry.sh` | 2 - the registry + lockfile | always |
| `lib/worktree.sh` | 7 (core) - worktree listing + `resolve_worktree` | always |
| `lib/table.sh` | 7 - the `table` command | always |
| `lib/cd.sh` | 7 - the `cd` command + `cd_into_worktree` | always |
| `lib/slots.sh` | 1 - port/slot arithmetic, `next_slot` | only if runtime services exist |
| `lib/artifacts.sh` | 9 - review/PR-description list/show/open/path | only if a reviewer or launcher role was generated |
| `lib/pr.sh` | 6 - the copy-and-open-only PR command (GitHub only) | only if a launcher role was generated |

Every one of these is **portable bash with no associative arrays and no
bashism newer than bash 3.2** - stock macOS ships bash 3.2, and none of this
should require the target user to install homebrew bash or switch to zsh
just to run the generated CLI. Where a project's own scripts are clearly
zsh- or Python-based instead (see "Language/shell choice" below), the
project-specific entrypoint can still `source` these files from a zsh
script - sourcing a portable-bash library from zsh works fine - or the
audit may justify hand-translating just the needed pieces, called out
explicitly as a deviation rather than assumed.

**Wiring order matters**: `ui.sh` first (everything else calls `die`/`warn`),
then `picker.sh` (needed by `worktree.sh` and `artifacts.sh`), then
`registry.sh` (needed by `worktree.sh` and `slots.sh`), then `worktree.sh`,
then `table.sh` and `cd.sh` (both need `registry.sh` and `worktree.sh`), then
`slots.sh`/`artifacts.sh`/`pr.sh` as applicable. `config.sh` (below)
must be sourced before any of them, since they all read its variables.

## Config

`config.sh` is the one file of project-specific values every `lib/*.sh` file
above reads - never edit a `lib/*.sh` file to hardcode a project's own
values, they belong here instead:

- `MAIN_ROOT` - the main checkout's absolute path
- `REGISTRY`, `REGISTRY_LOCK` - absolute paths outside the git-tracked tree
  (Mechanism 2)
- `REG_COLS` - space-separated column names for the registry; column 2 must
  always be `path` (registry.sh's fixed contract)
- `SERVICE_NAMES`, `SERVICE_BASES` (parallel indexed arrays), `SLOT_STRIDE`,
  `RESERVED_PORTS` - only if `lib/slots.sh` is shipped (Mechanism 1)
- `TABLE_COLS`, `TABLE_HEADERS` - the `table` command's columns (Mechanism 7):
  `TABLE_COLS` is a space-separated list of `REG_COLS` names in display
  order, where `branch` is read live from git and a `:url` suffix turns a
  port into a full URL (`TABLE_URL_PREFIX`, default `http://localhost:`);
  `TABLE_HEADERS` is one header per column, separated by `|`. With services:
  `"slot branch web:url db"` / `"Slot|Branch|Site|Postgres"`. Without:
  `"branch path"` / `"Branch|Path"`
- `ARTIFACT_DIR` - Mechanism 8's scratch directory, only if `lib/artifacts.sh`
  and/or `lib/pr.sh` are shipped
- `REMOTE` - the git remote PRs are opened against (defaults to `origin` in
  `lib/pr.sh` if unset)
- `CLI_ALIAS` - used only for the registry's header comment and log messages,
  never for logic

Every value here should say *why* it's what it is, not just what it is - a
stride, a ceiling, a base port should all carry a one-line comment, same
discipline as any other config file.

## Mechanism 1: the slot model (only if there are runtime services)

Assign each worktree a small integer **slot** (0 reserved for the main
checkout, which never gets touched by this tooling). Derive every port and
every service/process/network name that needs to not collide from
`base + stride * slot` for some stride comfortably larger than the number of
ports any one slot needs (e.g. stride 10 for up to ~5 services with room to
grow).

Slot 0 keeps the project's normal, real ports - so a worktree that isn't
using this tooling at all is unaffected, and the ports a developer already
has bookmarked/documented keep working.

This only matters when there are actual network-bindable services (a web
server, a database, a cache, a mail catcher, ...). A project with no runtime
service has nothing here to isolate - skip this mechanism entirely rather
than inventing ports nothing binds to.

## Mechanism 2: the registry + lockfile

One tab- or line-delimited file, **outside the git-tracked tree** (so it's
never something to merge or conflict over), with one row per active
worktree: slot, path, branch, whatever per-service identifiers/ports were
assigned, creation date. This is what `status`/`info` read, what a `remove`
command clears, and what slot-allocation logic scans to find the next free
slot.

Slot allocation must be atomic across concurrent invocations (two `new`
calls launched close together must never get the same slot). A directory-
create-based lock (`mkdir` succeeds atomically on virtually every
filesystem) held only for the allocation step - not the whole provisioning
run - is enough; nothing here needs a real lock manager.

Whatever "is this port/name actually free" means for the target stack,
check it for real (query the OS, not just the registry) before handing out
an assignment - the registry only tracks what *this tool* allocated, not
what something else is already using.

## Mechanism 3: the file-taxonomy audit (SHARE / COPY / MOUNT / SKIP)

`git worktree add` gives a new worktree everything git tracks. Everything
gitignored - config, dependency caches, local env files, build output - has
to be handled deliberately, or a new worktree silently starts missing things
the project needs to run. Classify every top-level gitignored entry into
exactly one bucket:

- **SHARE** - one copy, symlinked into every worktree. For host-only state
  that's expensive to duplicate and safe to share (a big dependency cache,
  a shared scratch directory, anything append-only and namespaced by
  worktree already).
- **COPY** - an independent copy per worktree. For anything a worktree needs
  to diverge on - most obviously a local env/config file that will carry
  that worktree's own slot-derived values.
- **MOUNT** - bind-mounted from the main checkout via whatever the target
  stack's runtime uses for that (a compose override, a container volume
  flag, ...). For large shared state that a *running process inside a
  container* needs at an absolute host path - a symlink doesn't help here
  because the thing resolving the path is inside the container's own
  mount namespace, not the host's.
- **SKIP** - gitignored and deliberately not carried into new worktrees
  (caches that rebuild themselves, logs, anything worktree-specific that
  shouldn't leak from one to another).

Run an **audit** step that lists every top-level gitignored entry and flags
any that isn't accounted for in one of the four buckets - this is what
catches a newly gitignored path silently going missing (or silently leaking
where it shouldn't) in every worktree created after it was added.

## Mechanism 4: the ambient-override guard

If the target stack has any per-process ambient state that can override a
per-worktree config value - most commonly an environment variable exported
once in the shell profile that a tool reads *before* it reads the
worktree-local config file - name that risk explicitly in the CLI's own
output and in every generated skill's non-negotiables (see
companion-skills-template.md). The generic shape of the bug: a value meant
to be per-worktree is actually global-first, so an unprefixed/unpinned
command silently operates on the wrong worktree (usually the main
checkout). The fix is always the same shape: have every generated skill's
sub-agent procedure "pin" the correct value explicitly, immediately, before
the first command that could be affected, and verify it took effect before
trusting anything else.

If the target stack has no such ambient-override surface (no shared env
var, no singleton daemon each worktree would otherwise share), say so and
skip this mechanism - don't manufacture a pinning ritual for a risk that
doesn't exist.

## Mechanism 5: db/data seeding (only if there's a database)

If the project has a database: a `restore`/`create`/`clone` set of commands
that seed a fresh worktree's database from a known-good baseline, plus a
hard-coded blocklist (name pattern match) preventing any of them from ever
targeting a production or staging identifier - this must fail closed
(refuse if it can't positively confirm safety), not fail open.

If there's no database, or the project's tests don't need seeded data,
don't build this.

## Mechanism 6: the PR command

A `pr` command that: finds this worktree's PR-description file (written by
whatever workflow produced it), gets it in front of the user (clipboard,
printed, whatever's cheapest), makes sure the branch is actually pushed
(asking first, never pushing silently), and opens a compare/new-PR URL in
the browser with the title pre-filled. It **never calls the "actually
create the PR" API/CLI command itself** - copy-and-open only. This mirrors
every generated skill's own "never push, never open a PR" rule: the CLI is
allowed to get the human to the doorstep, never to walk through it for them.

## Mechanism 7: lifecycle commands

At minimum: `new`/`new-branch` (create + fully provision), `status`/`info`
(introspect one or all), `remove` (tear down, asking before deleting
anything with state - a database volume, a large cache), and whatever
"start/stop the thing this worktree runs" means for the target stack
(`up`/`down`, or nothing at all if there's no long-running process). Add a
`doctor` command that re-runs the audit from Mechanism 3 plus any other
drift checks - cheap insurance once the tool exists at all.

Always add `table`, dispatched to `lib/table.sh`'s `cmd_table`. `status`
reports how each worktree is doing right now, so it may query the runtime;
`table` reports where each worktree is, so it reads only the registry and
git and stays instant with every stack stopped. It draws a box table on a
terminal and prints markdown when piped or given `--markdown`, so
`<bin> table | pbcopy` pastes into a PR or ticket. It lists registry rows:
register the main checkout (slot 0) for it to appear.

Always add `cd`, dispatched to `lib/cd.sh`'s `cmd_cd`: it takes a path or
runs the picker, then lands the user in that worktree. `new` ends by calling
`cd_into_worktree` on the worktree it just provisioned. Both stay put and
print the path when no human is in the run (`--yes`, or no terminal), so a
sub-agent's `new` behaves exactly as before.

### The shell wrapper

A program cannot change its parent shell's directory. So the alias is
registered as a wrapper function, in place of a plain `alias` line: the
function hands the CLI a temp file through `CLI_CD_FILE`, `cd_into_worktree`
writes the worktree path there, and the function does the real `cd` after
the CLI exits. Run without the wrapper, `cd` opens a subshell in the
worktree and `exit` comes back.

The block to append, with `<alias>` and `<bin>` (the CLI's absolute path)
filled in. The marker lines are how the user later finds the block to remove
it by hand. zsh and bash:

```sh
# >>> orchard: <alias> >>>
<alias>() {
  local f dir rc
  f="$(mktemp "${TMPDIR:-/tmp}/<alias>-cd.XXXXXX")" || { "<bin>" "$@"; return; }
  CLI_CD_FILE="$f" "<bin>" "$@"
  rc=$?
  dir="$(cat "$f" 2>/dev/null)"
  rm -f "$f"
  [ -n "$dir" ] && [ -d "$dir" ] && cd "$dir"
  return $rc
}
# <<< orchard: <alias> <<<
```

fish:

```fish
# >>> orchard: <alias> >>>
function <alias>
    set -l f (mktemp /tmp/<alias>-cd.XXXXXX); or begin; "<bin>" $argv; return; end
    env CLI_CD_FILE=$f "<bin>" $argv
    set -l rc $status
    set -l dir (cat $f 2>/dev/null)
    rm -f $f
    test -n "$dir"; and test -d "$dir"; and cd $dir
    return $rc
end
# <<< orchard: <alias> <<<
```

An alias and a function of one name clash when the rc file loads. If the rc
file already holds a plain `alias <alias>=` line from an earlier generation,
show the block and have the user swap it in by hand - the rc file is only
ever appended to.

**Every command here that targets one worktree among several resolves it
the same way, in this order: an explicit path/identifier argument if one was
given; the worktree containing the current directory, if there is one and
the command was run from inside it; failing both, Mechanism 10's picker.**
Never require the identifier as a hard argument when it could instead be
picked interactively - that's the whole point of building the picker at
all. This is a direct generalization of boostctl's own `resolve_worktree()`
chain, not a new idea invented for this generic version.

## Mechanism 8: the shared scratch/output directory

Every generated skill needs somewhere to put its own artifacts - PR-
description files, saved review files, cached third-party data (a design-
tool cache, a fixture snapshot) - that must be both gitignored (never
committed, never part of a diff) and shared across every worktree (so an
orchestrator and its parallel sub-agents, working in different worktrees,
all write to and read from the same place, and the human can browse
everything regardless of which worktree happens to be open).

**Resolve this explicitly, once, during setup - don't let it default to
"whatever gitignored directory happens to already exist."** That default is
fragile: a directory ignored for a reason that has nothing to do with this
tooling (build output, a dependency cache) can have its ignore rule
narrowed or removed later for reasons that have nothing to do with this
tooling either, silently exposing every artifact it was quietly holding.
Reusing an already-gitignored folder as a scratch space, just because it
happens to be gitignored already, is a coincidence to flag and confirm with
the user - not a default to assume.

Two cases, both requiring an explicit answer in SKILL.md step 3:

- **A suitable directory already exists, gitignored for a reason that will
  keep being true** (a project's own established `var/`/`tmp/` scratch
  convention) - fine to nest a dedicated subdirectory inside it, but name
  this choice out loud to the user rather than defaulting into it silently.
- **Nothing suitable exists** - create a new, purpose-named top-level
  directory whose entire reason for existing is holding this tooling's
  output (e.g. `<alias>_data/` or `.<alias>/`), and add it to `.gitignore`
  with a comment explaining what it's for and why - so a future reader (the
  user in six months, or a teammate) doesn't confuse it with build output
  and doesn't need this file's history to understand it.

Either way, give it a predictable internal structure the CLI's own commands
can rely on - at minimum a `pr_descriptions/` (or equivalently named)
subdirectory and a `reviews/` subdirectory - so Mechanism 9 below has
something structured to scan rather than a flat pile of files.

## Mechanism 9: review/artifact management commands

Once PR-review-style skills exist, saved review files accumulate across
many worktrees and many sessions in the scratch directory from Mechanism 8
- and without a dedicated command, finding a specific one means opening a
shell and hunting through files by hand. Give the CLI commands that make
this a one-liner:

- `<bin> review list` - list saved review files, newest first, with
  whatever metadata can be cheaply parsed from the filename/header
  convention (PR number, branch, timestamp, verdict if the file states one).
- `<bin> review show <ref>` - print one review to stdout, matched by PR
  number, branch slug, or a fuzzy/partial match against the list above.
- `<bin> review open <ref>` - open it in `$EDITOR`/`$PAGER` or the OS
  default handler for the file type.
- `<bin> review path <ref>` - print just the resolved path, for piping into
  another command.

**`<ref>` is optional on all three, not a required argument.** Called with
no `<ref>`, each one runs Mechanism 10's picker over the `list` output
instead of erroring - the same "don't make the user type an identifier they
could instead select" rule as Mechanism 7's lifecycle commands. Reserve a
hard argument requirement for a genuinely non-interactive context (piped
output, `BOOSTCTL_YES`-style scripted mode), never for ordinary interactive
use.

Add the same shape for PR-description artifacts, alongside whatever
find-by-branch behavior Mechanism 6's `pr` command already has (e.g.
`<bin> pr list`), for symmetry - a project accumulates both kinds of
artifact at the same rate.

None of this needs to be fancy - a `find`/`ls` plus `grep` one-liner per
command is enough implementation. The point is turning "where did that
review even go" into one remembered command instead of a directory hunt,
which matters more the longer the project's history of worktrees gets.

## Mechanism 10: the interactive picker (fzf, optional)

Many of the CLI's own commands take an argument naming one specific
worktree/slot/review/PR out of several active ones - typing that identifier
out by hand every time is friction, and running the CLI bare (no
arguments) should do something more useful than print usage.

Build a small picker abstraction inside the CLI's own UI layer, with two
backends behind one function signature:

- **If `fzf` is on the user's PATH** (checked at runtime, via
  `command -v fzf`, on *every* call - never cached from setup time), pipe
  the candidate list into it and return what was chosen. One prompt-text +
  header-line convention, list-pick and multi-pick as two thin wrappers over
  the same underlying call.
- **If `fzf` is not on the PATH**, fall back to a plain numbered menu: print
  each candidate with an index, `read` a number, resolve it back to the
  candidate. Same function signature and return contract either way - every
  call site in the CLI is written against the abstraction, never against
  `fzf` directly, so nothing has to change if the backend changes.

This makes fzf a pure enhancement, never a hard dependency -
`command -v fzf || die` (refusing to run at all without it) is exactly the
shape to avoid. Runtime detection (not a check baked in once at generation
time) means a user who installs fzf a week after setup gets the nicer picker
immediately, with no regeneration of the CLI and no re-run of this skill.

**Offer to install it, once, during setup - never decide this silently.**
If the audit (step 1) doesn't find `fzf` on the user's PATH, ask in step 3
whether to install it now: `brew install fzf` on macOS, or whatever Linux
package manager the audit already detected (`apt`, `dnf`, `pacman`, ...).
This is a real system-wide install - the same class of decision as the
shell-rc-file edit in step 4 - so show the exact command and get
confirmation before running it; never install anything unprompted. A "no"
is a complete, valid answer: the generated CLI ships the picker abstraction
either way and works entirely through typed commands - nothing about the
CLI's shape depends on whether fzf ends up installed.

**Never let a generated skill's own sub-agent invocation fall through to
this picker.** Every command a companion skill's sub-agent runs must name
its target explicitly as an argument/flag - a sub-agent has no terminal for
fzf, or for a numbered-menu `read`, to attach to, so an ambiguous invocation
that falls through to the picker simply hangs forever. State this
explicitly in every generated skill's non-negotiables (see
companion-skills-template.md) - the same shape of risk as Mechanism 4's
ambient-override guard: a thing that works fine interactively becomes a
silent hang the moment it's called from a non-interactive context.

## Mechanism 11: generation tracking + safe teardown

Every generated CLI (and its companion skills) is something a future session
may need to *remove* - the user abandons the project, re-runs Orchard with a
different answer, or just wants a clean machine. That teardown must never
guess whether it's safe: it must know, and refuse rather than assume when it
doesn't.

**A registry outside any single project.** Record every project Orchard has
bootstrapped in one file that lives outside both the target project's repo
and this skill's own directory (so removing the *skill* never orphans the
registry, and removing a *project*'s CLI never touches the skill) -
`~/.claude/orchard/generated.tsv`. One row per bootstrap: alias, project
root, CLI directory, the git repo root that directory resolves under, that
directory's path relative to the git root, the companion skill directories
(comma-separated), the marker commit (below), creation date. Same
outside-git, tab-separated shape as Mechanism 2's per-project registry -
this is the same idea one level up, tracking *projects* instead of
*worktrees*.

**A marker commit, made at generation time, not a fresh throwaway repo.**
Don't assume the CLI's directory gets a brand-new git repo of its own - it
may be created inside a directory the user already git-tracks for other
purposes entirely (a personal scripts/tools repo with its own unrelated
history). So:

- If `git -C <cli-dir> rev-parse --show-toplevel` fails, there is no repo
  anywhere in that directory's ancestry - `git init` it fresh.
- If it succeeds, an existing repo already owns this location (possibly
  rooted well above the CLI's own directory) - never re-init over someone's
  real history. Just add the newly generated files and commit them.

Either way, that commit's message carries a fixed, greppable marker prefix
(e.g. `[orchard] initial generation`) and its SHA is what the registry
records as the pristine baseline. Any later `/orchard-bootstrap` regeneration of the
same project commits again with the same marker prefix (e.g.
`[orchard] regenerate <alias> CLI`) - only a commit *without* that prefix
means the user touched something themselves.

**The safety check, at teardown time.** Never delete a generated CLI
directory without first asking git, scoped to that directory specifically
(not the whole repo it might live inside, which could have unrelated
history moving around it):

```
git -C <git-root> log --format=%s <marker-sha>..HEAD -- <path-relative-to-git-root>
```

- Every line carries the `[orchard]` prefix (or there's no output at all) -
  nothing but this tool has touched it since generation. Safe to remove.
- Any line lacks the prefix - the user has committed something of their own
  in there since. **Never delete it.** Print the exact `rm -rf <path>` (and
  the paths of its companion skill directories) and tell the user to run it
  themselves once they've confirmed they don't need whatever's there.
- The marker commit itself no longer resolves (`git cat-file -e
  <sha>^{commit}` fails - a rebase, a squash, history rewritten some other
  way) - treat this the same as "foreign commits found": the tool can no
  longer prove the directory is pristine, so it fails closed and hands the
  decision back to the user rather than guessing.

If the CLI lives inside a larger pre-existing repo (the `git-root` above
isn't the CLI directory itself), removing the files leaves that deletion
**uncommitted** in the user's own repo - this tool commits its own marker
commits, but it never commits on the user's behalf beyond that, and
teardown is no exception. Say so in the report so the user knows to look at
`git status` there if they care.

**Never touches the shell rc file, in either direction.** Mechanism
"register the alias" (see SKILL.md step 4) only ever *appends*, after
explicit confirmation. Teardown is symmetric and stricter: it never removes
anything from the rc file automatically, full stop - it prints the exact
wrapper block and the file it lives in, and tells the user to delete it
themselves. A shell rc file is loaded by every terminal the user has open or
will open; an automated removal that guesses wrong about which line is
"ours" is a worse failure than leaving one stale, harmless alias behind.

**Report itemized, not summarized, on both ends.** Generation (SKILL.md step
6) and teardown both owe the user two explicit lists, not a paragraph:
everything **created** (exact paths) and everything **edited** (exact
paths, and for the rc file, the exact block). Teardown adds a third
category: what it found but **refused to touch**, and why, with the manual
command to finish the job.

## Language/shell choice

Write the generated CLI's project-specific entrypoint in whatever the target
project's own scripts already use (check for a `Makefile`, `justfile`,
`scripts/` directory, CI config) - don't default to any particular shell or
language just because a prior example used one. A Python project's tooling
is more naturally a Python script; a Node project's more naturally a Node
script or shell script calling `npm`/`yarn`; a Go project might prefer a
small Go binary. Match the ecosystem so the team can read and extend it
without switching languages.

This is about the entrypoint and the stack-specific pieces, not the shared
`lib/*.sh` files above, which are portable bash and get sourced (or, for a
non-bash entrypoint, hand-translated as an explicit, called-out deviation)
regardless of what the rest of the CLI is written in.
ORCHARD_EOF

mkdir -p "$(dirname "$SKILL_DIR/references/companion-skills-template.md")"
cat > "$SKILL_DIR/references/companion-skills-template.md" <<'ORCHARD_EOF'
# Companion skill family - generic shape

Six roles, one naming convention. **Every generated skill's directory name
is the alias prefixed onto a role name, with no bare/unsuffixed exception**
- this is what makes a related family of skills show up together and be
findable by prefix later, instead of scattering as unrelated-looking names
(`review-prs`, `address-tickets`) that nobody six months from now will
guess belong together.

| Role | Skill name | Input | Produces | Shape |
|---|---|---|---|---|
| Free-text task launcher | `<alias>-free-ask` | free-text task(s), not a ticket | one branch + PR-description file per task | fan-out: N isolated worktrees, parallel sub-agents |
| Ticket launcher | `<alias>-address-tickets` | real ticket numbers/URLs | same, but the ticket body is the spec | fan-out, same shape as above |
| Batch PR reviewer | `<alias>-review-prs` | existing PR number(s) | a saved review file per PR, no edits | fan-out: N isolated worktrees (PR head checked out), parallel, read-only |
| Single PR/branch reviewer | `<alias>-pr-review` | one PR number, or the current branch | a saved review file | no fan-out, no worktree - reviews in place against whatever's already checked out or a fetched diff |
| Review-criteria tuner | `<alias>-update-review-criteria` | a sentence (or more) describing what to start/stop checking for | a surgical edit to `<alias>-pr-review`'s and/or `<alias>-review-prs`'s checklist | single-shot, no fan-out, no worktree |
| PR-template tuner | `<alias>-update-pr-template` | a sentence (or more) describing how the PR-description format should change | a surgical edit to the shared PR-description template used by `<alias>-free-ask` and `<alias>-address-tickets` | single-shot, no fan-out, no worktree |

Generate only the roles confirmed in SKILL.md step 3. If there's no ticket
tracker, there is no `address-tickets` role - don't generate a shell of one.
Never generate one of the two tuner roles without its target already
existing (there's nothing for `update-review-criteria` to tune if neither
reviewer role was generated).

Every generated file below is a **template with placeholders** - fill every
one from the target project's real audit answers. Never leave a placeholder
half-filled or invent a value; go back and ask if steps 1-3 didn't cover it.

Placeholders used throughout:

- `{{CLI_BIN}}` - the actual CLI script name/path, used inside every real
  command invocation a generated skill runs (`{{CLI_BIN}} worktree new
  ...`). Never substitute the alias here - a shell alias is an
  interactive-shell convenience that a non-interactive command (what a
  sub-agent actually runs) is not guaranteed to have loaded.
- `{{CLI_ALIAS}}` - the short alias, used only for: building the skill
  directory names (always as `{{CLI_ALIAS}}-<role>` - the free-text
  launcher is `{{CLI_ALIAS}}-free-ask`, never the bare alias), and
  user-facing prose telling the human what they'll type day to day for the
  CLI itself ("run `{{CLI_ALIAS}} status` to see what's active").
- `{{REPO}}` - the repo identifier PRs/tickets get created against
- `{{BASE_BRANCH}}` - default base branch
- `{{BRANCH_PREFIX}}` - this user's branch naming prefix for this project
- `{{TRACKER}}` - "GitHub issues" / "Linear" / etc., or omit the whole
  ticket-status section if there's no tracker
- `{{STACK_PIN_RITUAL}}` - the concrete commands for Mechanism 4
  (cli-architecture.md) if the project has one, otherwise omit that block
  entirely rather than leaving a ritual with nothing to pin
- `{{ATTRIBUTION_RULE}}` - this project's actual commit/co-author/formatting
  conventions, as confirmed in SKILL.md step 3 - never assume another
  project's rule carries over
- `{{DESTRUCTIVE_OP_TO_NEVER_RUN}}` - whatever this project's equivalent of
  "never `git stash`, this repo has ten shared stashes" is, if audit found
  one; omit if none was found - don't invent a risk that isn't real here
- `{{REVIEW_CRITERIA_LOCATION}}` - the exact file(s)/section(s) that hold
  the review checklist, for the tuner roles to target
- `{{PR_TEMPLATE_LOCATION}}` - the exact file(s)/section(s) that hold the
  PR-description template, for the tuner roles to target
- `{{ARTIFACT_DIR}}` - the shared scratch/output directory from
  cli-architecture.md's Mechanism 8 (e.g. `var/{{CLI_ALIAS}}/` or a fresh
  top-level directory), with `{{ARTIFACT_DIR}}/pr_descriptions/` and
  `{{ARTIFACT_DIR}}/reviews/` as its two standard subdirectories - never a
  path invented per skill; every launcher and reviewer role writes into the
  same one so `{{CLI_ALIAS}} review`/`{{CLI_ALIAS}} pr` (Mechanism 9) has
  one place to scan.

## Shared non-negotiables block (all six roles)

Every generated skill file must include its own copy of this block, with
placeholders filled - never a cross-reference to "see the other skill for
the rules," since a sub-agent only ever reads the one file it was pointed
at:

- Never `git push`. Never open/create a PR via CLI or API. The user does
  that themselves, using `{{CLI_ALIAS}} pr` if one was generated.
- The main checkout (slot 0 / the non-isolated worktree) is off limits:
  never edit it, `cd` into it for work, run a test, a migration, or any
  stateful command against it, from any sub-agent.
- `{{STACK_PIN_RITUAL}}`, if the project has an ambient-override risk -
  state it as a mandatory first step, not a suggestion, with the exact
  commands to run and what output confirms it worked.
- `{{DESTRUCTIVE_OP_TO_NEVER_RUN}}`, if audit found a real one for this
  project - state what it is and why, concretely, not just "be careful."
- Never remove a worktree, a volume, or any state the user hasn't reviewed
  first.
- `{{ATTRIBUTION_RULE}}` - state it explicitly enough that it survives even
  if some other instruction elsewhere claims to override attribution rules
  "from here on."
- Ticket/ticket-adjacent side effects (creating an issue, commenting on one)
  happen in the orchestrator only, once, before any sub-agent is spawned -
  never let two parallel sub-agents risk creating the same side effect
  twice.
- Every command shown to actually run uses `{{CLI_BIN}}`, never
  `{{CLI_ALIAS}}` - see the placeholder note above.
- Never invoke `{{CLI_BIN}}` in a way that could fall through to its
  interactive picker (cli-architecture.md's Mechanism 10, if the CLI has
  one) - always name the target worktree/PR/review explicitly as an
  argument, never bare. A sub-agent has no terminal for fzf or a
  numbered-menu prompt to attach to; an ambiguous invocation just hangs.

## Orchestrator procedure (the three fan-out roles)

Applies to the free-text launcher, ticket launcher, and batch PR reviewer -
not the two tuner roles, which are single-shot and have their own section
below.

1. **Determine input shape.** Split free text into tasks (`{{CLI_ALIAS}}-free-ask`),
   or normalize ticket references (`{{CLI_ALIAS}}-address-tickets`), or
   normalize PR numbers (`{{CLI_ALIAS}}-review-prs`). If genuinely ambiguous
   how to split a batch, ask rather than guess - a wrong split is expensive
   to undo once branches exist.
2. **Resolve names before provisioning** - slug, branch
   (`{{BRANCH_PREFIX}}/<n>-<slug>` or `{{BRANCH_PREFIX}}/<slug>` if
   untracked), worktree path. Guarantee uniqueness within the batch and
   against what already exists.
3. **Provision serially**, one `{{CLI_BIN}} new` (or equivalent) call per
   item, redirecting noisy output to a log read only on failure.
   Provisioning contends for disk/daemon/network; running the actual task
   work does not - that's why provisioning is serial and step 4 is
   parallel.
4. **Spawn sub-agents in parallel** - one per item, all `Agent` calls in a
   single message. Each prompt must be self-contained: the task/ticket/PR
   text, the worktree path, the branch, however this project's "site is
   live at" analog is expressed (a URL, a local binary path, nothing at
   all), and a pointer to read this generated skill file's "sub-agent
   procedure" section and follow it exactly.
5. **Report as one table**, never pasted diffs: item, branch/PR, where to
   look at the result, artifact path (PR-description or review file),
   status. Follow with blocked items, cross-item findings worth
   corroborating, and the exact teardown commands (never run them
   yourself).

## Sub-agent procedure (free-text launcher / ticket launcher roles)

1. Read the task/ticket text as the complete spec (ticket body/comments are
   the spec for `{{CLI_ALIAS}}-address-tickets`; the literal text is the
   spec for `{{CLI_ALIAS}}-free-ask` - don't expand scope from what a
   similar ticket elsewhere might have asked).
2. Confirm the worktree: right path, right branch, nothing about it
   surprising. Stop and report rather than self-correcting into a
   different worktree.
3. Read whatever this project's own convention doc is (CONTRIBUTING,
   CLAUDE.md, README - whatever step 1's audit found) before writing code.
4. Implement with small, single-purpose commits per `{{ATTRIBUTION_RULE}}`.
   Stay inside the task as written; note adjacent findings for the report
   instead of fixing them inline.
5. Verify using this project's own real test invocation (from the audit),
   in its own isolated instance - never the shared/main one. Never report a
   suite as passing without naming the exact command that produced that
   result.
6. Write the artifact (PR-description file, to whatever shared location was
   agreed - see [PR-description artifact](#pr-description-artifact) below)
   and return only a compact status block - no diffs, no file dumps.

## Sub-agent procedure (batch PR reviewer role - `<alias>-review-prs`)

1. Check out the PR's actual head into the isolated worktree (never the
   user's own checkout), with its own running stack if the project has one
   - the point is reviewing the live rendered result, not just the diff.
2. Never edit, never run the write-side of anything (no fixes, no
   formatting passes) - read-only review only.
3. Cross-reference against `{{REVIEW_CRITERIA_LOCATION}}` plus ordinary
   correctness/security/quality review.
4. Save the review to the agreed location. Never post it as a PR comment,
   never approve/request-changes on GitHub - that stays the user's call.

## Procedure (single PR/branch reviewer role - `<alias>-pr-review`)

No fan-out, no worktree provisioning - this one runs directly, in whatever
is already checked out (or against a fetched diff for a PR that isn't the
current branch), because a single review doesn't need its own isolated
stack the way N-parallel reviews do.

1. If reviewing a PR that isn't the current branch: check whether the
   current branch already matches it (in which case work from the local
   diff against `{{BASE_BRANCH}}` for fuller context) or fetch just that
   PR's diff otherwise - never provision a worktree for this.
2. Never edit, never run tests, never commit, push, or comment - read-only,
   same as the batch role.
3. Cross-reference against `{{REVIEW_CRITERIA_LOCATION}}`.
4. Save the review to the agreed location and report where it landed.

## The two tuner roles - not the fan-out shape

These are single-shot, local, orchestrator-only edits to another generated
skill's own file - there is nothing here to isolate in a worktree, no
branch, no sub-agent. Both follow the same procedure against different
targets:

1. **Read the free-text change request as the complete spec**, same rule as
   the launcher roles - don't expand or narrow it based on what a similar
   request might usually mean.
2. **Locate the exact section to edit** - `{{REVIEW_CRITERIA_LOCATION}}` for
   `update-review-criteria`, `{{PR_TEMPLATE_LOCATION}}` for
   `update-pr-template`. Read the target file(s) in full first; find the
   most structurally fitting spot for the change (e.g. under the checklist
   category the request is actually about) rather than appending to the end
   regardless of topic.
3. **Scope guard - never touch anything outside that section.** In
   particular, never edit a target skill's non-negotiables/safety-rules
   block even if the free text seems to ask for it (e.g. "stop requiring
   tests before merging" reads like a safety-rule change, not a
   criteria/template change) - stop and tell the user explicitly that this
   request is out of this skill's scope rather than silently applying it
   anyway.
4. **Show the change before writing it** - a diff-style preview of the
   exact lines being added/removed/changed - and get confirmation. This
   edits instructions that govern every future automated review or PR
   description; a bad edit degrades that silently until someone notices
   months of reviews missed the same thing.
5. **Edit surgically** (a targeted edit, not a full-file rewrite) and report
   exactly what changed and where - file, section, before/after.

## PR-description artifact (free-text launcher / ticket launcher roles)

Short, capped-length, written to `{{ARTIFACT_DIR}}/pr_descriptions/` - never
anywhere inside the worktree itself, since that directory is shared and
outlives any single worktree. Include: a header naming the ticket or task,
branch/base, a 2-sentence summary, up to 3 changes bullets, risks,
screenshots if visual, and testing steps split by audience if the project
has both technical and non-technical reviewers - drop that split if it
doesn't apply here. Mirror whatever length/format convention this project's
own PR template already implies (from the audit); don't invent a format
the project doesn't use elsewhere. This template's exact text is
`{{PR_TEMPLATE_LOCATION}}` - what `<alias>-update-pr-template` edits.
Written by both `<alias>-free-ask` and `<alias>-address-tickets`. Once
written, it's reachable via `{{CLI_ALIAS}} pr list`/`{{CLI_ALIAS}} pr show`
(Mechanism 9) - a sub-agent never needs those, but the report both launcher
roles print should mention them so the human isn't left hunting a path.

## Review artifact (batch / single reviewer roles)

Written to `{{ARTIFACT_DIR}}/reviews/`, same reasoning as above - shared,
outlives the worktree, never nested inside it. Once saved, it's reachable
via `{{CLI_ALIAS}} review list`/`show`/`open`/`path` (Mechanism 9); mention
those in the orchestrator's final report so a human reviewing a batch of
saved reviews doesn't have to go spelunking through the directory by hand.
ORCHARD_EOF

mkdir -p "$(dirname "$SKILL_DIR/references/audit-checklist.md")"
cat > "$SKILL_DIR/references/audit-checklist.md" <<'ORCHARD_EOF'
# Audit checklist

Run every section against the target repo. A negative result ("no Docker
here") is itself an answer that shapes SKILL.md step 2 - don't skip a
section because it looks inapplicable before checking.

## Stack & runtime

```bash
ls package.json Gemfile pyproject.toml requirements.txt go.mod Cargo.toml composer.json mix.exs 2>/dev/null
cat .tool-versions .nvmrc .python-version 2>/dev/null
ls flake.nix shell.nix .envrc .mise.toml 2>/dev/null
```

Note: primary language(s), package manager, any devshell/version manager
(nix, asdf, mise, direnv) - the generated CLI should be written to assume
whatever the project's own scripts already assume.

## Containerization / runtime services

```bash
find . -maxdepth 2 -iname "docker-compose*.y*ml" -o -iname "Dockerfile*" -o -iname "Procfile" -o -iname ".devcontainer*" 2>/dev/null
cat docker-compose.yml 2>/dev/null   # service names, image, published ports
```

For each service found: name, image/purpose (web/db/cache/queue/mail/...),
default host port. This is the raw material for cli-architecture.md's slot
model. If nothing is found here, there is no slot model to build - say so.

## Env / config files and the gitignore inventory

```bash
cat .gitignore
git status --ignored -s | awk '{print $2}' | cut -d/ -f1 | sort -u
ls .env .env.example .env.local 2>/dev/null
```

For every top-level gitignored entry: what is it, does a worktree need its
own copy of it, would sharing it across worktrees actually be safe, would a
container need it at an absolute host path. That's the SHARE/COPY/MOUNT/SKIP
classification input.

While you're in there, separately note any entry that already functions as
this project's own "scratch/output" convention (`var/`, `tmp/`, `.cache/`,
a `scripts/output/` directory, ...) - not because it's automatically the
right home for this tooling's own artifacts, but because it's the input
SKILL.md step 3 needs to ask the reuse-vs-create-new question about (see
cli-architecture.md's Mechanism 8). If nothing gitignored looks like a
scratch convention at all, that's the signal a new directory will need to
be created rather than reused.

## Test invocation

```bash
cat Makefile justfile 2>/dev/null | grep -iE "test|lint|check"
cat package.json 2>/dev/null | grep -A2 '"scripts"'
ls .github/workflows/*.yml 2>/dev/null
cat .github/workflows/*.yml 2>/dev/null | grep -iE "run:|test|pytest|jest|rspec"
```

Get the exact command CI actually runs, not just what a README claims - a
stale README instruction is a common trap. Note anything that runs inside a
specific container/service rather than "the obvious one," and any known gap
in a pre-commit/lint hook's file-match pattern that would make a clean run
misleading.

## Data / seed mechanism

```bash
find . -maxdepth 3 -iname "*fixture*" -o -iname "*seed*" -o -iname "*.sql" -o -iname "*.dump" 2>/dev/null
grep -riE "migrate|seed|fixture" Makefile justfile package.json 2>/dev/null
```

Is there a database at all; if so, how does a fresh instance normally get
populated for local dev - a migration + fixture load, a restorable dump, or
nothing beyond empty tables.

## Ticket tracker

```bash
gh repo view --json url,owner 2>/dev/null
ls .github/ISSUE_TEMPLATE 2>/dev/null
gh issue list --limit 5 2>/dev/null   # read a few real ones for the actual convention in use
```

If `gh` isn't set up or the remote isn't GitHub, ask the user directly what
tracker they use (Linear, Jira, none) rather than guessing - there's no
generic way to detect an external tracker from the repo alone.

## Branch / PR conventions

```bash
git branch -a --sort=-committerdate | head -20
gh pr list --state all --limit 10 --json title,headRefName,baseRefName 2>/dev/null
git remote show origin 2>/dev/null | grep "HEAD branch"
```

Note: default base branch, an existing branch-naming pattern (if the repo
already has one from other contributors, prefer matching it over inventing
a new prefix), PR title/body style, whether PRs stack.

## Host resource signal (only if containerized)

```bash
docker info --format '{{.MemTotal}}' 2>/dev/null | awk '{printf "%.1f GB\n", $1/1073741824}'
docker info --format '{{.NCPU}}' 2>/dev/null
```

Used only to propose a per-stack concurrency ceiling in SKILL.md step 3 -
propose a number from this, then confirm with the user rather than
inventing one.

## Interactive picker (fzf)

```bash
command -v fzf 2>/dev/null
command -v brew apt apt-get dnf pacman 2>/dev/null   # which install command would even apply
```

Note whether `fzf` is already on the PATH - if not, this is the input
SKILL.md step 3 needs to ask the install-now-or-skip question about (see
cli-architecture.md's Mechanism 10). Note which package manager is actually
available so the proposed install command is real rather than guessed.

## Existing similar tooling

```bash
find . -maxdepth 2 -iname "*ctl" -o -iname "*worktree*" 2>/dev/null
ls ~/.claude/skills 2>/dev/null
```

If something already covers this ground, surface it and ask whether to
extend rather than duplicate - per SKILL.md step 0.
ORCHARD_EOF

mkdir -p "$(dirname "$SKILL_DIR/lib/ui.sh")"
cat > "$SKILL_DIR/lib/ui.sh" <<'ORCHARD_EOF'
# Generic UI helpers - colors, prompts, dependency checks.
#
# Portable bash: no associative arrays, no bashisms newer than bash 3.2, since
# stock macOS bash is 3.2 and this must work there without requiring homebrew
# bash or zsh. Copied verbatim into every generated CLI - never hand-authored
# or edited per project; anything project-specific is a value in config.sh,
# never a change to this file.
#
# CLI_YES=1 (set by a --yes flag the generated CLI's own arg parsing owns)
# makes every yes/no prompt answer YES and every free-text prompt take its
# default - a caller that passed --yes has already decided, including for
# destructive prompts whose default is deliberately "n". A choice with no
# safe default (which worktree, which dump) still refuses to guess even
# under --yes - see ask()/ask_yn() below and picker.sh's own refusal.

# shellcheck disable=SC2034  # C_CYA is for consumers of this file (e.g. highlighting a slot number), not used here
if [ -t 1 ]; then
  C_RESET=$'\033[0m'; C_B=$'\033[1m'; C_DIM=$'\033[2m'
  C_RED=$'\033[31m'; C_GRN=$'\033[32m'; C_YEL=$'\033[33m'; C_CYA=$'\033[36m'
else
  C_RESET=''; C_B=''; C_DIM=''; C_RED=''; C_GRN=''; C_YEL=''; C_CYA=''
fi

die()  { printf '%s%s✗%s %s\n' "$C_RED" "$C_B" "$C_RESET" "$*" >&2; exit 1; }
warn() { printf '%s!%s %s\n' "$C_YEL" "$C_RESET" "$*" >&2; }
ok()   { printf '%s✓%s %s\n' "$C_GRN" "$C_RESET" "$*"; }
info() { printf '  %s\n' "$*"; }
dim()  { printf '%s%s%s\n' "$C_DIM" "$*" "$C_RESET"; }
step() { printf '\n%s▶ %s%s\n' "$C_B" "$*" "$C_RESET"; }
hr()   { printf '%s%s%s\n' "$C_DIM" "--------------------------------------------------------------------------" "$C_RESET"; }

# Yes/no, default in $2 ("y" or "n", default "n").
ask_yn() {  # <prompt> [default y|n]
  local prompt="$1" def="${2:-n}" reply hint
  [ "$def" = y ] && hint="[Y/n]" || hint="[y/N]"
  if [ "${CLI_YES:-0}" = 1 ]; then
    dim "  $prompt $hint y (--yes)"
    return 0
  fi
  printf '%s %s ' "$prompt" "$hint"
  read -r reply
  [ -z "$reply" ] && reply="$def"
  case "$reply" in
    y|Y|yes|YES) return 0 ;;
    *) return 1 ;;
  esac
}

# Free-text prompt with a default. Empty input takes the default. Under
# CLI_YES with no default there is nothing safe to assume - the caller must
# supply the value as a flag instead of reaching this prompt at all.
ask() {  # <varname> <prompt> [default]
  local __var="$1" prompt="$2" def="$3" reply
  if [ "${CLI_YES:-0}" = 1 ]; then
    [ -n "$def" ] || die "--yes cannot answer '$prompt' - pass it as a flag."
    dim "  $prompt [$def] (--yes)"
    eval "$__var=\"\$def\""
    return 0
  fi
  if [ -n "$def" ]; then
    printf '%s [%s]: ' "$prompt" "$def"
  else
    printf '%s: ' "$prompt"
  fi
  read -r reply
  [ -z "$reply" ] && reply="$def"
  eval "$__var=\"\$reply\""
}

pause() {
  [ "${CLI_YES:-0}" = 1 ] && return 0
  printf '\n%sPress Enter to continue...%s' "$C_DIM" "$C_RESET"
  read -r _unused
}

need() {  # <command> [why]
  command -v "$1" >/dev/null 2>&1 || die "$1 not found${2:+ ($2)}"
}
ORCHARD_EOF

mkdir -p "$(dirname "$SKILL_DIR/lib/picker.sh")"
cat > "$SKILL_DIR/lib/picker.sh" <<'ORCHARD_EOF'
# Generic interactive picker (Mechanism 10) - fzf if available, checked at
# runtime on every call (never cached from setup time), else a plain numbered
# menu. fzf is a pure enhancement here, never a hard dependency: nothing in
# this file dies if fzf is missing.
#
# Copied verbatim into every generated CLI. Depends on ui.sh (die/warn),
# which must be sourced first.
#
# Public API (mirrors boostctl's own, so generated code reads familiarly):
#   pick_one <prompt> [extra fzf args...]          -> one line, or __QUIT__
#   pick_one_or_skip <prompt> [extra fzf args...]  -> line, __SKIP__, or __QUIT__
#   pick_many <prompt> [extra fzf args...]         -> one line per pick, or __QUIT__
# All three read candidate lines from stdin. "extra fzf args" (e.g.
# --with-nth=2.. --delimiter=$'\t' to hide a leading key field) apply only
# when fzf backs the pick - the numbered-menu fallback shows the raw line,
# hidden fields included, since it has no column-hiding of its own.

SKIP_LINE='<< skip this step'

_pick_fzf() {  # <mode> <skippable> <prompt> [extra fzf args...]
  local mode="$1" skippable="$2" prompt="$3" lines choice extra_header
  shift 3
  lines="$(cat)"
  local -a fzf_opts=(--prompt="$prompt" --height=40% --reverse)
  if [ "$mode" = many ]; then
    extra_header='Tab: mark   Enter: confirm   Esc: cancel'
    fzf_opts+=(--multi)
  else
    extra_header='Enter: choose   Esc: cancel'
  fi
  fzf_opts+=(--header="$extra_header")
  choice="$(
    { printf '%s\n' "$lines"
      [ "$skippable" = 1 ] && printf '%s\n' "$SKIP_LINE"
    } | fzf "${fzf_opts[@]}" "$@"
  )"
  if [ -z "$choice" ]; then printf '__QUIT__\n'; return 0; fi
  if [ "$mode" != many ] && [ "$choice" = "$SKIP_LINE" ]; then
    printf '__SKIP__\n'; return 0
  fi
  printf '%s\n' "$choice"
}

_pick_fallback() {  # <mode> <skippable> <prompt>
  # Candidate lines come in on this function's own stdin (the pipe every
  # caller feeds it), which reaches EOF once the while-loop below drains it -
  # so the user's actual choice, read afterward, must come from the
  # controlling terminal instead, or it would read nothing at all.
  local mode="$1" skippable="$2" prompt="$3" i=0 line reply n out
  local -a items=()
  printf '%s\n' "$prompt" >&2
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    i=$((i + 1))
    items[i]="$line"
    printf '  %d) %s\n' "$i" "$line" >&2
  done
  [ "$skippable" = 1 ] && printf '  s) skip this step\n' >&2
  printf '  q) cancel\n' >&2
  if [ "$mode" = many ]; then
    printf 'Numbers (space or comma separated): ' >&2
  else
    printf 'Number: ' >&2
  fi
  read -r reply </dev/tty
  case "$reply" in
    ''|q|Q) printf '__QUIT__\n'; return 0 ;;
    s|S)
      if [ "$skippable" = 1 ]; then printf '__SKIP__\n'; else printf '__QUIT__\n'; fi
      return 0
      ;;
  esac
  out=''
  for n in $(printf '%s' "$reply" | tr ',' ' '); do
    case "$n" in
      ''|*[!0-9]*) continue ;;
    esac
    if [ "$n" -ge 1 ] && [ "$n" -le "$i" ]; then
      out="${out}${items[n]}
"
    fi
  done
  if [ -z "$out" ]; then printf '__QUIT__\n'; return 0; fi
  printf '%s' "$out"
}

_pick() {  # <mode:one|many> <skippable:0|1> <prompt> [extra fzf args...]
  local mode="$1" skippable="$2" prompt="$3"
  shift 3
  local lines
  lines="$(cat)"
  if [ "${CLI_YES:-0}" = 1 ]; then
    die "--yes cannot answer '$prompt' - pass the choice as a flag."
  fi
  if command -v fzf >/dev/null 2>&1; then
    printf '%s\n' "$lines" | _pick_fzf "$mode" "$skippable" "$prompt" "$@"
  else
    printf '%s\n' "$lines" | _pick_fallback "$mode" "$skippable" "$prompt"
  fi
}

pick_one()         { _pick one  0 "$@"; }
pick_one_or_skip() { _pick one  1 "$@"; }
pick_many()        { _pick many 0 "$@"; }
ORCHARD_EOF

mkdir -p "$(dirname "$SKILL_DIR/lib/registry.sh")"
cat > "$SKILL_DIR/lib/registry.sh" <<'ORCHARD_EOF'
# Generic worktree registry (Mechanism 2): one tab-separated row per
# worktree, in a file outside the git-tracked tree - never something to merge
# or conflict over. Copied verbatim into every generated CLI; the only
# project-specific input is REG_COLS (set by config.sh), a space-separated
# list of column names, e.g. "slot path branch project web db redis created".
#
# Fixed contract every config.sh must follow: column 2 of REG_COLS is always
# "path" - registry_put()/registry_delete_path() key on it by position rather
# than re-resolving the column name on every call.
#
# Depends on ui.sh (die), which must be sourced first. Also expects REGISTRY
# and REGISTRY_LOCK (both set by config.sh) to be absolute paths outside the
# project's git tree.

registry_init() {
  [ -f "$REGISTRY" ] && return 0
  mkdir -p "$(dirname "$REGISTRY")"
  {
    printf '# %s registry\n#\n' "${CLI_ALIAS:-cli}"
    printf '# %s\n' "$REG_COLS"
  } > "$REGISTRY"
}

# mkdir is atomic, so two concurrent runs can never claim the same allocation.
registry_lock() {
  local tries=0
  until mkdir "$REGISTRY_LOCK" 2>/dev/null; do
    tries=$((tries + 1))
    if [ "$tries" -gt 50 ]; then
      die "registry is locked by another run.
If nothing else is running, remove: $REGISTRY_LOCK"
    fi
    sleep 0.1
  done
}
registry_unlock() { rmdir "$REGISTRY_LOCK" 2>/dev/null || true; }

registry_rows() {
  grep -v '^#' "$REGISTRY" 2>/dev/null | grep -v '^[[:space:]]*$'
}

_reg_col_index() {  # <name> -> 1-based index into REG_COLS, or empty
  local name="$1" i=0 c
  for c in $REG_COLS; do
    i=$((i + 1))
    if [ "$c" = "$name" ]; then printf '%s' "$i"; return 0; fi
  done
}

# Print the row matching <col-name>=<value>, or nothing.
registry_row_for() {  # <col-name> <value>
  local idx
  idx="$(_reg_col_index "$1")"
  [ -n "$idx" ] || return 1
  registry_rows | awk -F'\t' -v i="$idx" -v v="$2" '$i == v { print; exit }'
}

registry_row_for_path() {
  local p
  p="$(cd "$1" 2>/dev/null && pwd -P)" || p="$1"
  registry_row_for path "$p"
}

reg_field() {  # <row> <col-name>
  local idx
  idx="$(_reg_col_index "$2")"
  [ -n "$idx" ] || return 1
  printf '%s' "$1" | awk -F'\t' -v i="$idx" '{print $i}'
}

registry_slots() { registry_rows | awk -F'\t' '{print $1}' | sort -n; }

# Replace (matched by path, REG_COLS' 2nd column) or append a row. Caller
# holds the lock. Pass exactly as many values as REG_COLS has columns, in
# that order - REG_COLS is config.sh's single source of truth for both the
# header and every registry_put call site.
registry_put() {
  local wtpath="$2" tmp joined
  tmp="$(mktemp)"
  awk -F'\t' -v p="$wtpath" 'BEGIN{OFS="\t"} /^#/ {print; next} $2 != p {print}' \
    "$REGISTRY" > "$tmp"
  joined="$(IFS=$'\t'; printf '%s' "$*")"
  printf '%s\n' "$joined" >> "$tmp"
  {
    grep '^#' "$tmp"
    grep -v '^#' "$tmp" | sort -t "$(printf '\t')" -k1,1
  } > "$REGISTRY"
  rm -f "$tmp"
}

registry_delete_path() {  # <path>
  local wtpath="$1" tmp
  tmp="$(mktemp)"
  awk -F'\t' -v p="$wtpath" '/^#/ {print; next} $2 != p {print}' "$REGISTRY" > "$tmp"
  mv "$tmp" "$REGISTRY"
}
ORCHARD_EOF

mkdir -p "$(dirname "$SKILL_DIR/lib/worktree.sh")"
cat > "$SKILL_DIR/lib/worktree.sh" <<'ORCHARD_EOF'
# Generic git-worktree helpers (Mechanism 7's core) - locating worktrees and
# resolving which one a command should act on. Stack-agnostic: nothing here
# assumes Docker, a database, or any runtime service.
#
# Copied verbatim into every generated CLI. Depends on ui.sh (die) and
# registry.sh (registry_row_for, reg_field) plus picker.sh (pick_one), all of
# which must be sourced first. Expects MAIN_ROOT (set by config.sh) to be the
# main checkout's absolute path.

worktree_of() {  # [path=$PWD] -> its worktree top-level, or empty
  git -C "${1:-$PWD}" rev-parse --show-toplevel 2>/dev/null
}

branch_of() {  # <worktree>
  git -C "$1" rev-parse --abbrev-ref HEAD 2>/dev/null
}

is_main_worktree() {  # <worktree> -> 0 if it is MAIN_ROOT
  local wt
  wt="$(cd "$1" 2>/dev/null && pwd -P)" || return 1
  [ "$wt" = "$MAIN_ROOT" ]
}

# Every worktree git knows about for MAIN_ROOT, one absolute path per line.
git_worktrees() {
  git -C "$MAIN_ROOT" worktree list --porcelain | awk '/^worktree /{print $2}'
}

# One line per worktree for a picker: the path as a hidden first field (tab-
# delimited), then a display column. Deliberately asks nothing of Docker or
# any runtime service, so it stays instant - a project's own status/info
# command is where live container state belongs.
_worktree_picker_lines() {
  local wt row slot
  for wt in $(git_worktrees); do
    [ -d "$wt" ] || continue
    slot='-'
    if row="$(registry_row_for_path "$wt")" && [ -n "$row" ]; then
      slot="$(reg_field "$row" slot 2>/dev/null)"
      [ -n "$slot" ] || slot='-'
    fi
    printf '%s\tslot %-4s %-38s %s\n' "$wt" "$slot" "$(branch_of "$wt")" "$(basename "$wt")"
  done
}

# fzf/numbered-menu pick over every worktree. Prints a path, or __QUIT__.
worktree_picker() {  # [prompt]
  local prompt="${1:-worktree> }" c
  c="$(_worktree_picker_lines | pick_one "$prompt" --with-nth=2.. --delimiter=$'\t')"
  case "$c" in
    __QUIT__|__SKIP__|'') printf '__QUIT__\n' ;;
    *) printf '%s\n' "${c%%$'\t'*}" ;;
  esac
}

# Resolve which worktree a command should act on, in this order:
#   1. an explicit path argument
#   2. the worktree containing $PWD
#   3. the interactive picker (Mechanism 10)
# Prints the path, or __QUIT__. Every generated lifecycle/review/pr command
# that targets one worktree among several must resolve it through this
# function rather than requiring the path as a hard argument - see
# cli-architecture.md's Mechanisms 7, 9 and 10.
resolve_worktree() {  # [explicit-path]
  local explicit="$1" wt
  if [ -n "$explicit" ]; then
    [ -d "$explicit" ] || die "no such directory: $explicit"
    (cd "$explicit" && pwd -P)
    return 0
  fi
  wt="$(worktree_of "$PWD")"
  if [ -n "$wt" ]; then
    printf '%s\n' "$wt"
    return 0
  fi
  worktree_picker 'worktree> '
}
ORCHARD_EOF

mkdir -p "$(dirname "$SKILL_DIR/lib/table.sh")"
cat > "$SKILL_DIR/lib/table.sh" <<'ORCHARD_EOF'
# The `table` command (part of Mechanism 7): every registered worktree as one
# table, built to be read or pasted. Where `status` reports how each worktree
# is doing right now, `table` reports where each one is - so it reads only the
# registry and git, stays instant, and works with every stack stopped.
#
# On a terminal it draws a box table sized to the content. Piped or
# redirected it prints markdown, so `<bin> table | pbcopy` pastes into a PR or
# a ticket as a real table. --markdown forces that form on a terminal too.
#
# URLs are written out in full: terminals turn "http://localhost:8010" into a
# click and leave ":8010" as dead text. So when the window is narrow the
# branch column is the one that shrinks.
#
# Copied verbatim into every generated CLI. Portable bash 3.2. Depends on
# ui.sh (colors, die, warn), registry.sh (registry_init, registry_rows,
# reg_field) and worktree.sh (branch_of), all sourced first. config.sh sets:
#   TABLE_COLS="slot branch web:url mail:url db"
#       One entry per column, in display order. Each is a REG_COLS name read
#       from the registry row. "branch" is read live from git instead, since
#       the registry only knows the branch the worktree was created on.
#       A ":url" suffix turns a port into a full URL.
#   TABLE_HEADERS="Slot|Branch|Site|Maildev UI|Postgres"
#       One header per TABLE_COLS entry, separated by "|".
#   TABLE_URL_PREFIX="http://localhost:"      # optional, this is the default
# A project with no runtime services uses e.g. TABLE_COLS="branch path".

_tbl_repeat() {  # <char> <count>
  local out='' i=0
  while [ "$i" -lt "$2" ]; do out="$out$1"; i=$((i + 1)); done
  printf '%s' "$out"
}

# Fixed-width cell: cut with an ellipsis, then pad. Pads by hand because
# printf's %-Ns counts bytes, which misaligns any non-ASCII branch name.
_tbl_cell() {  # <text> <width>
  local s="$1" w="$2" pad
  if [ "${#s}" -gt "$w" ]; then s="${s:0:$((w - 1))}…"; fi
  pad=$((w - ${#s}))
  [ "$pad" -lt 0 ] && pad=0
  printf '%s%*s' "$s" "$pad" ''
}

# The terminal's width. COLUMNS is unset in a script, and stdout may be a
# pipe inside $(...), so ask the controlling terminal itself.
_tbl_term_width() {
  local w="${COLUMNS:-0}" size
  if [ "$w" -eq 0 ] 2>/dev/null; then
    size="$( (stty size < /dev/tty) 2>/dev/null )" || size=''
    w="${size##* }"
  fi
  case "$w" in ''|*[!0-9]*|0) w=100 ;; esac
  printf '%s' "$w"
}

# 1-based position of "branch" in TABLE_COLS, or 0 when it has none.
_tbl_branch_col() {
  local i=0 col
  for col in $TABLE_COLS; do
    i=$((i + 1))
    if [ "${col%%:*}" = branch ]; then printf '%s' "$i"; return 0; fi
  done
  printf '0'
}

# Header line, then one tab-separated line per registry row.
table_rows() {
  local row wt col name val out first
  printf '%s\n' "$TABLE_HEADERS" | tr '|' '\t'
  registry_rows | while IFS= read -r row; do
    wt="$(reg_field "$row" path)"
    out=''; first=1
    for col in $TABLE_COLS; do
      name="${col%%:*}"
      if [ "$name" = branch ]; then
        if [ -d "$wt" ]; then val="$(branch_of "$wt")"; else val='(directory missing)'; fi
      else
        val="$(reg_field "$row" "$name")"
        case "$col" in
          *:url)
            if [ -d "$wt" ] && [ -n "$val" ]; then
              val="${TABLE_URL_PREFIX:-http://localhost:}$val"
            else
              val=''
            fi
            ;;
        esac
      fi
      if [ "$first" = 1 ]; then out="$val"; first=0; else out="$out"$'\t'"$val"; fi
    done
    printf '%s\n' "$out"
  done
}

# Draw tab-separated lines from stdin (header first) as a box table, or as
# markdown when <markdown> is 1. <branch-col> (1-based, 0 for none) is the
# column that shrinks on a narrow terminal and gets backticks in markdown.
# Returns 1 when there is no row under the header.
table_render() {  # <markdown 0|1> [branch-col=0]
  local markdown="$1" bcol="${2:-0}"
  local us line n i ncols cell out sep total term
  local -a lines f widths
  us="$(printf '\037')"

  # Tabs become a non-whitespace separator so `read` keeps empty cells.
  while IFS= read -r line || [ -n "$line" ]; do
    [ -n "$line" ] || continue
    lines[${#lines[@]}]="$(printf '%s' "$line" | tr '\t' '\037')"
  done
  [ "${#lines[@]}" -gt 1 ] || return 1

  IFS="$us" read -r -a f <<EOF
${lines[0]}
EOF
  ncols="${#f[@]}"

  if [ "$markdown" = 1 ]; then
    n=0
    while [ "$n" -lt "${#lines[@]}" ]; do
      IFS="$us" read -r -a f <<EOF
${lines[$n]}
EOF
      out='|'; sep='|'; i=0
      while [ "$i" -lt "$ncols" ]; do
        cell="${f[$i]:-}"
        cell="${cell//|/\\|}"
        # Backticks so a slash-heavy branch name survives any renderer.
        if [ "$n" -gt 0 ] && [ "$((i + 1))" = "$bcol" ] && [ -n "$cell" ]; then
          cell="\`$cell\`"
        fi
        out="$out $cell |"; sep="$sep---|"
        i=$((i + 1))
      done
      printf '%s\n' "$out"
      [ "$n" = 0 ] && printf '%s\n' "$sep"
      n=$((n + 1))
    done
    return 0
  fi

  i=0
  while [ "$i" -lt "$ncols" ]; do widths[i]=0; i=$((i + 1)); done
  n=0
  while [ "$n" -lt "${#lines[@]}" ]; do
    IFS="$us" read -r -a f <<EOF
${lines[$n]}
EOF
    i=0
    while [ "$i" -lt "$ncols" ]; do
      cell="${f[$i]:-}"
      [ "${#cell}" -gt "${widths[i]}" ] && widths[i]="${#cell}"
      i=$((i + 1))
    done
    n=$((n + 1))
  done

  # A cut branch name still beats a table that wraps.
  if [ "$bcol" -gt 0 ] && [ "$bcol" -le "$ncols" ]; then
    total=$((ncols + 1)); i=0
    while [ "$i" -lt "$ncols" ]; do total=$((total + widths[i] + 2)); i=$((i + 1)); done
    term="$(_tbl_term_width)"
    if [ "$total" -gt "$term" ]; then
      i=$((bcol - 1))
      widths[i]=$((widths[i] - (total - term)))
      [ "${widths[i]}" -lt 18 ] && widths[i]=18
    fi
  fi

  _tbl_rule() {  # <left> <junction> <right>
    local r="$1" k=0
    while [ "$k" -lt "$ncols" ]; do
      r="$r$(_tbl_repeat '─' "$((widths[k] + 2))")"
      k=$((k + 1))
      [ "$k" -lt "$ncols" ] && r="$r$2"
    done
    printf '%s%s%s%s\n' "$C_DIM" "$r" "$3" "$C_RESET"
  }

  printf '\n'
  _tbl_rule '┌' '┬' '┐'
  n=0
  while [ "$n" -lt "${#lines[@]}" ]; do
    IFS="$us" read -r -a f <<EOF
${lines[$n]}
EOF
    out="${C_DIM}│${C_RESET}"; i=0
    while [ "$i" -lt "$ncols" ]; do
      cell="$(_tbl_cell "${f[$i]:-}" "${widths[i]}")"
      if [ "$n" = 0 ]; then
        cell="${C_B}${cell}${C_RESET}"
      elif [ "$i" = 0 ]; then
        cell="${C_CYA}${cell}${C_RESET}"
      fi
      out="$out $cell ${C_DIM}│${C_RESET}"
      i=$((i + 1))
    done
    printf '%s\n' "$out"
    [ "$n" = 0 ] && _tbl_rule '├' '┼' '┤'
    n=$((n + 1))
  done
  _tbl_rule '└' '┴' '┘'
  printf '\n'
}

# The command itself. The generated entrypoint dispatches `table` here.
cmd_table() {  # [--markdown]
  local markdown=0
  [ -t 1 ] || markdown=1
  while [ $# -gt 0 ]; do
    case "$1" in
      --markdown|--md) markdown=1; shift ;;
      *) die "unknown option for table: $1" ;;
    esac
  done
  registry_init
  table_rows | table_render "$markdown" "$(_tbl_branch_col)" \
    || warn "no worktrees in the registry"
}
ORCHARD_EOF

mkdir -p "$(dirname "$SKILL_DIR/lib/cd.sh")"
cat > "$SKILL_DIR/lib/cd.sh" <<'ORCHARD_EOF'
# The `cd` command (part of Mechanism 7): pick a worktree and land in it.
#
# A program cannot change its parent shell's directory, so there are three
# ways this ends, tried in this order:
#
#   CLI_CD_FILE is set    The shell wrapper function exported it (see
#                         cli-architecture.md, "The shell wrapper"). The
#                         path is written there and the wrapper does the real
#                         cd after this CLI exits.
#   no human in the run   --yes (CLI_YES=1) or no terminal on stdin/stdout:
#                         print the path and stay put. A script or sub-agent
#                         has nobody to type 'exit' out of a subshell.
#   otherwise             Open a subshell in the worktree; 'exit' comes back.
#
# Every command that should leave the user in a worktree - `cd`, and `new`
# after it provisions - goes through cd_into_worktree, so this choice lives
# in one place.
#
# Copied verbatim into every generated CLI. Portable bash 3.2. Depends on
# ui.sh (warn, dim, die, colors), registry.sh (registry_init,
# registry_row_for_path, reg_field) and worktree.sh (worktree_picker,
# branch_of), all sourced first.

# Land the caller in a worktree. Does not return when it opens the subshell.
cd_into_worktree() {  # <worktree>
  local wt
  wt="$(cd "$1" 2>/dev/null && pwd -P)" || {
    warn "cannot enter $1 - no such directory"
    return 1
  }

  if [ -n "${CLI_CD_FILE:-}" ]; then
    if printf '%s\n' "$wt" 2>/dev/null > "$CLI_CD_FILE"; then
      dim "   the shell wrapper will leave you in $(basename "$wt")"
      return 0
    fi
    warn "could not write $CLI_CD_FILE - opening a subshell instead"
  fi

  if [ "${CLI_YES:-0}" = 1 ] || [ ! -t 0 ] || [ ! -t 1 ]; then
    dim "   not an interactive run - staying put:  cd $wt"
    return 0
  fi

  printf '\n'
  dim "   a subshell - 'exit' returns here. Install the shell wrapper (README) to cd for real."
  printf '\n'
  cd "$wt" || return 1
  exec "${SHELL:-/bin/sh}"
}

# The command itself. The generated entrypoint dispatches `cd` here.
cmd_cd() {  # [worktree-path]
  local wt row slot=''
  registry_init
  if [ -n "${1:-}" ]; then
    [ -d "$1" ] || die "no such directory: $1"
    wt="$(cd "$1" && pwd -P)"
  else
    wt="$(worktree_picker 'cd to worktree> ')"
  fi
  [ "$wt" = __QUIT__ ] && return 1

  if row="$(registry_row_for_path "$wt")" && [ -n "$row" ]; then
    slot="$(reg_field "$row" slot 2>/dev/null)" || slot=''
  fi
  printf '\n-> %s%s%s   %s%s\n' "$C_B" "$(basename "$wt")" "$C_RESET" \
    "${slot:+slot ${C_CYA}${slot}${C_RESET}   }" "$(branch_of "$wt")"
  cd_into_worktree "$wt"
}
ORCHARD_EOF

mkdir -p "$(dirname "$SKILL_DIR/lib/slots.sh")"
cat > "$SKILL_DIR/lib/slots.sh" <<'ORCHARD_EOF'
# Port/slot arithmetic (Mechanism 1) - only shipped when the project has
# runtime services to isolate; skip this whole file for a project with
# nothing to bind a port to (a library, a CLI tool with no server/db).
#
# Deliberately plain indexed arrays, not associative ones: stock macOS bash
# (3.2) has no associative-array support, and this must work there without
# requiring homebrew bash or zsh. config.sh sets, in parallel:
#   SERVICE_NAMES=(web db redis ...)
#   SERVICE_BASES=(8000 5432 6379 ...)     # same index as SERVICE_NAMES
#   SLOT_STRIDE=10
#   RESERVED_PORTS="16000"                 # space-separated, never handed out
#
# Depends on ui.sh (warn) and registry.sh (registry_row_for), both of which
# must be sourced first.

port_base_for() {  # <service> -> base port, or empty if unknown
  local i
  for i in "${!SERVICE_NAMES[@]}"; do
    if [ "${SERVICE_NAMES[$i]}" = "$1" ]; then
      printf '%s' "${SERVICE_BASES[$i]}"
      return 0
    fi
  done
}

port_for() {  # <slot> <service>
  local base
  base="$(port_base_for "$2")"
  [ -n "$base" ] || return 1
  printf '%s' "$((base + SLOT_STRIDE * $1))"
}

port_busy() {  # <port> -> 0 if something is already listening
  lsof -nP -iTCP:"$1" -sTCP:LISTEN >/dev/null 2>&1
}

port_reserved() {  # <port> -> 0 if it's in RESERVED_PORTS
  local p
  for p in ${RESERVED_PORTS:-}; do
    [ "$p" = "$1" ] && return 0
  done
  return 1
}

# Lowest slot >= <start> that is neither registered nor blocked by a port
# already in use for any service in SERVICE_NAMES. Slot 0 is reserved for the
# main checkout and is never handed out here.
next_slot() {  # [start=1]
  # each assignment on its own line: shells expand the whole `local` line
  # before running it, so a later word cannot see an earlier one
  local start="${1:-1}"
  local slot="$start" svc p busy
  while [ "$slot" -lt 200 ]; do
    if [ -n "$(registry_row_for slot "$slot")" ]; then
      slot=$((slot + 1))
      continue
    fi
    busy=''
    for svc in "${SERVICE_NAMES[@]}"; do
      p="$(port_for "$slot" "$svc")"
      if port_reserved "$p"; then busy="$p (reserved)"; break; fi
      if port_busy "$p"; then busy="$p (in use)"; break; fi
    done
    if [ -n "$busy" ]; then
      warn "slot $slot skipped - port $busy"
      slot=$((slot + 1))
      continue
    fi
    printf '%s' "$slot"
    return 0
  done
  return 1
}
ORCHARD_EOF

mkdir -p "$(dirname "$SKILL_DIR/lib/artifacts.sh")"
cat > "$SKILL_DIR/lib/artifacts.sh" <<'ORCHARD_EOF'
# Generic review/PR-description artifact browsing (Mechanism 9) - list/show/
# open/path over one directory of files (either ARTIFACT_DIR/reviews or
# ARTIFACT_DIR/pr_descriptions - callers pass the directory explicitly, this
# file has no opinion on which). A <ref> is a filename, a partial/fuzzy
# substring match, or empty - empty always falls back to the interactive
# picker (Mechanism 10) rather than requiring the argument.
#
# Only shipped when a reviewer role (or a launcher role, for the PR-
# description side) was generated - see cli-architecture.md's Mechanism 8/9.
# Depends on ui.sh (warn) and picker.sh (pick_one), both of which must be
# sourced first.

_artifact_list() {  # <dir> -> "<path>\t<display>" lines, newest first
  local dir="$1" f
  [ -d "$dir" ] || return 0
  for f in "$dir"/*; do
    [ -f "$f" ] || continue
    printf '%s\t%s (%s)\n' "$f" "$(basename "$f")" "$(date -r "$f" '+%Y-%m-%d %H:%M' 2>/dev/null)"
  done | sort -t "$(printf '\t')" -k2 -r
}

# Resolve <ref> (a filename, a partial/fuzzy substring, or empty) to exactly
# one path in <dir>. Prints the path, or nothing (with a warning) on no
# match, ambiguous match, or a cancelled picker.
_artifact_resolve() {  # <dir> <ref>
  local dir="$1" ref="$2" matches n c
  if [ ! -d "$dir" ]; then
    warn "no such directory: $dir"
    return 1
  fi
  if [ -z "$ref" ]; then
    c="$(_artifact_list "$dir" | pick_one 'pick> ' --with-nth=2.. --delimiter=$'\t')"
    case "$c" in
      __QUIT__|__SKIP__|'') return 1 ;;
      *) printf '%s' "${c%%$'\t'*}"; return 0 ;;
    esac
  fi
  matches="$(_artifact_list "$dir" | awk -F'\t' -v r="$ref" '$0 ~ r || $1 ~ r {print $1}')"
  n=0
  [ -n "$matches" ] && n="$(printf '%s\n' "$matches" | grep -c .)"
  if [ "$n" -eq 0 ]; then
    warn "no artifact matching '$ref' in $dir"
    return 1
  fi
  if [ "$n" -gt 1 ]; then
    printf '%s\n' "$matches" | sed 's/^/  /' >&2
    warn "'$ref' matches more than one file - be more specific"
    return 1
  fi
  printf '%s' "$matches"
}

artifact_list_cmd() {  # <dir>
  _artifact_list "$1" | awk -F'\t' '{print $2}'
}

artifact_show_cmd() {  # <dir> [ref]
  local f
  f="$(_artifact_resolve "$1" "$2")" || return 1
  cat "$f"
}

artifact_open_cmd() {  # <dir> [ref]
  local f
  f="$(_artifact_resolve "$1" "$2")" || return 1
  if [ -n "${EDITOR:-}" ]; then
    "$EDITOR" "$f"
  else
    case "$(uname -s)" in
      Darwin) open "$f" ;;
      *) xdg-open "$f" 2>/dev/null || cat "$f" ;;
    esac
  fi
}

artifact_path_cmd() {  # <dir> [ref]
  _artifact_resolve "$1" "$2"
}
ORCHARD_EOF

mkdir -p "$(dirname "$SKILL_DIR/lib/pr.sh")"
cat > "$SKILL_DIR/lib/pr.sh" <<'ORCHARD_EOF'
# Generic PR command (Mechanism 6) - finds a worktree's PR-description file,
# gets it in front of the user, makes sure the branch is pushed (asking
# first, never silently), and opens a compare/new-PR URL with the title
# pre-filled. Never calls the "actually create the PR" API/CLI itself -
# copy-and-open only.
#
# Only shipped alongside a launcher role (free-ask/address-tickets), since
# those are what write the PR-description artifact this reads. Depends on
# ui.sh (info/warn/die/ask_yn) and artifacts.sh (_artifact_resolve), both of
# which must be sourced first. Expects MAIN_ROOT and REMOTE (set by
# config.sh) - REMOTE defaults to "origin" if config.sh doesn't set it.

# github.com only, since the compare-URL shape below is GitHub's. A project
# on a different forge needs its own version of this file - say so rather
# than silently building a wrong URL.
_repo_slug_from_remote() {  # -> owner/repo, or empty
  local remote="${REMOTE:-origin}" url
  url="$(git -C "$MAIN_ROOT" remote get-url "$remote" 2>/dev/null)" || return 1
  case "$url" in
    git@github.com:*) printf '%s' "${url#git@github.com:}" | sed 's/\.git$//' ;;
    https://github.com/*) printf '%s' "${url#https://github.com/}" | sed 's/\.git$//' ;;
    *) return 1 ;;
  esac
}

_open_url() {  # <url>
  case "$(uname -s)" in
    Darwin) open "$1" ;;
    *) xdg-open "$1" >/dev/null 2>&1 || info "open manually: $1" ;;
  esac
}

# <worktree> <pr-description-dir> [base-branch=main]
pr_open_cmd() {
  local wt="$1" pr_dir="$2" base="${3:-main}" branch slug f url

  branch="$(git -C "$wt" rev-parse --abbrev-ref HEAD 2>/dev/null)"
  [ -n "$branch" ] || die "could not determine the branch checked out in $wt"

  slug="$(_repo_slug_from_remote)" \
    || die "could not resolve a github.com owner/repo from remote '${REMOTE:-origin}'"

  f="$(_artifact_resolve "$pr_dir" "$branch" 2>/dev/null)" || true
  if [ -n "$f" ]; then
    info "PR description: $f"
    if command -v pbcopy >/dev/null 2>&1; then
      pbcopy < "$f"
      info "copied to clipboard"
    elif command -v xclip >/dev/null 2>&1; then
      xclip -selection clipboard < "$f"
      info "copied to clipboard"
    fi
  else
    warn "no PR-description file found for branch '$branch' in $pr_dir"
  fi

  if git -C "$wt" rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1; then
    if ask_yn "Push '$branch' now?" n; then
      (cd "$wt" && git push)
    fi
  else
    if ask_yn "Branch '$branch' has no upstream yet - push it now?" y; then
      (cd "$wt" && git push -u "${REMOTE:-origin}" "$branch")
    else
      warn "not pushed - GitHub can't open a compare view for a branch it can't see"
    fi
  fi

  url="https://github.com/$slug/compare/$base...$branch?expand=1"
  info "compare URL: $url"
  _open_url "$url"
}
ORCHARD_EOF

echo ""
echo "orchard-bootstrap installed to $SKILL_DIR"
echo "Restart Claude Code (or start a new session) so it picks up the skill,"
echo "then run /orchard-bootstrap in any project to bootstrap its isolation CLI + skills."
