#!/bin/bash
# The screenshot importer's real path in the real app, on one simulator:
#   scripts/statement_import_proof.sh <simulator id>
# 1. Draws the US bank feed (C1) and the statement table (C2) from the test corpus into PNGs
#    (ScreenshotOCREndToEndTests/testWritesTheLiveProofImages).
# 2. For each: adds it to the simulator's photo library, so it is the newest photo, and runs
#    StatementImportLiveTests, which opens the importer from Home, picks that photo in the system's
#    picker, checks the review, adds what is ticked and finds it on the list.
# Each run prints its LIVEPROOF lines; the logs are in the folder named at the end.
set -u
sim="${1:?usage: scripts/statement_import_proof.sh <simulator id>}"
cd "$(dirname "$0")/.." || exit 2
build="${PAUSELY_BUILD_DIR:-/tmp/PauselyBuild}"
dir=$(mktemp -d /tmp/pausely_statement_proof.XXXXXX) || exit 2

run() {  # target, log, then any environment for the test runner
  local target="$1" log="$2"; shift 2
  env "$@" xcodebuild test -scheme Pausely -destination "id=$sim" -derivedDataPath "$build" \
    -only-testing:"$target" -parallel-testing-enabled NO > "$log" 2>&1
  local code=$?
  grep -aE "LIVEPROOF|error:|Executed [0-9]+ test" "$log" | grep -v "picker tree" | cut -c1-300
  return $code
}

echo "== drawing the two pictures into $dir"
run PauselyTests/ScreenshotOCREndToEndTests/testWritesTheLiveProofImages "$dir/draw.log" \
  TEST_RUNNER_PAUSELY_STATEMENT_PNG_DIR="$dir" || { echo "FAILED: drawing"; exit 1; }
[ -s "$dir/pausely_feed.png" ] && [ -s "$dir/pausely_statement.png" ] || { echo "FAILED: no pictures in $dir"; exit 1; }

status=0
for which in feed statement; do
  echo "== $which: into the photo library, then the app"
  xcrun simctl addmedia "$sim" "$dir/pausely_$which.png" || { echo "FAILED: addmedia $which"; exit 1; }
  test=testTheBankFeedReachesTheList
  [ "$which" = statement ] && test=testTheStatementTableReachesTheList
  if run "PauselyUITests/StatementImportLiveTests/$test" "$dir/$which.log" TEST_RUNNER_PAUSELY_STATEMENT_PROOF="$which"; then
    echo "$which: passed"
  else
    echo "$which: FAILED (read $dir/$which.log)"; status=1
  fi
done
echo "logs: $dir"
exit $status
