#!/bin/bash
set -euo pipefail
task_root="$(cd "$(dirname "$0")/.." && pwd)"
source_root="${CV_LOADING_SOURCE_ROOT:-$task_root}"
variant=current
baseline=(-Onone)
if [[ "${1:-}" == "baseline" ]]; then baseline=(-Onone -D AREA46_BASELINE); variant=baseline; fi
output="$task_root/BuildLogs/area46-loading/$variant"
mkdir -p "$output"
compiler="$(xcrun --sdk macosx --find swiftc)"
mac_sdk="$(xcrun --sdk macosx --show-sdk-path)"
# Compile the actual SwiftUI pagination condition into the gated host check.
# This checks the real condition, not rendered scrolling or navigation.
python3 - "$source_root/AhmadCareer/NativeDiscoveryViews.swift" "$output/ViewCondition.swift" <<'PY'
from pathlib import Path
import re, sys
source = Path(sys.argv[1]).read_text()
conditions = re.findall(r'if (search\.(?:canLoadMore|isLoading)(?: \|\| search\.(?:canLoadMore|isLoading))?) \{\s+Color\.clear\.frame\(height: 1\)', source)
assert len(conditions) == 1, "Expected one CV pagination task owner"
Path(sys.argv[2]).write_text('@MainActor func cvPaginationTriggerIsMounted(_ search: CVJobSearch) -> Bool { ' + conditions[0] + ' }\n')
PY
"$compiler" -swift-version 5 -Onone -parse-as-library -sdk "$mac_sdk" \
  -module-cache-path "$output/module-cache" "${baseline[@]}" \
  "$source_root/AhmadCareer/MobileApplicationClient.swift" \
  "$source_root/AhmadCareer/MobileApplicationState.swift" \
  "$source_root/AhmadCareer/CareerFeed.swift" \
  "$source_root/AhmadCareer/CareerDiscovery.swift" \
  "$task_root/Checks/CVLoadingContinuityCheck.swift" "$output/ViewCondition.swift" \
  -o "$output/cv-loading-check"
"$output/cv-loading-check"
