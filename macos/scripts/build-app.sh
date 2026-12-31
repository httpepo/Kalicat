#!/bin/zsh
set -euo pipefail

MACOS="${0:A:h:h}"
ROOT="${MACOS:h}"
APP="$MACOS/build/Kalicat.app"
CONTENTS="$APP/Contents"
INFO="$CONTENTS/Info.plist"
ICON="$MACOS/Bundle/AppIcon.icon"
ASSETS="$MACOS/Bundle/Assets.xcassets"
ICON_INFO="$MACOS/build/IconInfo.plist"
VERSION="$(git -C "$ROOT" describe --tags --always --dirty)"

is_xcode() {
  [[ -x "$1/usr/bin/xcodebuild" ]]
}

if [[ -z "${DEVELOPER_DIR:-}" ]]; then
  for candidate in "$(xcode-select -p 2>/dev/null || true)" /Applications/Xcode.app/Contents/Developer; do
    if is_xcode "$candidate"; then
      export DEVELOPER_DIR="$candidate"
      break
    fi
  done
fi
if [[ -z "${DEVELOPER_DIR:-}" ]]; then
  print -u2 "Kalicat.app needs Xcode: the Command Line Tools cannot compile SwiftUI. Install Xcode in /Applications or set DEVELOPER_DIR"
  exit 1
fi

IDENTITIES="$(security find-identity -v -p codesigning)"
IDENTITY="$(awk '/"Developer ID Application: / { print $2; exit }' <<< "$IDENTITIES")"
if [[ -z "$IDENTITY" ]]; then
  IDENTITY="$(awk '/"Apple Development: / { print $2; exit }' <<< "$IDENTITIES")"
fi

sign() {
  if [[ -n "$IDENTITY" ]]; then
    codesign --force --timestamp --options runtime --sign "$IDENTITY" "$@"
  else
    codesign --force --sign - "$@"
  fi
}

make -C "$ROOT" build
swift build -c release --package-path "$MACOS" --product Kalicat
BIN="$(swift build -c release --package-path "$MACOS" --show-bin-path)"

rm -rf "$APP" "$ICON_INFO"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Helpers" "$CONTENTS/Resources/config/templates"
cp "$BIN/Kalicat" "$CONTENTS/MacOS/Kalicat"
cp "$ROOT/bin/job-engine" "$CONTENTS/Helpers/job-engine"
cp "$ROOT"/config/*.example.yaml "$CONTENTS/Resources/config/"
cp "$ROOT/config/templates/ats_resume.typ" "$CONTENTS/Resources/config/templates/"
cp -R "$MACOS/Bundle/Fonts" "$CONTENTS/Resources/Fonts"
cp "$MACOS/Bundle/Info.plist" "$INFO"
plutil -replace CFBundleShortVersionString -string "${VERSION#v}" "$INFO"
plutil -replace CFBundleVersion -string "$VERSION" "$INFO"

if [[ -d "$ICON" ]]; then
  xcrun actool "$ICON" "$ASSETS" --compile "$CONTENTS/Resources" --platform macosx --target-device mac \
    --minimum-deployment-target "$(plutil -extract LSMinimumSystemVersion raw "$INFO")" --app-icon AppIcon \
    --accent-color AccentColor \
    --output-partial-info-plist "$ICON_INFO" --output-format human-readable-text --errors --warnings
  /usr/libexec/PlistBuddy -c "Merge $ICON_INFO" "$INFO"
fi

sign --identifier com.jobengine.job-engine "$CONTENTS/Helpers/job-engine"
sign "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
echo "built $APP"
