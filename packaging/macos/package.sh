#!/usr/bin/env bash
# Builds dist/uncharted-macos/, dist/Uncharted Collection.app and dist/uncharted-macos-<git describe>.zip
# (the app and README-macOS.txt) from the existing build (run build.sh first; this script builds only the app's
# launcher). The package needs no Vulkan SDK, no $BB_DEPS and no Homebrew on the machine that runs it.
# The app icon needs Pillow: if python3 has none, it is installed from PyPI into out/icon-venv.
#
# The app:
#   Contents/Info.plist
#   Contents/MacOS/uncharted-launcher     launcher.m (arm64 + x86_64)
#   Contents/Resources/AppIcon.icns       drawn by packaging/windows/make_uncharted_icon.py
#   Contents/Resources/uncharted-macos/   the folder package below, without the README
# The app writes to ~/Library/Application Support/Uncharted Collection, never into itself.
#
# Layout of the folder package:
#   run.sh               the repository's run.sh; it sees bin/MoltenVK_icd.json and uses bin/
#   README-macOS.txt
#   bin/                 bb-probe, libbbgpu.dylib, every other non-system dylib (flat, found through
#                        @loader_path), libMoltenVK.dylib, the Vulkan loader, MoltenVK_icd.json
#   scripts/             the game preparation scripts run.sh calls (system python3)
#   licenses/
# Run as a folder, run.sh adds out/ (prepared game files), user/ (saves, log) and the .ini files.
set -euo pipefail
cd -- "$(dirname -- "$0")/../.."
root=$PWD

die() { echo "ERROR: $*" >&2; exit 1; }
[[ $(uname -s) == Darwin ]] || die 'macOS only.'
VULKAN_SDK=${VULKAN_SDK:-$HOME/VulkanSDK/1.4.363.0/macOS}
BB_DEPS=${BB_DEPS:-$HOME/.local/uncharted-x86_64-v2}
[[ -x out/bb-probe && -f out/gpu/libbbgpu.dylib ]] ||
    die 'out/bb-probe or out/gpu/libbbgpu.dylib is missing. Build first: bash build.sh'
[[ -f $VULKAN_SDK/lib/libMoltenVK.dylib && -f $VULKAN_SDK/lib/libvulkan.1.dylib ]] ||
    die "MoltenVK or the Vulkan loader not found in $VULKAN_SDK/lib (set VULKAN_SDK)"
[[ -d $BB_DEPS/lib && -d $BB_DEPS/src ]] || die "libraries or their sources not found in $BB_DEPS (set BB_DEPS)"

# Assembled in a fresh folder, so the zip never holds saves or prepared game files.
stage=dist/.stage-macos
dest=$stage/uncharted-macos
rm -rf -- "$stage"
mkdir -p "$dest/bin" "$dest/scripts" "$dest/licenses"
bin=$dest/bin

# ---- libraries ------------------------------------------------------------------------------

# The libraries a Mach-O file references (all architectures; its own install name included).
refs() { otool -arch all -L "$1" | awk '/^\t/ { sub(/ \(compatibility.*$/, ""); sub(/^\t/, ""); print }' | sort -u; }
rpaths() { otool -arch all -l "$1" | awk '/cmd LC_RPATH/ { getline; getline; sub(/^ *path /, ""); sub(/ \(offset [0-9]+\)$/, ""); print }' | sort -u; }
is_system() { case $1 in /usr/lib/*|/System/*) return 0 ;; *) return 1 ;; esac; }

# add <source file> <name in bin/>: copies a library (following symlinks) once.
add() {
    [[ -f $bin/$2 ]] && return 0
    [[ -f $1 ]] || die "library not found: $1"
    cp -L "$1" "$bin/$2"
    chmod u+w "$bin/$2"
}

add out/bb-probe bb-probe
add out/gpu/libbbgpu.dylib libbbgpu.dylib
# Opened with dlopen, so no `otool -L` entry leads to them: the Vulkan loader (vulkan-hpp's
# DynamicLoader and SDL3 try libvulkan.dylib / libvulkan.1.dylib) and MoltenVK (named by the ICD json).
# SDL3's other dlopen names (EGL/GLES, Steam) are not used. RenderDoc is a debugging tool, not bundled.
add "$VULKAN_SDK/lib/libvulkan.1.dylib" libvulkan.1.dylib
add "$VULKAN_SDK/lib/libMoltenVK.dylib" libMoltenVK.dylib

# Walk the references until nothing new appears.
added=1
while [[ $added == 1 ]]; do
    added=0
    for file in "$bin"/*; do
        while IFS= read -r ref; do
            is_system "$ref" && continue
            name=${ref##*/}
            [[ -f $bin/$name ]] && continue
            case $ref in
                /*) source=$ref ;;
                @*) source=
                    for dir in out/gpu "$BB_DEPS/lib" "$VULKAN_SDK/lib"; do
                        [[ -f $dir/$name ]] && { source=$dir/$name; break; }
                    done
                    [[ -n $source ]] || die "cannot resolve $ref (needed by ${file##*/})" ;;
                *) die "unexpected library reference $ref in ${file##*/}" ;;
            esac
            add "$source" "$name"
            added=1
        done < <(refs "$file")
    done
