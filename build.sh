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

# the screen saver: the same scene, without the wallpaper app's windows and menus
SAVER="build/Aquarium.saver"
mkdir -p "$SAVER/Contents/MacOS"
swiftc -O -module-name AquariumSaver -emit-library -o "$SAVER/Contents/MacOS/AquariumSaver" \
    Sources/Math.swift Sources/Mesh.swift Sources/FishModel.swift Sources/Reef.swift Sources/Shaders.swift \
    Sources/Renderer.swift Sources/World.swift Sources/Critters.swift Sources/Canvas.swift Sources/Aquarium.swift \
    Saver/Saver.swift -framework ScreenSaver
cp Saver/Info.plist "$SAVER/Contents/Info.plist"
codesign -s - --force "$SAVER" >/dev/null 2>&1 || true
echo "$SAVER"
