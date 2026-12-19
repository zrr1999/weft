#!/bin/bash
# Exercise packaging with the versioned framework layout used by Chromium.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/engine-framework.sh
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
# A Cra binary still launches Cra processes even if its display name is rewritten.
mkdir "$T/Cra Framework.framework"
if engine_framework "$T" >/dev/null; then
  echo "An old Cra framework must not supply Weft's helpers" >&2
  exit 1
fi
fw="$T/Weft Framework.framework"
mkdir -p "$fw/Versions/159/"{Helpers,Libraries,Resources}
ln -s 159 "$fw/Versions/Current"
test "$(engine_framework "$T")" = "Weft Framework"
for dir in Helpers Libraries Resources; do
  ln -s "Versions/Current/$dir" "$fw/$dir"
done
for lib in libvk_swiftshader.dylib vk_swiftshader_icd.json libvulkan.dylib libaperitif.dylib; do
  echo "$lib" > "$fw/Libraries/$lib"
done

for role in "" " (Renderer)" " (GPU)" " (Alerts)" " (Aperitif)" " (Aperitif Renderer)" " (Aperitif GPU)" " (Aperitif Alerts)"; do
  name="Weft Helper$role"
  contents="$fw/Helpers/$name.app/Contents"
  mkdir -p "$contents"/{MacOS,Resources}
  echo "$name" > "$contents/MacOS/$name"
  chmod +x "$contents/MacOS/$name"
  printf '<plist version="1.0"><dict><key>CFBundleName</key><string>Weft</string><key>CFBundleDisplayName</key><string>Weft</string></dict></plist>' > "$contents/Info.plist"
  if [[ $role == *Alerts* ]]; then echo upstream > "$contents/Resources/app.icns"; fi
done

mkdir -p "$T/staged/Contents/Resources"
echo weft > "$T/staged/Contents/Resources/AppIcon.icns"
embed_engine_framework "$fw" "$T/staged/Contents"
sync_app_bundle "$T/staged" "$T/final"
copy="$T/final/Contents/Frameworks/Weft Framework.framework"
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
