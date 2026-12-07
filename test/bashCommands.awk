## The commands in a bash file, for `make coverage` (test/coverage.sh):
## prints "first last" for each command xtrace would report, at one of its
## lines. A command spanning lines (continued with \, or holding a
## multi-line string, $(...) or array) is reported at its first or last.
## Keywords such as then and done, case patterns (with an empty arm),
## function headers, comments and here-document bodies aren't commands.
##
## Usage: awk -f test/bashCommands.awk file.sh

#######################################
# Read a line, keeping track of quotes left open at its end.
# Globals:
#   sq, dq, ansi - Inside single, double or $'...' quotes
#   cont - The line ends with a backslash, continuing the command
# Arguments:
#   s - The line
# Returns:
#   The line outside quotes and comments, each quoted part as Q
#######################################
function scan(s,    i, c, n, out) {
    out = ""; n = length(s)
    for (i = 1; i <= n; i++) {
        c = substr(s, i, 1)
        if (sq) {
            if (c == "\\" && ansi) { i++; continue }
            if (c == "'") { sq = 0; ansi = 0; out = out "Q" }
            continue
        }
        if (dq) {
            if (c == "\\") { i++; continue }
            if (c == "\"") { dq = 0; out = out "Q" }
            continue
        }
        if (c == "\\") { i++; if (i > n) cont = 1; continue }
        if (c == "'") { sq = 1; ansi = (i > 1 && substr(s, i - 1, 1) == "$"); continue }
        if (c == "\"") { dq = 1; continue }
        if (c == "#" && (i == 1 || substr(s, i - 1, 1) ~ /[ \t;(]/)) break
        out = out c
    }
    return out
}
#######################################
# Whether a line, as scan() gives it, holds no command of its own.
# Arguments:
#   bare - The line, trimmed
# Returns:
#   1 for a keyword, function header or case pattern line, else 0
#######################################
function keyword(bare) {
    if (bare ~ /^(then|else|fi|do|done|esac|;;|\{|\}|\(|\)|in)([ \t;<>|&].*)?$/) return 1
    if (bare ~ /^(function[ \t]+)?[A-Za-z_][A-Za-z0-9_]*[ \t]*(\(\))?[ \t]*\{$/) return 1
    # A case pattern alone on its line, eg `foo|bar)` or `(*)`, or with an
    # empty arm, eg `0) ;;`
    if (bare ~ /^\(?[^ \t()$]*([ \t]*\|[ \t]*[^ \t()$]*)*\)([ \t]*;;)?$/) return 1
    return 0
}
{
    if (heredoc != "") {
        t = $0; if (strip) sub(/^\t+/, "", t)
        if (t == heredoc) heredoc = ""
        next
    }
    open = (sq || dq || cont || array)
    cont = 0
    bare = scan($0)
    gsub(/^[ \t]+|[ \t]+$/, "", bare)
    if (!open) {
        first = 0
        if (bare != "" && !keyword(bare)) first = NR
    }
    if (bare ~ /=\($/) array = 1
    else if (array && bare ~ /^\)/) array = 0
    if (match(bare, /<<-?[ \t]*Q?[A-Za-z_]+/) && bare !~ /<<</) {
        w = substr(bare, RSTART, RLENGTH); strip = (w ~ /^<<-/)
        sub(/^<<-?[ \t]*Q?/, "", w)
        if (match($0, /<<-?[ \t]*['"][A-Za-z_]+['"]/)) {
            w = substr($0, RSTART, RLENGTH); gsub(/^<<-?[ \t]*['"]|['"]$/, "", w)
        }
        heredoc = w
    }
    if (first && !(sq || dq || cont || array)) { print first, NR; first = 0 }
}
