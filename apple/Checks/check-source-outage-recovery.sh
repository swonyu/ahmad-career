#!/bin/bash
set -euo pipefail
task_root="$(cd "$(dirname "$0")/.." && pwd)"
output="${1:?Pass an isolated output directory}"
mkdir -p "$output"
compiler="$(xcrun --sdk macosx --find swiftc)"
mac_sdk="$(xcrun --sdk macosx --show-sdk-path)"
"$compiler" -swift-version 5 -Onone -parse-as-library -sdk "$mac_sdk" \
  -module-cache-path "$output/module-cache" \
  "$task_root/AhmadCareer/MobileApplicationClient.swift" \
  "$task_root/AhmadCareer/MobileApplicationState.swift" \
  "$task_root/AhmadCareer/CareerFeed.swift" \
  "$task_root/AhmadCareer/CareerDiscovery.swift" \
  "$task_root/Checks/SourceOutageRecoveryCheck.swift" \
  -o "$output/source-outage-recovery-check"
"$output/source-outage-recovery-check" "$output"
