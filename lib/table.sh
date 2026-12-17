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
