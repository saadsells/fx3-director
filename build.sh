#!/bin/zsh
# Builds "FX3 Director.app" in this folder. Run: bash build.sh
set -e
cd "${0:A:h}"
swift build -c release
APP="FX3 Director.app"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/FX3Director "$APP/Contents/MacOS/FX3Director"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>FX3Director</string>
<key>CFBundleIdentifier</key><string>com.saadsells.fx3director</string>
<key>CFBundleName</key><string>FX3 Director</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSCameraUsageDescription</key><string>Shows the picture from your FX3 so the director can see the shot.</string>
<key>NSMicrophoneUsageDescription</key><string>Lets you talk to the director. Your voice is turned into text on this Mac and the sound is never saved.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Turns what you say to the director into text, on this Mac.</string>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign --force -s - "$APP"
echo "Built $APP"
