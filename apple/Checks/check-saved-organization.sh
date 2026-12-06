#!/bin/bash
set -euo pipefail
ulimit -c 0
task_root="$(cd "$(dirname "$0")/.." && pwd)"
check_dir="$(mktemp -d "${TMPDIR:-/tmp}/career-saved-organization.XXXXXX")"
trap 'rm -rf "$check_dir"' EXIT
compiler="$(xcrun --sdk macosx --find swiftc)"
mac_sdk="$(xcrun --sdk macosx --show-sdk-path)"
common=(-swift-version 5 -Onone -sdk "$mac_sdk" -module-cache-path "$check_dir/module-cache")
"$compiler" "${common[@]}" "$task_root/AhmadCareer/MobileApplicationClient.swift" \
  "$task_root/AhmadCareer/MobileApplicationState.swift" "$task_root/AhmadCareer/NativeApplicationsStore.swift" \
  "$task_root/AhmadCareer/CareerFeed.swift" "$task_root/AhmadCareer/CareerDiscovery.swift" \
  "$task_root/AhmadCareer/NativeLocalization.swift" "$task_root/Checks/SavedOrganizationCheck.swift" \
  -o "$check_dir/saved-organization-check"
"$check_dir/saved-organization-check"
"$compiler" "${common[@]}" "$task_root/AhmadCareer/MobileApplicationClient.swift" \
  "$task_root/AhmadCareer/NativeLocalization.swift" "$task_root/Checks/SavedSearchCheck.swift" \
  -o "$check_dir/saved-search-check"
"$check_dir/saved-search-check" "$task_root/../android/app/src/androidTest/assets/native-saved-search-v1.json" \
  "$task_root/../localization/native-copy.json"
python3 "$task_root/../scripts/generate-native-localization.py" --check
