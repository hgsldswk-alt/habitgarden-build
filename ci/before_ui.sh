#!/bin/bash
# 375x667 pass of the UI flow tests on a throwaway iPhone SE; results come back under extra/se375.
# Runs before the large-screen flow. Failures are recorded here and never block that flow.
out=build/extra/se375
mkdir -p "$out"
runtime=$(xcrun simctl list runtimes -j | python3 -c 'import json,sys
r=[x for x in json.load(sys.stdin)["runtimes"] if x.get("isAvailable") and x.get("platform")=="iOS"]
print(r[-1]["identifier"] if r else "")')
device=$(xcrun simctl create se375 com.apple.CoreSimulator.SimDeviceType.iPhone-SE-3rd-generation "$runtime") || {
  echo "SE_RESULT=no-simulator runtime=$runtime" | tee "$out/SE_RESULT.txt"
  exit 0
}
scheme="${PROJECT}UI"
xcodebuild -list -project "$PROJECT.xcodeproj" | grep -q "^ *${scheme}$" || scheme="$PROJECT"
env -u SHOTS_DIR -u TEST_RUNNER_SHOTS_DIR xcodebuild test -project "$PROJECT.xcodeproj" -scheme "$scheme" \
  -destination "id=$device" -only-testing:"${PROJECT}UITests" \
  -retry-tests-on-failure -test-iterations 2 \
  -test-timeouts-enabled YES -default-test-execution-time-allowance 180 \
  -resultBundlePath build/se375.xcresult CODE_SIGNING_ALLOWED=NO > build/se375.log 2>&1
status=$?
passed=$(grep -cE "Test Case .* passed" build/se375.log)
failed=$(grep -cE "Test Case .* failed" build/se375.log)
echo "SE_RESULT=$status passed=$passed failed=$failed" | tee "$out/SE_RESULT.txt"
grep -E "Test Case .* failed|error:|TEST (SUCCEEDED|FAILED)" build/se375.log | tail -60 | tee "$out/failures.txt"
xcrun xcresulttool export attachments --path build/se375.xcresult --output-path "$out/shots" || true
xcrun simctl delete "$device" || true
