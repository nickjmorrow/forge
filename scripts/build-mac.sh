#!/bin/sh
# Generates the Xcode project and builds the Mac app into App/build.noindex. Usage: scripts/build-mac.sh [Debug|Release] [dest.app]
# A Release build is then installed (at dest.app, /Applications/Forge.app by default) through SharedUI's install-mac-app:
# with Forge running, the build is staged beside it and the app reloads into it by itself (LiveReload). Forge is never
# quit and the installed app is never removed or replaced while it runs.
set -e
cd "$(dirname "$0")/../App"
../scripts/generate-project.sh --quiet
config="${1:-Debug}"
log="$(xcodebuild -project Forge.xcodeproj -scheme Forge -configuration "$config" -destination 'platform=macOS' \
  -derivedDataPath build.noindex CODE_SIGNING_ALLOWED=YES build 2>&1 || true)"
printf '%s\n' "$log" | grep -E "error:|BUILD" | head -20
printf '%s\n' "$log" | grep -q "BUILD SUCCEEDED" || exit 1
app="$(pwd)/build.noindex/Build/Products/$config/Forge.app"
echo "app: $app"
if [ "$config" = Release ]; then
    build.noindex/SourcePackages/checkouts/shared-ui/scripts/install-mac-app "$app" "${2:-/Applications/Forge.app}"
fi
