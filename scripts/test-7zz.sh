#!/bin/bash
set -euo pipefail

engine="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
"$engine" i > formats.txt
grep -F '7-Zip (z) 26.06 ' formats.txt
input='如压 test.bin'
dd if=/dev/urandom of="$input" bs=1024 count=1152 2>/dev/null

roundtrip() {
    local archive=$1
    shift
    "$engine" l -slt "$archive" "$@" > listing.txt
    # XZ streams do not store the original filename.
    if [[ "$archive" != *.xz ]]; then grep -Fx "Path = $input" listing.txt; fi
    "$engine" t "$archive" "$@" >/dev/null
    "$engine" x "$archive" "$@" -ooutput -y >/dev/null
    cmp "$input" "output/$input"
    rm "output/$input"
}
for format in zip 7z xz; do
    "$engine" a "-t$format" "$input.$format" "$input" >/dev/null
    roundtrip "$input.$format"
done
"$engine" a -t7z -pTestOnly -mhe=on -v1m split.7z "$input" >/dev/null
test -s split.7z.002
if "$engine" t split.7z.001 -pWrong >/dev/null 2>&1; then
    echo "Incorrect password accepted" >&2
    exit 1
fi
roundtrip split.7z.001 -pTestOnly
