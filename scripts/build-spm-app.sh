#!/bin/bash
# Local (Teon) addition: build QuotaBar.app with SwiftPM and the Command Line Tools only —
# no Xcode, no Tuist. Usage: scripts/build-spm-app.sh [--install|--build-only]
#
#   1. Build AyBar and recompile the generated SwiftPM resource accessors for an app bundle.
#   2. assemble build/QuotaBar.app by hand: binary, SwiftPM resource bundles, the app's
#      resources (flat, as Tuist copies them), the asset catalog flattened to PNG/SVG
#      files (no actool without Xcode), AppIcon.icns via iconutil, Info.plist
#   3. ad-hoc sign (codesign -s -) with Sources/App/entitlements.plist
#   --install: verify the staged copy and keep the previous installation in build/.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export AYBAR_NO_AWS="${AYBAR_NO_AWS:-1}"
BUNDLE_ID="com.teon.quotabar"
MODE="${1:-}"
case "$MODE" in
    ""|--install|--build-only) ;;
    *) echo "Usage: $0 [--install|--build-only]" >&2; exit 2 ;;
esac

echo "==> PreviewsMacros stand-in (Xcode's #Preview plugin is missing from the CLT)"
swift build -c release --package-path scripts/previews-stub
PREVIEWS="$ROOT/scripts/previews-stub/.build/release/PreviewsMacros"
SWIFT_FLAGS=(-c release -Xswiftc -load-plugin-executable -Xswiftc "$PREVIEWS#PreviewsMacros"
    -Xswiftc -file-prefix-map -Xswiftc "$ROOT=."
    # SwiftTerm's `#if canImport(Subprocess)` sees our Subprocess module but not its C shim.
    -Xswiftc -Xcc -Xswiftc -fmodule-map-file="$ROOT/.build/checkouts/swift-subprocess/Sources/_SubprocessCShims/include/module.modulemap"
    -Xswiftc -Xcc -Xswiftc -I"$ROOT/.build/checkouts/swift-subprocess/Sources/_SubprocessCShims/include")

echo "==> swift build -c release --product AyBar"
swift build "${SWIFT_FLAGS[@]}" --product AyBar
BIN="$(swift build "${SWIFT_FLAGS[@]}" --show-bin-path)"

echo "==> SwiftPM resource bundle accessors"
# SwiftPM generates these during build planning. Patch them on every invocation
# so a fresh plan or checkout gets the same app-relative lookup.
python3 - "$BIN" <<'PY'
from pathlib import Path
import re
import sys

release_dir = Path(sys.argv[1])
accessors = sorted(release_dir.glob("*.build/DerivedSources/resource_bundle_accessor.swift"))
if not accessors:
    sys.exit(f"No SwiftPM resource accessors in {release_dir}")

for accessor in accessors:
    original = accessor.read_text()
    declaration = re.search(r"static (?:nonisolated )?let module: Bundle", original)
    resource = re.search(r'appendingPathComponent\("([\w.-]+\.bundle)"\)', original)
    if not declaration or not resource:
        sys.exit(f"Unrecognized SwiftPM resource accessor: {accessor}")
    name = resource[1]
    portable = f'''import Foundation

extension Foundation.Bundle {{
    {declaration[0]} = {{
        guard let resourceURL = Bundle.main.resourceURL,
              let bundle = Bundle(url: resourceURL.appendingPathComponent("{name}")) else {{
            Swift.fatalError("could not load resource bundle: {name}")
        }}
        return bundle
    }}()
}}
'''
    if original != portable:
        accessor.write_text(portable)
PY

# SwiftPM 6.3 regenerates the accessors right before compiling them, so patch
# them again inside a swiftc wrapper at compile time.
SWIFT_EXEC="$ROOT/scripts/resource-accessor-swiftc.sh" swift build "${SWIFT_FLAGS[@]}" --product AyBar

