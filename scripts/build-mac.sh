#!/bin/sh
# Generates the Xcode project and builds the Mac app into App/build.noindex. Usage: scripts/build-mac.sh [Debug|Release]
# A Release build is installed through scripts/install-mac (shared-ui's templates/install-mac): with Forge running, the
# build is staged beside it and the app reloads into it by itself (LiveReload). Forge is never quit and the installed
# app is never written while it runs.
set -e
cd "$(dirname "$0")/../App"
../scripts/generate-project.sh --quiet
config="${1:-Debug}"
# A Release build installs through scripts/install-mac (shared-ui's template), which calls back here to build.
if [ "$config" = Release ] && [ -z "${INSTALL_MAC_BUILDING:-}" ]; then exec ../scripts/install-mac Release; fi
log="$(xcodebuild -project Forge.xcodeproj -scheme Forge -configuration "$config" -destination 'platform=macOS' \
  -derivedDataPath build.noindex CODE_SIGNING_ALLOWED=YES build 2>&1 || true)"
printf '%s\n' "$log" | grep -E "error:|BUILD" | head -20
printf '%s\n' "$log" | grep -q "BUILD SUCCEEDED" || exit 1
app="$(pwd)/build.noindex/Build/Products/$config/Forge.app"
echo "app: $app"
