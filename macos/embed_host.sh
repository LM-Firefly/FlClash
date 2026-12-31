#!/bin/sh
# The system shows a menu bar icon and asks for permissions only for an app, so the host gets one inside FlClash.
set -eu

contents="$TARGET_BUILD_DIR/$CONTENTS_FOLDER_PATH"
app="$contents/Library/LoginItems/FlClashHost.app"
plist="$app/Contents/Info.plist"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$BUILT_PRODUCTS_DIR/FlClashHost" "$app/Contents/MacOS/"
for icon in Assets.car AppIcon.icns; do
  if [ -f "$contents/Resources/$icon" ]; then
    cp "$contents/Resources/$icon" "$app/Contents/Resources/"
  fi
done

cp "$contents/Info.plist" "$plist"
plutil -replace CFBundleExecutable -string FlClashHost "$plist"
plutil -replace CFBundleIdentifier -string "$PRODUCT_BUNDLE_IDENTIFIER.host" "$plist"
plutil -replace LSUIElement -bool true "$plist"

# The system lists it by its file name, unless that is its name here and a language has another.
name=$(plutil -extract CFBundleDisplayName raw "$plist")
plutil -replace CFBundleDisplayName -string FlClashHost "$plist"
plutil -replace LSHasLocalizedDisplayName -bool true "$plist"
mkdir "$app/Contents/Resources/en.lproj"
printf 'CFBundleDisplayName = "%s";\n' "$name" > "$app/Contents/Resources/en.lproj/InfoPlist.strings"

plutil -remove CFBundleURLTypes "$plist"
plutil -remove NSMainNibFile "$plist"

if [ "${CODE_SIGNING_ALLOWED:-YES}" != NO ]; then
  codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" "$app"
fi
