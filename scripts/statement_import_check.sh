#!/bin/bash
# What the screenshot importer reads in your own screenshots, without adding anything to the app:
#   scripts/statement_import_check.sh <folder of screenshots> [currency, default USD] [simulator id]
# Every .png, .jpg or .heic in the folder is read by the same text reader and parser the app uses
# (ScreenshotFolderCheckTests), and each row is printed: likely, other charge or ended, with its
# amount, date and doubt. The pictures are copied to a temporary folder on this Mac, read there and
# deleted; nothing is uploaded. RAW=1 also prints the text the reader saw in each picture. DUMP=<folder> also saves what the
# reader saw in each picture, with where each run sits, as <picture>.json; a folder of those files is read again without the
# reader, so a change to the parser is checked against the same text.
set -u
from="${1:?usage: scripts/statement_import_check.sh <folder> [currency] [simulator id]}"
currency="${2:-USD}"
sim="${3:-${PAUSELY_SIM:-CF05406A-F20E-4FC4-B3DA-5DA0E0BE4D87}}"
[ -d "$from" ] || { echo "not a folder: $from"; exit 2; }
from="$(cd "$from" && pwd)"
cd "$(dirname "$0")/.." || exit 2
build="${PAUSELY_BUILD_DIR:-/tmp/PauselyBuild}"

# The simulator cannot read every folder of the Mac (Desktop, Documents and Downloads are protected),
# so the pictures are read from a copy.
copy=$(mktemp -d /tmp/pausely_import_check.XXXXXX) || exit 2
trap 'rm -rf "$copy"' EXIT
find "$from" -maxdepth 1 -type f \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.heic' -o -iname '*.json' \) \
  -exec cp {} "$copy"/ \;
[ -n "$(ls -A "$copy")" ] || { echo "no pictures in $from"; exit 2; }

log="$copy/run.log"
env TEST_RUNNER_PAUSELY_SCREENSHOT_CHECK_DIR="$copy" \
    TEST_RUNNER_PAUSELY_SCREENSHOT_CHECK_CURRENCY="$currency" \
    TEST_RUNNER_PAUSELY_SCREENSHOT_CHECK_RAW="${RAW:-}" \
    TEST_RUNNER_PAUSELY_SCREENSHOT_CHECK_DUMP="${DUMP:-}" \
  xcodebuild test -scheme Pausely -destination "id=$sim" -derivedDataPath "$build" \
  -only-testing:PauselyTests/ScreenshotFolderCheckTests -parallel-testing-enabled NO > "$log" 2>&1
code=$?
grep -a "IMPORTCHECK" "$log" | sed 's/^.*IMPORTCHECK //'
if [ $code -ne 0 ]; then
  kept=$(mktemp /tmp/pausely_import_check_log.XXXXXX)
  cp "$log" "$kept"
  echo "the run failed: read $kept"
fi
exit $code
