#!/bin/bash
# What the screenshot importer reads in your own screenshots, without adding anything to the app:
#   scripts/statement_import_check.sh <folder of screenshots> [currency, default USD] [simulator id]
#   DEVICE=<iPhone's xcodebuild id> scripts/statement_import_check.sh <folder> [currency]
# Every .png, .jpg or .heic in the folder is read by the same text reader and parser the app uses
# (ScreenshotFolderCheckTests), and each row is printed: likely, other charge or ended, with its
# amount, date and doubt. The currency "auto" reads a picture named <country>_… with that country's money.
#
# On the simulator (the default) the pictures are copied to a temporary folder on this Mac, read there
# and deleted. With DEVICE=<id> (an iPhone connected to this Mac, in developer mode, with the project's
# development signing) they are read by the iPhone's own text reader: the app and its tests are built
# for the phone (into PAUSELY_BUILD_DIR, default /tmp/PauselyBuildDevice) and installed, the pictures are
# copied into the app's own container on the phone (tmp/importcheck), read there by the same hosted test,
# and removed afterwards: the test deletes the folder when it ends, and the script checks it is gone and
# empties it if not. Nothing leaves the Mac and the phone, nothing else on the phone is touched, and no
# prompt on the phone is answered: if one appears (trust, sign-in), the run fails and says so.
#
# RAW=1 also prints the text the reader saw in each picture. TIMES=1 also prints how long the reader
# and the parser took on each picture (and the app's memory). NOW=2026-11-29 reads every picture as on
# that day, so relative days ("Today", "in 6 days") read the same from one run to the next. DUMP=<folder> also saves what the reader saw in each picture,
# with where each run sits, as <picture>.json (on an iPhone the files come back in the test's output);
# a folder of those files is read again without the reader, so a change to the parser is checked
# against the same text.
set -u
from="${1:?usage: scripts/statement_import_check.sh <folder> [currency] [simulator id]}"
currency="${2:-USD}"
sim="${3:-${PAUSELY_SIM:-CF05406A-F20E-4FC4-B3DA-5DA0E0BE4D87}}"
device="${DEVICE:-}"
[ -d "$from" ] || { echo "not a folder: $from"; exit 2; }
from="$(cd "$from" && pwd)"
cd "$(dirname "$0")/.." || exit 2
if [ -n "$device" ]; then build="${PAUSELY_BUILD_DIR:-/tmp/PauselyBuildDevice}"; else build="${PAUSELY_BUILD_DIR:-/tmp/PauselyBuild}"; fi
dump="${DUMP:-}"
if [ -n "$dump" ]; then mkdir -p "$dump" && dump="$(cd "$dump" && pwd)"; fi

# The simulator cannot read every folder of the Mac (Desktop, Documents and Downloads are protected),
# so the pictures are read from a copy.
work=$(mktemp -d /tmp/pausely_import_check.XXXXXX) || exit 2
copy="$work/pictures"
mkdir "$copy"
log="$work/run.log"
on_phone="tmp/importcheck"
bundle="com.pausely.app.Pausely"

# On the phone: the folder is gone, or emptied (an empty folder copied over it with its content removed).
phone_cleanup() {
  [ -n "$device" ] || return 0
  local listing="$work/phone_files.txt"
  xcrun devicectl device info files --device "$device" --domain-type appDataContainer --domain-identifier "$bundle" \
    --subdirectory "$on_phone" > "$listing" 2>&1
  if grep -q -E '\.(png|jpe?g|heic|json)' "$listing"; then
    mkdir -p "$work/empty"
    xcrun devicectl device copy to --device "$device" --domain-type appDataContainer --domain-identifier "$bundle" \
      --source "$work/empty/." --destination "$on_phone" --remove-existing-content true > /dev/null 2>&1
    echo "the pictures were still on the phone: emptied $on_phone"
  fi
}
trap 'phone_cleanup; rm -rf "$work"' EXIT

find "$from" -maxdepth 1 -type f \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.heic' -o -iname '*.json' \) \
  -exec cp {} "$copy"/ \;
[ -n "$(ls -A "$copy")" ] || { echo "no pictures in $from"; exit 2; }

if [ -n "$device" ]; then
  xcodebuild build-for-testing -scheme Pausely -destination "id=$device" -derivedDataPath "$build" -allowProvisioningUpdates \
    > "$log" 2>&1 || { kept=$(mktemp /tmp/pausely_import_check_log.XXXXXX); cp "$log" "$kept"; echo "the build failed: read $kept"; exit 1; }
  app="$build/Build/Products/Debug-iphoneos/Pausely.app"
  # Installed first, so the app's container is there to copy into (the test run installs it again, keeping it).
  xcrun devicectl device install app --device "$device" "$app" >> "$log" 2>&1 || { echo "could not install the app on the phone"; exit 1; }
  xcrun devicectl device copy to --device "$device" --domain-type appDataContainer --domain-identifier "$bundle" \
    --source "$copy/." --destination "$on_phone" --remove-existing-content true >> "$log" 2>&1 \
    || { echo "could not copy the pictures to the phone"; exit 1; }
  env TEST_RUNNER_PAUSELY_SCREENSHOT_CHECK_DIR="$on_phone" \
      TEST_RUNNER_PAUSELY_SCREENSHOT_CHECK_REMOVE=1 \
      TEST_RUNNER_PAUSELY_SCREENSHOT_CHECK_CURRENCY="$currency" \
      TEST_RUNNER_PAUSELY_SCREENSHOT_CHECK_RAW="${RAW:-}" \
      TEST_RUNNER_PAUSELY_SCREENSHOT_CHECK_TIMES="${TIMES:-}" \
      TEST_RUNNER_PAUSELY_SCREENSHOT_CHECK_NOW="${NOW:-}" \
      TEST_RUNNER_PAUSELY_SCREENSHOT_CHECK_DUMP="${dump:+print}" \
    xcodebuild test-without-building -scheme Pausely -destination "id=$device" -derivedDataPath "$build" \
    -only-testing:PauselyTests/ScreenshotFolderCheckTests >> "$log" 2>&1
  code=$?
else
  env TEST_RUNNER_PAUSELY_SCREENSHOT_CHECK_DIR="$copy" \
      TEST_RUNNER_PAUSELY_SCREENSHOT_CHECK_CURRENCY="$currency" \
      TEST_RUNNER_PAUSELY_SCREENSHOT_CHECK_RAW="${RAW:-}" \
      TEST_RUNNER_PAUSELY_SCREENSHOT_CHECK_TIMES="${TIMES:-}" \
      TEST_RUNNER_PAUSELY_SCREENSHOT_CHECK_NOW="${NOW:-}" \
      TEST_RUNNER_PAUSELY_SCREENSHOT_CHECK_DUMP="$dump" \
    xcodebuild test -scheme Pausely -destination "id=$sim" -derivedDataPath "$build" \
    -only-testing:PauselyTests/ScreenshotFolderCheckTests -parallel-testing-enabled NO > "$log" 2>&1
  code=$?
fi
grep -a "IMPORTCHECK " "$log" | sed 's/^.*IMPORTCHECK //'
if [ -n "$device" ] && [ -n "$dump" ]; then
  grep -a "IMPORTCHECKDUMP " "$log" | sed 's/^.*IMPORTCHECKDUMP //' | while read -r name data; do
    printf '%s' "$data" | base64 -D > "$dump/$name"
  done
fi
if [ $code -ne 0 ]; then
  kept=$(mktemp /tmp/pausely_import_check_log.XXXXXX)
  cp "$log" "$kept"
  echo "the run failed: read $kept"
fi
exit $code
