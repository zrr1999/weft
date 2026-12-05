#!/bin/bash
# No Weft binary calls Foundation's back-deployed Date <= / >= (crash-date-compare-27-2-beta). Xcode 27.2's SDK makes a
# Date <= check for macOS 27.2 and call a new, weakly linked symbol; a 27.2 beta without it called address 0, and 0.1.59
# crashed opening the command bar.
#   1. A probe built like Weft that compares Dates with `<=` and `>=` is caught by scripts/check-weak-imports.sh,
#      on an SDK that back-deploys them (27.2 and later; an older SDK has nothing to catch).
#   2. The same comparisons written as WeftCore's isAtOrBefore/isAtOrAfter (through `<`) pass it.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
fail() { echo "Date operators: $*" >&2; exit 1; }
source scripts/swift-sdk-args.sh

probe() { # <name> <main.swift body>
  mkdir -p "$T/$1/Sources/Probe"
  cat > "$T/$1/Package.swift" <<'PKG'
// swift-tools-version:5.9
import PackageDescription
let package = Package(name: "Probe", platforms: [.macOS(.v14)], targets: [.executableTarget(name: "Probe")])
PKG
  printf 'import Foundation\nlet a = Date(), b = Date(timeIntervalSinceNow: Double(CommandLine.arguments.count))\n%s\n' "$2" \
    > "$T/$1/Sources/Probe/main.swift"
  (cd "$T/$1" && swift build -c release --scratch-path "$T/$1/build" "${SWIFT_SDK_ARGS[@]}" >"$T/$1.log" 2>&1) ||
    { tail -20 "$T/$1.log" >&2; fail "the $1 probe didn't build"; }
  echo "$(cd "$T/$1" && swift build -c release --scratch-path "$T/$1/build" "${SWIFT_SDK_ARGS[@]}" --show-bin-path)/Probe"
}

OPS="$(probe operators 'print(a <= b, a >= b)')"
SAFE="$(probe safe 'print(!(b < a), !(a < b))')"
[ "$("$OPS")" = "$("$SAFE")" ] || fail "the probes disagree: $("$OPS") vs $("$SAFE")"

"$ROOT/scripts/check-weak-imports.sh" "$SAFE" >/dev/null || fail "a probe comparing Dates through < failed the check"
SDK="$(xcrun --sdk macosx --show-sdk-version)"
if dyld_info -imports "$OPS" | grep -q 'DateV2leoiy'; then
  out="$("$ROOT/scripts/check-weak-imports.sh" "$OPS" 2>&1)" && fail "a probe calling Foundation's Date <= passed the check"
  grep -q 'Probe (Date <=) Probe (Date >=)' <<<"$out" || fail "the check didn't name both operators: $out"
  echo "Date operators: on SDK $SDK, a Date <= / >= is caught and comparing through < passes"
else
  echo "Date operators: SDK $SDK doesn't back-deploy Date <= / >=; comparing through < passes"
fi

# https://github.com/kageroumado/refrax-browser/issues/13
# Link both kinds of import against the same six exported names, even on SDKs that lack the classes.
# The linker only needs the symbols' addresses. The probes never invoke WebKit or launch.
classes=(WKTextExtractionContentEditableItem WKTextExtractionLinkItem WKTextExtractionSelectItem
         WKTextExtractionTextFormControlItem _WKTextExtractionConfiguration _WKTextExtractionInteraction)
for name in "${classes[@]}"; do
  printf 'int %s __asm__("_OBJC_CLASS_$_%s");\n' "$name" "$name" >>"$T/exports.c"
  printf 'extern int %s __asm__("_OBJC_CLASS_$_%s") OPTIONAL;\n' "$name" "$name" >>"$T/imports.c"
done
{
  echo 'int *volatile refs[] = {'
  printf '  &%s,\n' "${classes[@]}"
  echo '};'
  echo 'int main(void) { return refs[0] == 0; }'
} >>"$T/imports.c"
xcrun clang -mmacosx-version-min=14.0 -dynamiclib "$T/exports.c" -install_name @rpath/WebKit -o "$T/WebKit"
xcrun clang -mmacosx-version-min=14.0 -DOPTIONAL= "$T/imports.c" "$T/WebKit" -o "$T/strong-imports"
xcrun clang -mmacosx-version-min=14.0 '-DOPTIONAL=__attribute__((weak_import))' "$T/imports.c" "$T/WebKit" -o "$T/weak-imports"
if out="$(scripts/check-weak-imports.sh "$T/strong-imports" 2>&1)"; then
  echo "26.1 WebKit: strong imports passed" >&2
  exit 1
fi
for name in "${classes[@]}"; do
  grep -qF "_OBJC_CLASS_\$_$name)" <<<"$out" || { echo "26.1 WebKit: missing strong-import finding for $name" >&2; exit 1; }
done
scripts/check-weak-imports.sh "$T/weak-imports" >/dev/null
echo "26.1 WebKit: all six strong imports fail and the same weak imports pass"
