#!/usr/bin/env bash
# The tunnel mode on an Android emulator, against a test exit on the runner.
#
# Runs inside reactivecircus/android-emulator-runner's script step: the
# emulator is up (emulator-5554), the tree is the workspace, the AAR has
# been bound, and the Flutter dependencies are there.
set -euo pipefail

cd "$GITHUB_WORKSPACE/mobile/trial"

# The exit (UDP on the host's loopback: the emulator reaches it as
# 10.0.2.2, its NAT's alias for the host) serves a page and echoes UDP. The
# page is fetched from the shell's uid — which takes the system VPN — to see
# the tunnel's byte counters move.
go build -o "$RUNNER_TEMP/trialexit" ./tool/trialexit
CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -o "$RUNNER_TEMP/httpget" ./tool/httpget
"$RUNNER_TEMP/trialexit" -listen 127.0.0.1:15300 -password ci-only-for-this-run \
  > "$RUNNER_TEMP/trialexit.log" 2>&1 &
EXIT_PID=$!
trap 'kill $EXIT_PID 2>/dev/null || true' EXIT
sleep 2
cat "$RUNNER_TEMP/trialexit.log"
PAGE=$(awk '/^page/ {print $2}' "$RUNNER_TEMP/trialexit.log")
test -n "$PAGE"
echo "page: $PAGE"

adb push "$RUNNER_TEMP/httpget" /data/local/tmp/httpget
adb shell chmod 755 /data/local/tmp/httpget

# The VPN permission ahead of the test: the app's uid is allowed to activate a
# VPN, so VpnService.prepare returns null and no dialog comes up. This needs
# the package installed: install the application once before the test, and
# keep granting it while the test's own install runs.
flutter build apk --debug
adb install -r build/app/outputs/flutter-apk/app-debug.apk
adb shell appops set dev.yamabiko.yamabiko_trial ACTIVATE_VPN allow
( for _ in $(seq 1 90); do
    adb shell appops set dev.yamabiko.yamabiko_trial ACTIVATE_VPN allow 2>/dev/null || true
    sleep 1
  done ) &
GRANT_PID=$!

flutter test integration_test/tunnel_test.dart -d emulator-5554 \
  --dart-define=EXIT=10.0.2.2:15300 \
  --dart-define=PASSWORD=ci-only-for-this-run \
  --dart-define=PAGE="$PAGE" \
  --dart-define=PAGE_BYTES=262144 > "$RUNNER_TEMP/tunnel-test.log" 2>&1 &
TEST_PID=$!

# Where the tunnel is up is read off logcat, not the test's own print: when
# the test's stdout is a file it can be buffered until the test ends, which
# would hold the page back until its 120-second wait has already failed.
# The service logs "tunnel up" the moment establish() returns.
adb logcat -c 2>/dev/null || true
UP=0
for _ in $(seq 1 240); do
  if adb logcat -d -s YamabikoVpn:* 2>/dev/null | grep -q "tunnel up"; then
    UP=1
    break
  fi
  grep -q TUNNEL_UP "$RUNNER_TEMP/tunnel-test.log" 2>/dev/null && { UP=1; break; }
  kill -0 $TEST_PID 2>/dev/null || break
  sleep 1
done
kill $GRANT_PID 2>/dev/null || true
if [ "$UP" != 1 ]; then
  cat "$RUNNER_TEMP/tunnel-test.log"
  adb logcat -d -s YamabikoVpn:* YamabikoCore:* 2>/dev/null | tail -120 || true
  exit 1
fi

OUT=""
for i in $(seq 1 12); do
  OUT=$(adb shell "timeout 20 /data/local/tmp/httpget '$PAGE'" 2>&1 | tr -d '\r' || true)
  echo "httpget attempt $i: $OUT"
  case "$OUT" in
    "200 262144") break ;;
  esac
  # The tunnel has just come up: the first fetch can still be refused or
  # cut short (the exit's own handshake for the stream, the system's routes
  # settling). Try again; the test itself is polling the same counters.
  kill -0 $TEST_PID 2>/dev/null || break
  sleep 3
done
echo "httpget through the phone: $OUT"

set +e
wait $TEST_PID
STATUS=$?
set -e
cat "$RUNNER_TEMP/tunnel-test.log"
if [ $STATUS -ne 0 ]; then
  echo "integration test failed: $STATUS"
  adb logcat -d -s YamabikoVpn:* YamabikoCore:* 2>/dev/null | tail -120 || true
  exit $STATUS
fi
echo "$OUT" | grep -q "^200 262144$"
