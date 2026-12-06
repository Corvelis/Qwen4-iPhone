#!/usr/bin/env bash
set -euo pipefail

app_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
runtime_ios="$app_dir/packages/qwen_runtime/ios"

if ! xcrun --sdk iphoneos -f metal >/dev/null 2>&1; then
  echo "Install the Metal Toolchain in Xcode first: xcodebuild -downloadComponent MetalToolchain" >&2
  exit 1
fi

bash "$runtime_ios/scripts/build_default_metallib.sh"
bash "$runtime_ios/scripts/build_default_metallib.sh" --tensor
cd "$app_dir"
flutter precache --ios
flutter pub get "$@"
(cd ios && pod install)
