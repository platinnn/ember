#!/bin/zsh
# Builds Ember.app next to this script. Needs only Apple's free Command Line Tools.
set -e
cd "${0:A:h}"
if ! xcode-select -p >/dev/null 2>&1; then
  echo "Ember needs Apple's Command Line Tools. Run this, then try again:  xcode-select --install"; exit 1
fi
SDK=$(xcrun --sdk macosx --show-sdk-path)
TARGET=$(uname -m)-apple-macos13.0
A=Ember.app/Contents
mkdir -p $A/MacOS $A/Resources
cp Support/approvals Support/limits $A/Resources/
rm -rf $A/Resources/claude; ditto claude $A/Resources/claude; rm -rf $A/Resources/claude/**/types(N)
cat > $A/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.ember.touchbar</string>
<key>CFBundleName</key><string>Ember</string>
<key>CFBundleExecutable</key><string>Ember</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>NSCalendarsUsageDescription</key><string>Ember shows a countdown to your next event on the Touch Bar. Nothing leaves this Mac.</string>
<key>NSCalendarsFullAccessUsageDescription</key><string>Ember shows a countdown to your next event on the Touch Bar. Nothing leaves this Mac.</string>
</dict></plist>
P
swiftc -O -swift-version 5 -sdk $SDK -target $TARGET -import-objc-header Sources/Private.h Sources/*.swift -o $A/MacOS/Ember &
E=$!
swiftc -O -swift-version 5 -sdk $SDK -target $TARGET Ask/main.swift -o $A/MacOS/EmberAsk
wait $E
# The hardened runtime keeps other programs from loading code into Ember to borrow its permissions.
codesign --force --sign - --options runtime $A/MacOS/EmberAsk
codesign --force --sign - --options runtime --entitlements Support/Ember.entitlements Ember.app
echo "Built $PWD/Ember.app"