done

# Rewrite install names and rpaths, drop the debug map (it names object files) and local symbols, sign ad hoc.
# Only the packaged copies are touched; out/ keeps its symbols.
for file in "$bin"/*; do
    name=${file##*/}
    strip -S -x "$file" 2>/dev/null || die "strip failed on $name"
    args=()
    [[ $name == *.dylib ]] && args+=(-id "@loader_path/$name")
    while IFS= read -r ref; do
        is_system "$ref" && continue
        args+=(-change "$ref" "@loader_path/${ref##*/}")
    done < <(refs "$file")
    while IFS= read -r path; do
        [[ -n $path ]] && args+=(-delete_rpath "$path")
    done < <(rpaths "$file")
    # For dlopen by bare name.
    [[ $name == bb-probe || $name == libbbgpu.dylib ]] && args+=(-add_rpath @loader_path)
    if [[ ${#args[@]} -gt 0 ]]; then
        # install_name_tool warns that the signature becomes invalid; codesign replaces it below.
        install_name_tool "${args[@]}" "$file" 2> >(grep -v 'invalidate the code signature' >&2)
    fi
    codesign --force --sign - "$file" 2> >(grep -v 'replacing existing signature' >&2)
done
ln -s libvulkan.1.dylib "$bin/libvulkan.dylib"

# library_path is relative to the json's folder.
sed 's|"library_path": *"[^"]*"|"library_path": "./libMoltenVK.dylib"|' \
    "$VULKAN_SDK/share/vulkan/icd.d/MoltenVK_icd.json" > "$bin/MoltenVK_icd.json"
grep -q '"library_path": "./libMoltenVK.dylib"' "$bin/MoltenVK_icd.json" || die 'could not write the MoltenVK ICD json'

# Only system libraries may be referenced by absolute path.
bad=0
for file in "$bin"/*; do
    [[ -L $file || $file == *.json ]] && continue
    while IFS= read -r ref; do
        is_system "$ref" && continue
        if [[ $ref != @loader_path/* || ! -f $bin/${ref#@loader_path/} ]]; then
            echo "BAD REFERENCE: ${file##*/}: $ref" >&2; bad=1
        fi
    done < <(refs "$file")
    while IFS= read -r path; do
        [[ -z $path || $path == @loader_path ]] && continue
        echo "BAD RPATH: ${file##*/}: $path" >&2; bad=1
    done < <(rpaths "$file")
    codesign -v "$file" || { echo "BAD SIGNATURE: ${file##*/}" >&2; bad=1; }
    lipo "$file" -verify_arch x86_64 || { echo "NOT x86_64: ${file##*/}" >&2; bad=1; }
done
[[ $bad == 0 ]] || die 'the package is not self-contained (see above)'

# ---- files ----------------------------------------------------------------------------------

cp run.sh "$dest/"
chmod +x "$dest/run.sh"
cp scripts/prepare.py scripts/link_modules.py scripts/link_libc.py scripts/content_profile.py "$dest/scripts/"

# "-dirty": tracked files differ. Submodules are ignored (build.sh patches fsr-vulkan's working tree).
version=$(git describe --always)
git diff --quiet --ignore-submodules HEAD || version+=-dirty
cp packaging/macos/README-macOS.txt "$dest/"
printf '\nBuild: %s\n' "$version" >> "$dest/README-macOS.txt"

# license <source file> <name in licenses/>; a missing one stops the script.
license() { [[ -f $1 ]] || die "license file not found: $1"; cp "$1" "$dest/licenses/$2"; }
src=$BB_DEPS/src
license LICENSE                                      uncharted_pc-LICENSE.txt
license "$src/SDL3/LICENSE.txt"                      SDL3-LICENSE.txt
license "$src/ffmpeg/LICENSE.md"                     FFmpeg-LICENSE.md
license "$src/ffmpeg/COPYING.LGPLv2.1"               FFmpeg-COPYING.LGPLv2.1.txt
license "$src/openssl/LICENSE.txt"                   OpenSSL-LICENSE.txt
license "$src/zydis/LICENSE"                         Zydis-LICENSE.txt
license "$src/zydis/dependencies/zycore/LICENSE"     Zycore-LICENSE.txt
# Linked statically or compiled in from headers.
license "$src/fmt/LICENSE.rst"                       fmt-LICENSE.txt
license "$src/xxhash/LICENSE"                        xxHash-LICENSE.txt
license "$src/miniupnp/miniupnpc/LICENSE"            miniupnpc-LICENSE.txt
license "$src/protobuf/LICENSE"                      protobuf-LICENSE.txt
license "$src/epoll-shim/LICENSE"                    epoll-shim-LICENSE.txt
license "$src/boost/LICENSE_1_0.txt"                 Boost-LICENSE.txt
license "$src/robin-map/LICENSE"                     robin-map-LICENSE.txt
license "$src/vma/LICENSE.txt"                       VulkanMemoryAllocator-LICENSE.txt
license third_party/LibAtrac9/LICENSE                LibAtrac9-LICENSE.txt
license third_party/Vulkan-Headers/LICENSE.md        Vulkan-Headers-LICENSE.md
license gpu/third_party/fsr-vulkan/LICENSE.txt       fsr-vulkan-LICENSE.txt
license gpu/third_party/imgui/LICENSE.txt            imgui-LICENSE.txt
license gpu/third_party/sirit/LICENSE.txt            sirit-LICENSE.txt
license gpu/third_party/half/LICENSE.txt             half-LICENSE.txt
license gpu/third_party/magic_enum/LICENSE           magic_enum-LICENSE.txt
license gpu/third_party/miniz/LICENSE                miniz-LICENSE.txt
license gpu/third_party/httplib/LICENSE              cpp-httplib-LICENSE.txt
license gpu/third_party/xbyak/COPYRIGHT              xbyak-COPYRIGHT.txt
license gpu/third_party/fonts/LICENSE-DejaVu.txt     DejaVu-fonts-LICENSE.txt
license packaging/windows/licenses/nlohmann-json-LICENSE.txt        nlohmann-json-LICENSE.txt
license packaging/windows/licenses/kenney-input-prompts-LICENSE.txt kenney-input-prompts-LICENSE.txt
# The SDK ships no per-component license files; both projects are Apache 2.0.
apache() {
    { printf '%s\n%s\nFrom the LunarG Vulkan SDK, unmodified except for install names and the signature.\n\n' "$1" "$2"
      cat packaging/macos/Apache-2.0.txt; } > "$dest/licenses/$3"
}
apache 'MoltenVK (https://github.com/KhronosGroup/MoltenVK)' \
    'Copyright (c) 2015-2026 The Brenwill Workshop Ltd.' MoltenVK-LICENSE.txt
apache 'Vulkan-Loader (https://github.com/KhronosGroup/Vulkan-Loader)' \
    'Copyright (c) 2014-2026 The Khronos Group Inc., Valve Corporation, LunarG Inc.' Vulkan-Loader-LICENSE.txt

# ---- app --------------------------------------------------------------------------------------

app=$stage/release/'Uncharted Collection.app'
contents=$app/Contents
mkdir -p "$contents/MacOS" "$contents/Resources/uncharted-macos"
payload=$contents/Resources/uncharted-macos
for item in run.sh bin scripts licenses; do cp -R "$dest/$item" "$payload/$item"; done
cp "$dest/README-macOS.txt" "$stage/release/"

# Min 12.0, not 15.4, so that the launcher's own version message can show where macOS lets it start.
launcher=$contents/MacOS/uncharted-launcher
clang -arch arm64 -arch x86_64 -mmacosx-version-min=12.0 -fobjc-arc -O2 -Wall -Wextra -Werror \
    -framework Cocoa packaging/macos/launcher.m -o "$launcher"
strip -S -x "$launcher"

# Icon: the 1024 px drawing of the Windows launcher's script (original artwork).
icon_python=python3
if ! python3 -c 'import PIL' 2>/dev/null; then
    icon_python=out/icon-venv/bin/python3
    if ! "$icon_python" -c 'import PIL' 2>/dev/null; then
        python3 -m venv out/icon-venv
        out/icon-venv/bin/pip install --quiet --disable-pip-version-check pillow
    fi
fi
iconset=$stage/AppIcon.iconset
mkdir -p "$iconset"
PYTHONDONTWRITEBYTECODE=1 "$icon_python" - packaging/windows/make_uncharted_icon.py "$stage" <<'PY'
import runpy, sys
script, stage = sys.argv[1], sys.argv[2]
sys.argv = [script, stage + '/icon.ico', stage + '/icon-128.png']
runpy.run_path(script)['big'].save(stage + '/icon-1024.png')
PY
for size in 16 32 128 256 512; do
    sips -z $size $size "$stage/icon-1024.png" --out "$iconset/icon_${size}x$size.png" >/dev/null
    sips -z $((size * 2)) $((size * 2)) "$stage/icon-1024.png" --out "$iconset/icon_${size}x$size@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$contents/Resources/AppIcon.icns"

# No LSEnvironment (run.sh exports ROSETTA_ADVERTISE_AVX itself) and no LSArchitecturePriority (the launcher
# runs natively; bb-probe is x86_64 only, so macOS starts it under Rosetta by itself).
cat > "$contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleExecutable</key><string>uncharted-launcher</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIdentifier</key><string>io.github.akserg.uncharted-macos</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>Uncharted Collection</string>
    <key>CFBundleDisplayName</key><string>Uncharted Collection</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>CFBundleVersion</key><string>$(git rev-list --count HEAD)</string>
    <key>LSMinimumSystemVersion</key><string>15.4</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.games</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST
plutil -lint -s "$contents/Info.plist"

# Ad hoc, inside out: the libraries and bb-probe were signed above, signing the app seals them. No hardened
# runtime and so no entitlements: neither means anything without a Developer ID and notarization.
codesign --force --sign - "$app" 2> >(grep -v 'replacing existing signature' >&2)
codesign --verify --deep --strict "$app" || die 'the app signature does not verify'
for arch in arm64 x86_64; do lipo "$launcher" -verify_arch $arch || die "the launcher lacks $arch"; done

# ---- leak check -------------------------------------------------------------------------------

# Nothing in the package may name the build machine: no /Users/ path, home folder or user name.
# Three exact strings are allowed because they do not come from this machine's build: the public source address in
# README-macOS.txt, the app's bundle identifier, and the folder LunarG compiled into their Vulkan loader.
user=$(id -un)
leaks=0
while IFS= read -r file; do
    allow=(-e 's|https://github.com/akserg/uncharted_pc|<source>|g' -e 's|io\.github\.akserg\.uncharted-macos|<bundle id>|g')
    [[ $file == */bin/libvulkan.1.dylib ]] && allow+=(-e 's|/Users/lunarg/|<lunarg>/|g')
    found=$({ printf '%s\n' "${file#"$stage"/}"; if [[ -L $file ]]; then readlink "$file"; else cat "$file"; fi; } |
        LC_ALL=C tr -c '[:print:]\n' '\n' | LC_ALL=C sed "${allow[@]}" |
        { LC_ALL=C grep -F -e /Users/ -e "$HOME" -e "$user" || true; })
    [[ -z $found ]] && continue
    echo "LEAK: ${file#"$stage"/}: $(wc -l <<< "$found" | tr -d ' ') match(es)" >&2
    head -20 <<< "$found" | cut -c1-200 | sed 's/^/    /' >&2
    leaks=1
done < <(find "$dest" "$stage/release" -type f -o -type l)
[[ $leaks == 0 ]] || die 'the package names the build machine (see above)'
echo "Leak check: no build-machine path or user name in the package"

# ---- zip, then dist/uncharted-macos and the app -----------------------------------------------

zip=dist/uncharted-macos-$version.zip
rm -f -- "$zip"
ditto -c -k --norsrc --noextattr "$stage/release" "$zip"

# Refresh only what the package owns: a played copy keeps user/, out/ and the .ini files.
play=dist/uncharted-macos
mkdir -p "$play"
for item in run.sh README-macOS.txt bin scripts licenses; do
    rm -rf -- "${play:?}/$item"
    cp -R "$dest/$item" "$play/$item"
done
rm -rf -- 'dist/Uncharted Collection.app'
ditto "$app" 'dist/Uncharted Collection.app'
rm -rf -- "$stage"

echo "Package: $root/$play"
echo "App: $root/dist/Uncharted Collection.app"
du -sh "$play/bin" "$play/scripts" "$play/licenses"
echo "Zip: $root/$zip ($(du -h "$zip" | cut -f1 | tr -d ' '))"