# If SwiftPM replans during the second pass, catch a regenerated accessor or
# a stale executable before either can reach a signed distribution.
python3 - "$BIN" <<'PY'
from pathlib import Path
import sys

release_dir = Path(sys.argv[1])
for accessor in release_dir.glob("*.build/DerivedSources/resource_bundle_accessor.swift"):
    source = accessor.read_text()
    if "Bundle.main.resourceURL" not in source or "let buildPath" in source:
        print(f"note: SwiftPM rewrote resource accessor source after the build: {accessor}")

binary = (release_dir / "AyBar").read_bytes()
# The runner's SwiftPM rewrites the generated accessor sources after compiling
# them, so judge the linked binary rather than the leftover source files.
# The unpatched accessor's own message ("could not load resource bundle: from ...")
# contains the same prefix, so only its absence proves the patched lookup was linked.
if b"could not load resource bundle: from" in binary:
    sys.exit("AyBar linked an unpatched SwiftPM resource accessor")
for bundle in release_dir.glob("*.bundle"):
    if str(bundle.resolve()).encode() in binary:
        sys.exit(f"AyBar still embeds a SwiftPM build path for {bundle.name}")
PY
[ "$MODE" = "--build-only" ] && exit 0

mkdir -p "$ROOT/build"
STAGING="$(mktemp -d "$ROOT/build/.spm-app.XXXXXX")"
INSTALL_STAGING=""
cleanup() {
    rm -rf "$STAGING"
    if [ -n "$INSTALL_STAGING" ]; then rm -rf "$INSTALL_STAGING"; fi
}
trap cleanup EXIT

OUT="$STAGING/QuotaBar.app"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
RES="$OUT/Contents/Resources"

echo "==> binary + resource bundles"
cp "$BIN/AyBar" "$OUT/Contents/MacOS/QuotaBar"
# The swiftc wrapper lives in scripts/, so the linker records
# <repo>/lib/swift-6.2/macosx as a toolchain rpath. Point it back at the real toolchain.
REAL_SWIFTC="$(xcrun --find swiftc)"
TOOLCHAIN_SWIFT_LIB="$(cd "$(dirname "$REAL_SWIFTC")/.." && pwd)/lib/swift-6.2/macosx"
if otool -l "$OUT/Contents/MacOS/QuotaBar" | grep -q "path $ROOT/lib/swift-"; then
    install_name_tool -rpath "$ROOT/lib/swift-6.2/macosx" "$TOOLCHAIN_SWIFT_LIB" "$OUT/Contents/MacOS/QuotaBar"
fi
# Remove linker debug paths before distribution.
strip -S "$OUT/Contents/MacOS/QuotaBar"
# Swift's prefix map excludes #filePath literals. Mockable retains a few as
# diagnostic strings even in release. Keep their byte lengths and offsets.
python3 - "$OUT/Contents/MacOS/QuotaBar" "$ROOT" <<'PYTHON'
from pathlib import Path
import sys

binary = Path(sys.argv[1])
root = sys.argv[2].encode()
original = binary.read_bytes()
contents = original
relative_root = b"." + b"/" * (len(root) - 1)
diagnostics = (
    b"Mocker/Mocker.swift",
    b"Models/Parameter+Match.swift",
    b"Models/Parameter.swift",
)
for name in diagnostics:
    suffix = b"/.build/checkouts/Mockable/Sources/Mockable/" + name + b"\0"
    contents = contents.replace(root + suffix, relative_root + suffix)
if root in contents:
    sys.exit("QuotaBar still embeds a local source path")
if contents != original:
    binary.write_bytes(contents)
