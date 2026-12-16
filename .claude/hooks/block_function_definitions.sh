#!/usr/bin/env bash
# PreToolUse hook for Bash: blocks a command that defines a shell
# function (`name() { ...; }`, `function name { ...; }`). A definition
# shadows the command of the same name, so the permission checker
# cannot pre-approve it and it can only reach a manual prompt.
#
# Reads unquoted, non-heredoc text only: a definition inside quotes or
# a heredoc body does not define a function in this shell. A guard
# against a reflex, not a sandbox.
set -euo pipefail

INPUT="$(cat)"
COMMAND="$(printf '%s' "$INPUT" | jq -r '.tool_input.command // ""')"

[ -n "$COMMAND" ] || exit 0

# 1. Drop heredoc bodies, keeping the command text that precedes the
#    `<<WORD` redirect. `<<<` herestrings and `<(`/`>(` process
#    substitutions are left alone.
STRIPPED="$(printf '%s\n' "$COMMAND" | awk -v q="'" '
  {
    if (indelim) {
      line = $0
      if (dash) sub(/^[ \t]+/, "", line)
      if (line == delim) indelim = 0
      next
    }
    pos = index($0, "<<")
    if (pos > 0) {
      rest = substr($0, pos + 2)
      dash = 0
      if (substr(rest, 1, 1) == "-") { dash = 1; rest = substr(rest, 2) }
      sub(/^[ \t]+/, "", rest)
      if (match(rest, /^[^ \t;&|)>]+/)) {
        delim = substr(rest, 1, RLENGTH)
        gsub("[\"" q "]", "", delim)
        if (delim != "" && delim !~ /^[<(]/) {
          indelim = 1
          print substr($0, 1, pos - 1)
          next
        }
      }
    }
    print
  }
')"

# 2. Drop quoted spans, scanning left to right the way the shell does:
#    a backslash escapes the next character outside single quotes, so
#    `\"` inside a double-quoted span does not end it, and a quote
#    character inside the other kind of quotes does not open a span.
#    A span left open runs to the end of the command. Pure string
#    removal, never evaluated; over-removal only ever makes this hook
#    quieter, the safe direction for a false positive.
STRIPPED="$(printf '%s\n' "$STRIPPED" | awk -v sq="'" '
  BEGIN { state = "" }
  {
    out = ""
    n = length($0)
    for (i = 1; i <= n; i++) {
      c = substr($0, i, 1)
      if (state == sq) {
        if (c == sq) state = ""
      } else if (state == "\"") {
        if (c == "\\") i++
        else if (c == "\"") state = ""
      } else if (c == "\\") {
        out = out c substr($0, i + 1, 1)
        i++
      } else if (c == sq || c == "\"") {
        state = c
      } else {
        out = out c
      }
    }
    print out
  }
')"

# 3. Both definition forms. The body opener may sit on the next line,
#    so end-of-line counts as well as `{` / `(`.
NAME='[A-Za-z_][A-Za-z0-9_]*'
BOUNDARY='(^|[;&|(){}]|[[:space:]])'
POSIX_FORM="${NAME}[[:space:]]*\([[:space:]]*\)[[:space:]]*(\{|\(|$)"
KEYWORD_FORM="function[[:space:]]+${NAME}([[:space:]]*\([[:space:]]*\))?[[:space:]]*(\{|\(|$)"

if ! printf '%s' "$STRIPPED" |
     grep -qE "${BOUNDARY}(${KEYWORD_FORM}|${POSIX_FORM})"; then
  exit 0
fi

MATCH="$(printf '%s' "$STRIPPED" |
  grep -oE "${BOUNDARY}(${KEYWORD_FORM}|${POSIX_FORM})" | head -n1 |
  sed -E 's/^[[:space:]]+//')"

cat >&2 <<EOF
🚫 This command defines a shell function -- blocking.

Command: $COMMAND
Matched: $MATCH

A function definition shadows the command of the same name, so the
command text no longer says what runs, and the permission checker
cannot approve it ("a function definition in this command can't be
checked before it runs"). It therefore guarantees a manual approval
prompt rather than avoiding one.

Re-send the command without the definition. A no-op override such as
\`cd() { :; };\` is never the fix for a blocked or prompting \`cd\`: it
silently makes every later \`cd\` in the command do nothing, so the
rest of the command runs in the wrong directory. Drop the \`cd\`
instead (see CLAUDE.md, Shell Commands).

If shell logic genuinely needs a function, put it in a script file and
run the file.
EOF
exit 2
