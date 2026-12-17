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
