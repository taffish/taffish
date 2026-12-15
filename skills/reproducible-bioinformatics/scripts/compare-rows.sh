#!/bin/sh
# Compare full text records as an unordered multiset. Do not print private rows.
export LC_ALL=C
fail() {
    printf '%s\n' "$1" >&2
    exit 2
}
header=0
if [ "${1-}" = --header ]; then
    header=1
    shift
fi
[ "${1-}" != -- ] || shift
[ "$#" -eq 2 ] || fail 'Usage: compare-rows.sh [--header] [--] BASELINE NEW'
for file do
    [ -f "$file" ] && [ -r "$file" ] || fail 'Expected two readable regular text files.'
done

# Reject NULs before passing records to awk, which can truncate binary input.
umask 077
parent=${TMPDIR:-/tmp}
case $parent in /*) ;; *) parent=./$parent ;; esac
work=$(mktemp -d "$parent/compare-rows.XXXXXXXX") || fail 'Cannot create private comparison directory.'
trap 'rm -f "$work/old" "$work/new"; rmdir "$work"' EXIT
trap 'exit 2' HUP INT TERM
snapshot() {
    case $1 in /*) source_file=$1 ;; *) source_file=./$1 ;; esac
    if ! tr -d '\000' < "$source_file" > "$2" || ! cmp -s "$source_file" "$2"; then
        fail 'Input unreadable, changed during the copy, or contains NUL bytes.'
    fi
}
snapshot "$1" "$work/old"
snapshot "$2" "$work/new"

# Prefix every key so that numeric-looking text (e.g. 01 and 1) stays distinct.
summary=$(awk -v header="$header" '
    header && FNR == 1 { title[side] = ":" $0; next }
    side == 1 { old++; delta[":" $0]++; next }
    side == 2 { new++; delta[":" $0]-- }
    END {
        if (header && (!(1 in title) || !(2 in title))) exit 2
        h = !header ? "none" : (title[1] == title[2] ? "equal" : "different")
        for (key in delta) {
            if (delta[key] > 0) missing += delta[key]
            else extra -= delta[key]
        }
        result = (missing || extra || h == "different") ? "different" : "equal"
        printf "{\"result\":\"%s\",\"header\":\"%s\",\"baseline\":%.0f,\"new\":%.0f,\"missing\":%.0f,\"extra\":%.0f}\n", result, h, old, new, missing, extra
    }
' side=1 "$work/old" side=2 "$work/new") || fail 'Comparison failed. Check input size and required header lines.'

printf '%s\n' "$summary" || exit 2
case $summary in
    '{"result":"equal",'*) exit 0 ;;
    '{"result":"different",'*) exit 1 ;;
    *) exit 2 ;;
esac
