#!/bin/sh
# make-app.sh -- the macOS application bundle of the host editor
# (specs/clamacs-host.md, phase H6): build/host-frontend/Clamacs.app.
#
#   host/make-app.sh
#
# What goes in, and where the editor finds it:
#
#   Contents/MacOS/Clamacs             the launcher: exec amilisp --image
#                                      clamacs.img --eval "(clamacs::run)" -- files
#   Contents/MacOS/amilisp             the superproject's build/host/amilisp
#   Contents/MacOS/clamacs.img         the editor's heap image, this binary's
#                                      own (host/make-image.sh)
#   Contents/MacOS/page.html, libwebview.dylib, libclamacs-host.dylib
#                                      beside the binary: HOST-FRONTEND-DIR
#                                      looks there when page.html is
#   Contents/lib/amilisp/              the runtime library (../lib/amilisp
#                                      relative to the binary, the installed
#                                      layout amilisp searches), with the
#                                      bare-boot amilisp.img the superproject's
#                                      `make image' saves -- for an amilisp the
#                                      editor starts (AmiLisp > Start amilisp
#                                      runs Contents/MacOS/amilisp)
#   Contents/Resources/Clamacs.icns    host/Clamacs.svg, via rsvg-convert and
#                                      iconutil (skipped without them: the
#                                      bundle gets the system's generic icon)
#   Contents/Info.plist
#
# Cocoa takes the bundle from the running executable's path, so amilisp
# started by the launcher shows as "Clamacs" in the Dock with the icon,
# and the open-documents Apple Event of a file dropped on that icon (or
# opened with Clamacs, or `open -a Clamacs.app file') reaches the process
# the launcher exec'd into -- the shim's application hook opens the files
# (clamacs_host_on_open).  The document types below are what the Finder
# offers Clamacs for: Lisp sources and every text file by type, and any
# file at all -- or a folder, which the editor opens as a window of its
# text files -- for the Dock icon (rank None: accepted, never listed under
# Open With), all as an alternative to the user's own default.  Not
# signed: a first start of a bundle copied from elsewhere needs the usual
# right-click > Open.
#
# verify/host/run-drive.sh APP=1 drives an editor started from the bundle.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/.." && pwd)
super=$(cd "$root/.." && pwd)
out="$root/build/host-frontend"
amilisp="$super/build/host/amilisp"
app="$out/Clamacs.app"

[ "$(uname -s)" = Darwin ] || { echo "make-app.sh: an application bundle is a macOS thing" >&2; exit 1; }
[ -x "$amilisp" ] || { echo "make-app.sh: no amilisp at $amilisp (make host in the superproject)" >&2; exit 1; }

"$here/build.sh" >/dev/null
# The editor's image, this binary's own -- and the sources' own: an image
# older than the binary or than any of the editor's Lisp files is remade
# (a bundle built after a lisp/ change once shipped the old editor).
if "$here/image-stale.sh" "$out/clamacs.img" "$amilisp"; then
    AMILISP="$amilisp" "$here/make-image.sh" >/dev/null
fi
# The runtime's bare-boot image, for an amilisp the editor starts.  With
# the SNAPSHOT= the binary was built with (the superproject's stamp;
# empty for a release-numbered one): without it this make would relink a
# snapshot binary under the release's version AFTER the editor's image
# above was saved by it, and the bundle's amilisp would refuse that image.
snapshot=$(cat "$super/build/host/version-snapshot.stamp" 2>/dev/null || true)
make -C "$super" --no-print-directory image SNAPSHOT="$snapshot" >/dev/null

version=$("$amilisp" --no-userinit --non-interactive \
    --eval '(progn (princ (lisp-implementation-version)) (terpri) (quit))' </dev/null 2>/dev/null | tail -1)
case "$version" in
    [0-9]*.[0-9]*) ;;
    *) version=0.0.0 ;;
esac

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/lib"

cp "$amilisp" "$app/Contents/MacOS/amilisp"
cp "$out/clamacs.img" "$out/page.html" "$out/libwebview.dylib" "$out/libclamacs-host.dylib" \
   "$app/Contents/MacOS/"
cp -pR "$super/lib/" "$app/Contents/lib/amilisp"
cp "$super/build/host/image/amilisp.img" "$app/Contents/lib/amilisp/amilisp.img"

cat > "$app/Contents/MacOS/Clamacs" <<'EOF'
#!/bin/sh
# Clamacs -- the launcher of the bundle (clamacs/host/make-app.sh): the
# editor from its heap image, on the files given.
here=$(cd "$(dirname "$0")" && pwd)
exec "$here/amilisp" --heap 32M --non-interactive --image "$here/clamacs.img" --eval "(clamacs::run)" -- "$@"
EOF
chmod +x "$app/Contents/MacOS/Clamacs"

cat > "$app/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleExecutable</key><string>Clamacs</string>
  <key>CFBundleIconFile</key><string>Clamacs</string>
  <key>CFBundleIdentifier</key><string>org.cl-amiga.clamacs</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>Clamacs</string>
  <key>CFBundleDisplayName</key><string>Clamacs</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>LSMinimumSystemVersion</key><string>11.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>Clamacs, the Common Lisp editor of AmiLisp</string>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key><string>Lisp source</string>
      <key>CFBundleTypeRole</key><string>Editor</string>
      <key>LSHandlerRank</key><string>Alternate</string>
      <key>CFBundleTypeExtensions</key>
      <array>
        <string>lisp</string><string>lsp</string><string>cl</string>
        <string>asd</string><string>el</string><string>scm</string>
      </array>
    </dict>
    <dict>
      <key>CFBundleTypeName</key><string>Text</string>
      <key>CFBundleTypeRole</key><string>Editor</string>
      <key>LSHandlerRank</key><string>Alternate</string>
      <key>LSItemContentTypes</key>
      <array>
        <string>public.plain-text</string><string>public.source-code</string>
        <string>public.text</string>
      </array>
    </dict>
    <dict>
      <key>CFBundleTypeName</key><string>Any file</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSHandlerRank</key><string>None</string>
      <key>LSItemContentTypes</key>
      <array><string>public.data</string><string>public.folder</string></array>
    </dict>
  </array>
</dict>
</plist>
EOF

# The icon.  rsvg-convert (librsvg, Homebrew) draws the sizes, iconutil
# (Xcode's command line tools) packs them.
if command -v rsvg-convert >/dev/null 2>&1 && command -v iconutil >/dev/null 2>&1; then
    set_=$(mktemp -d "${TMPDIR:-/tmp}/clamacs-iconset.XXXXXX")
    iconset="$set_/Clamacs.iconset"
    mkdir -p "$iconset"
    for px in 16 32 128 256 512; do
        rsvg-convert -w "$px" -h "$px" "$here/Clamacs.svg" -o "$iconset/icon_${px}x${px}.png"
        rsvg-convert -w $((px * 2)) -h $((px * 2)) "$here/Clamacs.svg" -o "$iconset/icon_${px}x${px}@2x.png"
    done
    iconutil -c icns "$iconset" -o "$app/Contents/Resources/Clamacs.icns"
    rm -rf "$set_"
else
    echo "make-app.sh: NOTE: no rsvg-convert or iconutil -- the bundle gets the generic icon" >&2
fi

echo "built $app ($(du -sh "$app" | cut -f1 | tr -d ' '), amilisp $version)"
