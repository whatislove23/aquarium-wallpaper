#!/bin/sh
# Build "Aquarium Wallpaper.app" into ./build (needs only the Xcode command line tools).
set -e
cd "$(dirname "$0")"
APP="build/Aquarium Wallpaper.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -o "$APP/Contents/MacOS/AquariumWallpaper.new" Sources/*.swift
mv "$APP/Contents/MacOS/AquariumWallpaper.new" "$APP/Contents/MacOS/AquariumWallpaper"
cp Resources/Info.plist "$APP/Contents/Info.plist"
codesign -s - --force "$APP" >/dev/null 2>&1 || true
echo "$APP"