PYTHON
for b in "$BIN"/*.bundle; do
    [ -e "$b" ] || continue
    ditto "$b" "$RES/$(basename "$b")"
done

echo "==> app resources (flat)"
find Sources/App/Resources -type f ! -path "*/Assets.xcassets/*" ! -name ".DS_Store" -print0 |
    while IFS= read -r -d '' f; do
        if [ "$(basename "$f")" = "LICENSE" ]; then
            cp "$f" "$RES/LICENSE-$(basename "$(dirname "$f")")"
        else
            cp "$f" "$RES/"
        fi
    done
cp LICENSE "$RES/LICENSE"

echo "==> asset catalog -> loose images"
python3 - "$ROOT/Sources/App/Resources/Assets.xcassets" "$RES" <<'PY'
import json, os, shutil, sys
src, dst = sys.argv[1], sys.argv[2]
for entry in sorted(os.listdir(src)):
    if not entry.endswith(".imageset"):
        continue
    name = entry[:-len(".imageset")]
    folder = os.path.join(src, entry)
    images = json.load(open(os.path.join(folder, "Contents.json"))).get("images", [])
    for image in images:
        fn = image.get("filename")
        if not fn:
            continue
        ext = os.path.splitext(fn)[1]
        scale = image.get("scale", "1x")
        if ext == ".svg" or scale == "1x" or "scale" not in image:
            out = f"{name}{ext}"
        elif scale == "2x":
            out = f"{name}@2x{ext}"
        else:
            continue  # NSImage(named:) on the Mac uses 1x/2x
        shutil.copy(os.path.join(folder, fn), os.path.join(dst, out))
PY

echo "==> AppIcon.icns"
ICONSET="$STAGING/AppIcon.iconset"
mkdir -p "$ICONSET"
cp Sources/App/Resources/Assets.xcassets/AppIcon.appiconset/icon_*.png "$ICONSET/"
iconutil -c icns "$ICONSET" -o "$RES/AppIcon.icns"

echo "==> Info.plist"
sed -e "s/\$(PRODUCT_BUNDLE_IDENTIFIER)/$BUNDLE_ID/g" -e "s/\$(EXECUTABLE_NAME)/QuotaBar/g" Sources/App/Info.plist > "$OUT/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(git rev-list --count HEAD 2>/dev/null || echo 1)" "$OUT/Contents/Info.plist"
plutil -lint "$OUT/Contents/Info.plist"
printf 'APPL????' > "$OUT/Contents/PkgInfo"

echo "==> codesign (ad-hoc)"
codesign --force --deep --options runtime --timestamp=none \
    --entitlements Sources/App/entitlements.plist -s - "$OUT"
codesign --verify --deep --strict --verbose=2 "$OUT"

BUILT_APP="$ROOT/build/QuotaBar.app"
if [ -e "$BUILT_APP" ]; then mv "$BUILT_APP" "$STAGING/previous-build.app"; fi
if ! mv "$OUT" "$BUILT_APP"; then
    if [ -e "$STAGING/previous-build.app" ]; then mv "$STAGING/previous-build.app" "$BUILT_APP"; fi
    exit 1
fi

if [ "$MODE" = "--install" ]; then
    echo "==> install to /Applications"
    INSTALL_APP="/Applications/QuotaBar.app"
    INSTALL_STAGING="$(mktemp -d /Applications/.aybar-install.XXXXXX)"
    ditto "$BUILT_APP" "$INSTALL_STAGING/QuotaBar.app"
    codesign --verify --deep --strict --verbose=2 "$INSTALL_STAGING/QuotaBar.app"
    BACKUP=""
    if [ -e "$INSTALL_APP" ]; then
        BACKUP="$(mktemp -d "$ROOT/build/previous-install.XXXXXX")/QuotaBar.app"
        mv "$INSTALL_APP" "$BACKUP"
    fi
    if ! mv "$INSTALL_STAGING/QuotaBar.app" "$INSTALL_APP"; then
        if [ -n "$BACKUP" ]; then mv "$BACKUP" "$INSTALL_APP"; fi
        exit 1
    fi
    codesign --verify --deep --strict --verbose=2 "$INSTALL_APP"
fi
echo "==> done: $BUILT_APP"
