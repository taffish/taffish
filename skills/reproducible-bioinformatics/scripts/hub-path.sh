#!/bin/sh
# Resolve one plain Hub data link. Never open a file or fetch a URL.
export LC_ALL=C
invalid() {
    printf '%s\n' 'Expected a declaring /ai/ file and a plain link to a Hub .md or .json file under /ai/.' >&2
    exit 2
}

[ "$#" -eq 2 ] || invalid
case $1 in
    /ai/*.json|/ai/*.md) ;;
    *) invalid ;;
esac
case $1 in */../*|*/./*) invalid ;; esac
for path do
    case $path in
        *[!a-zA-Z0-9_./-]*|*//*) invalid ;;
        *.json|*.md) ;;
        *) invalid ;;
    esac
done

case $2 in
    /*) path=$2 ;;
    *)  path=${1%/*}/$2 ;;
esac
printf '%s\n' "$path" | awk -F/ '
{
    for (i = 2; i <= NF; i++) {
        if ($i == ".") continue
        if ($i == "..") {
            if (n < 1) exit 2
            n--
        } else {
            part[++n] = $i
        }
    }
    if (n < 2 || part[1] != "ai") exit 2
    for (i = 1; i <= n; i++) printf "/%s", part[i]
    print ""
}' || invalid
