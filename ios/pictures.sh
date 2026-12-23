#!/bin/sh
# ./ios/pictures.sh FOLDER   draws the pages of the iPhone app as pictures, without a simulator
set -e
mkdir -p "$1"
FOLDER=$(cd "$1" && pwd)
cd "$(dirname "$0")/.."
APP=build/Pictures.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
SDK=$(xcrun --sdk macosx --show-sdk-path)
swiftc -swift-version 5 -parse-as-library -sdk "$SDK" -target "$(uname -m)-apple-ios18.0-macabi" \
    -Fsystem "$SDK/System/iOSSupport/System/Library/Frameworks" -I "$SDK/System/iOSSupport/usr/lib/swift" -L "$SDK/System/iOSSupport/usr/lib/swift" \
    Sources/Store.swift Sources/Sync.swift Sources/Poco.swift Sources/Details.swift Sources/Blocks.swift Sources/Focus.swift Sources/Calendars.swift Sources/Hand.swift Sources/Crumple.swift \
    ios/Logbook/Journal.swift ios/Logbook/Planner.swift ios/Shared/Countdown.swift ios/Widget/FocusCard.swift ios/Logbook/JournalView.swift ios/Logbook/SheetView.swift ios/Logbook/Drawing.swift ios/Logbook/DaysView.swift ios/Logbook/FocusView.swift tests/outside.swift tests/ios/pictures.swift -o "$APP/Contents/MacOS/Pictures"
cp assets/fonts/ShantellSans.ttf "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.logbook.pictures</string>
<key>CFBundleExecutable</key><string>Pictures</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>UIDeviceFamily</key><array><integer>2</integer></array>
<key>UIAppFonts</key><array><string>ShantellSans.ttf</string></array>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
</dict></plist>
PLIST
codesign -fs - "$APP"
# Without the last option macOS asks about the windows of a run that was cut off.
PICTURES="$FOLDER" LOGBOOK_POCO=http://127.0.0.1:9 "$APP/Contents/MacOS/Pictures" -ApplePersistenceIgnoreState YES
