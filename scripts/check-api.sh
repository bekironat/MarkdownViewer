#!/bin/sh
# Fails if the public API of MarkdownCore or MarkdownRendering breaks source compatibility with
# a released version. Run it before tagging a minor or patch release.
#
#   scripts/check-api.sh            compare with the latest tag
#   scripts/check-api.sh 1.2.0      compare with a given tag, branch or commit
#
# Breaks that are intended (for a major release) can be listed, one message per line, in
# scripts/api-breakage-allowlist.txt.
set -eu
cd "$(dirname "$0")/.."

baseline="${1:-$(git describe --tags --abbrev=0 2>/dev/null || true)}"
if [ -z "$baseline" ]; then
    echo "No release tag to compare with. Pass a tag, branch or commit: scripts/check-api.sh <ref>" >&2
    exit 2
fi

allowlist="scripts/api-breakage-allowlist.txt"
set -- swift package diagnose-api-breaking-changes "$baseline" --products MarkdownCore MarkdownRendering
if [ -s "$allowlist" ]; then
    set -- "$@" --breakage-allowlist-path "$allowlist"
fi

echo "Comparing the public API with ${baseline}…"
"$@"
