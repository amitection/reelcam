#!/bin/bash
# ./build.sh             builds ReelCam and puts it in ~/Applications
# ./build.sh test <video>   runs a video through the same code, no camera needed, and writes check/out.mov
# ./build.sh live <video>   drives the whole app (record, stop, quit, lost camera, full list) with a video in place of the camera
set -euo pipefail
cd "$(dirname "$0")"; 
if [ "${1:-}" = live ]; then T=$(mktemp -d); mkdir "$T/movies"; sed 's/^@main enum Start/enum Start/' ReelCam.swift > "$T/R.swift"; cp Window.swift Backdrop.swift Prompter.swift Voice.swift Phone.swift "$T/"; cp LiveTest.swift "$T/main.swift"; cp art/mark.png "$T/"; cd "$T"
  swiftc -O -j8 -swift-version 5 -target arm64-apple-macos15.0 R.swift Window.swift Backdrop.swift Prompter.swift Voice.swift Phone.swift main.swift -o live 2>/dev/null; R=0; for k in cable script; do mkdir -p $k/movies; cp live $k/$k; cp mark.png $k/; done   # three parts at the same time: the iPhone by cable, the teleprompter, and everything else
  (cd cable; ./cable "${@:2}" >out.txt 2>&1) & P=$!; (cd script; ./script "$2" >out.txt 2>&1) & Q=$!; ./live "$2" || R=1; wait $Q || R=1; touch cable/alone; wait $P || R=1; cat script/out.txt cable/out.txt; echo "Window pictures: $T"; exit $R; fi
A=build/ReelCam.app/Contents; mkdir -p "$A/MacOS" check
swiftc -O -j8 -swift-version 5 -parse-as-library -target arm64-apple-macos15.0 ReelCam.swift Backdrop.swift Prompter.swift Voice.swift Phone.swift Window.swift -o "$A/MacOS/ReelCam"
if [ "${1:-}" = test ]; then "$A/MacOS/ReelCam" --check "$2" check/out.mov "${@:3}"; exit; fi
mkdir -p "$A/Resources" build/i.iconset; cp art/mark.png LICENSE NOTICE "$A/Resources/"
for z in 16 32 128 256 512; do sips -z $z $z art/icon.png --out build/i.iconset/icon_${z}x$z.png >/dev/null; sips -z $((z*2)) $((z*2)) art/icon.png --out build/i.iconset/icon_${z}x$z@2x.png >/dev/null; done
iconutil -c icns build/i.iconset -o "$A/Resources/AppIcon.icns"; rm -r build/i.iconset
cat > "$A/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.reelcam</string><key>CFBundleName</key><string>ReelCam</string><key>CFBundleExecutable</key><string>ReelCam</string><key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.9.1</string><key>CFBundleVersion</key><string>1.9.1</string><key>NSHumanReadableCopyright</key><string>© 2026 Amit Prasad. Apache License 2.0.</string><key>CFBundleIconFile</key><string>AppIcon</string><key>LSMinimumSystemVersion</key><string>15.0</string><key>NSHighResolutionCapable</key><true/>
<key>NSCameraUseContinuityCameraDeviceType</key><true/><key>NSCameraReactionEffectGesturesEnabledDefault</key><false/>
<key>NSCameraUsageDescription</key><string>ReelCam shows and records your camera. Nothing leaves your Mac.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>ReelCam listens for the words of your script, so the teleprompter can follow you. This happens on your Mac and nothing is sent anywhere.</string>
<key>NSMicrophoneUsageDescription</key><string>ReelCam records your voice with the video. Nothing leaves your Mac.</string>
</dict></plist>
P
codesign --force --sign - build/ReelCam.app
while pgrep -f "$HOME/Applications/ReelCam.app/" >/dev/null; do echo "ReelCam is open: waiting until you quit it"; sleep 1; done   # it may be recording
mkdir -p ~/Applications; rm -rf ~/Applications/ReelCam.app; mv build/ReelCam.app ~/Applications/; echo "Installed ~/Applications/ReelCam.app"
