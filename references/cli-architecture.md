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
