#!/bin/sh
# ./build.sh          builds build/Logbook.app
# ./build.sh release  builds build/Logbook.zip for Apple silicon and Intel, without the sounds
# ./build.sh test     runs the tests against a temporary database
# ./build.sh identity creates the certificate that keeps the app's permissions across builds, once
# ./build.sh install  builds, replaces /Applications/Logbook.app, links the command and the agent skill
set -e
cd "$(dirname "$0")"
REPO=$PWD
mkdir -p build
IDENTITY="Logbook Signing"
signs() { security find-identity -p codesigning | grep -q "\"$IDENTITY\""; }

if [ "$1" = identity ]; then
    if signs; then echo "$IDENTITY is already in the keychain"; exit 0; fi
    umask 077
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    cat > "$tmp/cert.conf" <<CONF
[req]
distinguished_name = name
x509_extensions = usage
prompt = no
[name]
CN = $IDENTITY
[usage]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CONF
    /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 7300 -config "$tmp/cert.conf" -keyout "$tmp/key.pem" -out "$tmp/cert.pem"
    /usr/bin/openssl rand -hex 24 > "$tmp/pass"
    /usr/bin/openssl pkcs12 -export -inkey "$tmp/key.pem" -in "$tmp/cert.pem" -name "$IDENTITY" -passout "file:$tmp/pass" -out "$tmp/cert.p12"
    security import "$tmp/cert.p12" -k ~/Library/Keychains/login.keychain-db -P "$(cat "$tmp/pass")" -x -T /usr/bin/codesign
    signs
    exit
fi

if [ "$1" = test ]; then
    # Two programs without anything in common, side by side.
    sources=$(ls -d Sources/*.swift | grep -v main.swift)
    (swiftc -Onone $sources tests/*.swift -o build/tests && build/tests "$2") > build/tests.log 2>&1 & list=$!
    (swiftc -Onone $sources tests/shared.swift tests/outside.swift tests/calendar/main.swift -o build/tests-calendar && build/tests-calendar "$2") > build/tests-calendar.log 2>&1 & days=$!
    result=0
    wait $days || result=1
    cat build/tests-calendar.log
    wait $list || result=1
    cat build/tests.log
    exit $result
fi

APP=build/Logbook.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
ARCHS=$(uname -m)
if [ "$1" = release ]; then ARCHS="arm64 x86_64"; fi
rm -rf build/arch
mkdir build/arch
for arch in $ARCHS; do
    swiftc -target "$arch-apple-macos13.0" -Osize -wmo -Xlinker -dead_strip Sources/*.swift -o "build/arch/$arch" &
done
wait
# Fails when one of them did not compile.
(cd build/arch && lipo -create $ARCHS -output "$REPO/$APP/Contents/MacOS/Logbook")
strip -x "$APP/Contents/MacOS/Logbook"
cp assets/AppIcon.icns assets/MenuBarIcon.svg assets/fonts/ShantellSans.ttf "$APP/Contents/Resources/"
cp assets/fonts/OFL.txt "$APP/Contents/Resources/ShantellSans-OFL.txt"
if [ "$1" != release ] && [ -d assets/sounds ]; then cp -R assets/sounds "$APP/Contents/Resources/"; fi
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Logbook</string>
<key>CFBundleIdentifier</key><string>com.logbook.app</string>
<key>CFBundleExecutable</key><string>Logbook</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>2.0</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>LSUIElement</key><true/>
<key>NSCalendarsFullAccessUsageDescription</key><string>Logbook shows your appointments next to your tasks and saves the time you plan for a task.</string>
<key>NSCalendarsUsageDescription</key><string>Logbook shows your appointments next to your tasks and saves the time you plan for a task.</string>
</dict></plist>
PLIST
if signs; then
    codesign -fs "$IDENTITY" "$APP"
else
    echo "No signing certificate: macOS will ask for the calendar again. ./build.sh identity creates one."
    codesign -fs - "$APP"
fi

if [ "$1" = release ]; then
    rm -f build/Logbook.zip
    ditto -c -k --keepParent "$APP" build/Logbook.zip
fi

if [ "$1" = install ]; then
    rm -rf /Applications/Logbook.app
    cp -R "$APP" /Applications/
    mkdir -p ~/.local/bin ~/.claude/skills ~/.agents/skills
    ln -sfn /Applications/Logbook.app/Contents/MacOS/Logbook ~/.local/bin/logbook
    ln -sfn "$REPO/skill" ~/.claude/skills/logbook
    ln -sfn "$REPO/skill" ~/.agents/skills/logbook
fi
