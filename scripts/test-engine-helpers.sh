#!/bin/bash
# Exercise packaging with the versioned framework layout used by Chromium.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/engine-framework.sh
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
fw="$T/Cra Framework.framework"
mkdir -p "$fw/Versions/159/"{Helpers,Libraries,Resources}
ln -s 159 "$fw/Versions/Current"
for dir in Helpers Libraries Resources; do
  ln -s "Versions/Current/$dir" "$fw/$dir"
done
for lib in libvk_swiftshader.dylib vk_swiftshader_icd.json libvulkan.dylib libaperitif.dylib; do
  echo "$lib" > "$fw/Libraries/$lib"
done

for role in "" " (Renderer)" " (GPU)" " (Alerts)" " (Aperitif)" " (Aperitif Renderer)" " (Aperitif GPU)" " (Aperitif Alerts)"; do
  name="Cra Helper$role"
  contents="$fw/Helpers/$name.app/Contents"
  mkdir -p "$contents"/{MacOS,Resources}
  echo "$name" > "$contents/MacOS/$name"
  chmod +x "$contents/MacOS/$name"
  printf '<plist version="1.0"><dict><key>CFBundleName</key><string>Cra</string><key>CFBundleDisplayName</key><string>Cra</string></dict></plist>' > "$contents/Info.plist"
  if [[ $role == *Alerts* ]]; then echo upstream > "$contents/Resources/app.icns"; fi
done

mkdir -p "$T/staged/Contents/Resources"
echo weft > "$T/staged/Contents/Resources/AppIcon.icns"
embed_engine_framework "$fw" "$T/staged/Contents"
sync_app_bundle "$T/staged" "$T/final"
copy="$T/final/Contents/Frameworks/Cra Framework.framework"
diff -r "$fw/Libraries/" "$copy/Libraries/"
for helper in "$fw"/Helpers/*.app; do
  name="$(basename "$helper" .app)"
  dest="$copy/Helpers/$name.app/Contents"
  test -x "$dest/MacOS/$name"
  if [[ $name == *Alerts* ]]; then
    test "$(cat "$helper/Contents/Resources/app.icns")" = upstream
    test "$dest/Resources/app.icns" -ef "$T/final/Contents/Resources/AppIcon.icns"
  fi
done
