#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="桌词.app"
mkdir -p .build/cache "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc -target "$(uname -m)-apple-macos13.0" -module-cache-path .build/cache Sources/*.swift -o .build/DeskWords
cp .build/DeskWords "$app/Contents/MacOS/.DeskWords.new"
mv -f "$app/Contents/MacOS/.DeskWords.new" "$app/Contents/MacOS/DeskWords"
cp Resources/Info.plist "$app/Contents/"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
cp Resources/IELTS/{ielts.json,LICENSE-ECDICT.txt} "$app/Contents/Resources/"
codesign --force --sign - "$app"
