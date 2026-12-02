#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
flutter_bin="${FLUTTER_BIN:-flutter}"
if ! command -v "$flutter_bin" >/dev/null 2>&1 && [[ -x ../.toolchains/flutter/bin/flutter ]]; then
  flutter_bin="../.toolchains/flutter/bin/flutter"
fi
"$flutter_bin" pub get --enforce-lockfile
"$flutter_bin" build macos --release --no-pub "$@"
printf '\nBuilt: %s/build/macos/Build/Products/Release/TodoNavi.app\n' "$PWD"
