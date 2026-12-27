#!/usr/bin/env bash
# Prints the Homebrew cask for one release, rendered from scripts/cask.rb.tmpl.
#
#   --version <x.y.z>   Release version (required)
#   --sha256 <hash>     SHA-256 of the release zip (required)
#   --unsigned          Keep the quarantine stopgap, for builds that are not notarized
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE="$SCRIPT_DIR/cask.rb.tmpl"
STOPGAP_BEGIN="# stopgap:begin"
STOPGAP_END="# stopgap:end"
VERSION_PATTERN='^[0-9]+\.[0-9]+\.[0-9]+$'
SHA256_PATTERN='^[0-9a-f]{64}$'

VERSION=""
SHA256=""
UNSIGNED=0

usage() {
    awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "${BASH_SOURCE[0]}"
}

fail() {
    echo "error: $*" >&2
    exit 1
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --version|--sha256) [[ $# -ge 2 ]] || fail "$1 needs a value" ;;
    esac
    case "$1" in
        --version) VERSION="$2"; shift 2 ;;
        --sha256) SHA256="$2"; shift 2 ;;
        --unsigned) UNSIGNED=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; fail "unknown argument: $1" ;;
    esac
done

[[ "$VERSION" =~ $VERSION_PATTERN ]] || fail "version '$VERSION' is not x.y.z"
[[ "$SHA256" =~ $SHA256_PATTERN ]] || fail "sha256 '$SHA256' is not 64 lowercase hex characters"
# Without both markers the block could be dropped or kept by accident.
for marker in "$STOPGAP_BEGIN" "$STOPGAP_END"; do
    [[ "$(grep -c "^ *$marker\$" "$TEMPLATE" || true)" == "1" ]] || fail "expected one '$marker' line in $TEMPLATE"
done

awk -v version="$VERSION" -v sha256="$SHA256" -v unsigned="$UNSIGNED" \
    -v begin_marker="$STOPGAP_BEGIN" -v end_marker="$STOPGAP_END" '
    { line = $0; sub(/^ +/, "", line) }
    line == begin_marker { in_stopgap = 1; next }
    # The blank line after a dropped block goes too, or two blank lines would meet.
    line == end_marker { in_stopgap = 0; skip_blank = (unsigned != 1); next }
    in_stopgap && unsigned != 1 { next }
    skip_blank { skip_blank = 0; if (line == "") next }
    { gsub(/@VERSION@/, version); gsub(/@SHA256@/, sha256); print }
' "$TEMPLATE"
