#!/bin/sh
# Syncs the String Catalogs with Crowdin (see crowdin.yml).
#   Scripts/crowdin-sync.sh upload    - send the English strings and translator comments
#   Scripts/crowdin-sync.sh download  - write the translations back into the catalogs
# Needs the Crowdin CLI (brew install crowdin) and CROWDIN_PROJECT_ID / CROWDIN_PERSONAL_TOKEN.
set -eu
cd "$(dirname "$0")/.."

command -v crowdin >/dev/null || { echo "Crowdin CLI not found: brew install crowdin" >&2; exit 1; }
: "${CROWDIN_PROJECT_ID:?Set CROWDIN_PROJECT_ID}"
: "${CROWDIN_PERSONAL_TOKEN:?Set CROWDIN_PERSONAL_TOKEN}"

case "${1:-}" in
upload) crowdin upload sources ;;
download)
    crowdin download
    git diff --stat -- '*.xcstrings'
    ;;
*)
    echo "Usage: $0 upload|download" >&2
    exit 2
    ;;
esac
