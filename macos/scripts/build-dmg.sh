#!/bin/zsh
set -euo pipefail

MACOS="${0:A:h:h}"
ROOT="${MACOS:h}"
TAG="$(git -C "$ROOT" describe --tags --always)"
RELEASE="$MACOS/build/Kalicat-${TAG#v}.dmg"
CASK="$MACOS/build/kalicat.rb"
IDENTITIES="$(security find-identity -v -p codesigning)"
IDENTITY="$(awk '/"Developer ID Application: / { print $2; exit }' <<< "$IDENTITIES")"
PROFILE="${KALICO_NOTARY_PROFILE:-}"

stop() {
  print -u2 "$1"
  exit 1
}

if [[ -n "$(git -C "$ROOT" status --porcelain)" ]]; then
  stop "commit the changes in $ROOT before packaging it"
fi
if [[ ! "$TAG" =~ '^v[0-9]+\.[0-9]+\.[0-9]+$' ]]; then
  stop "this commit is $TAG: check out a version tag, such as v1.2.0, before packaging it"
fi
if [[ -z "$IDENTITY" ]]; then
  stop "no Developer ID Application certificate in the keychain: macOS blocks a download signed any other way"
fi
if [[ -z "$PROFILE" ]]; then
  stop "set KALICO_NOTARY_PROFILE to a profile saved with xcrun notarytool store-credentials"
fi

WORK="$(mktemp -d)"
STAGING="$WORK/staging"
MOUNT="${WORK:A}/mount"
DMG="$WORK/${RELEASE:t}"
cleanup() {
  if [[ -d "$MOUNT/Kalicat.app" ]]; then
    diskutil eject force "$MOUNT"
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir "$STAGING" "$MOUNT"
rm -f "$RELEASE" "$CASK"

"$MACOS/scripts/build-app.sh"

ditto "$MACOS/build/Kalicat.app" "$STAGING/Kalicat.app"
ln -s /Applications "$STAGING/Applications"
diskutil image create from --format UDZO --volumeName Kalicat "$STAGING" "$DMG"
codesign --force --timestamp --sign "$IDENTITY" "$DMG"
xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$DMG"
spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"

diskutil image attach --readOnly --nobrowse --mountPoint "$MOUNT" "$DMG"
codesign --verify --deep --strict --verbose=2 "$MOUNT/Kalicat.app"
spctl --assess --type execute --verbose=2 "$MOUNT/Kalicat.app"
ENGINE_VERSION="$("$MOUNT/Kalicat.app/Contents/Helpers/job-engine" --version)"
if [[ "$ENGINE_VERSION" != *" $TAG" ]]; then
  stop "the engine in ${DMG:t} is not $TAG: $ENGINE_VERSION"
fi
diskutil eject force "$MOUNT"
mv "$DMG" "$RELEASE"
echo "built $RELEASE"

cat > "$CASK" <<EOF
cask "kalicat" do
  version "${TAG#v}"
  sha256 "$(shasum -a 256 "$RELEASE" | cut -d ' ' -f 1)"

  url "https://github.com/httpepo/Kalicat/releases/download/v#{version}/Kalicat-#{version}.dmg"
  name "Kalicat"
  desc "Finds jobs and sends a tailored resume to each one"
  homepage "https://github.com/httpepo/Kalicat"

  auto_updates true
  depends_on arch: :arm64
  depends_on macos: :tahoe

  app "Kalicat.app"

  uninstall quit: "com.jobengine.kalico"

  zap trash: "~/Library/Preferences/com.jobengine.kalico.plist"
end
EOF
echo "wrote $CASK"
