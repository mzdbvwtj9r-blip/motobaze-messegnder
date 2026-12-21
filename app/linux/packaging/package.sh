#!/usr/bin/env bash
# Packages the Linux build as a .deb and an AppImage.
# Run from the app/ folder after `flutter build linux --release`:
#   linux/packaging/package.sh <output-folder>
# Needs dpkg-deb, plus appimagetool on PATH or in $APPIMAGETOOL.
set -euo pipefail

OUT=$(realpath -m "${1:-../dist}")
BUNDLE=build/linux/x64/release/bundle
PKG=linux/packaging
VERSION=$(sed -n 's/^version: *\([0-9.]*\).*/\1/p' pubspec.yaml)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$OUT"
[ -x "$BUNDLE/motobaze" ] || { echo "Build first: flutter build linux --release" >&2; exit 1; }

# --- .deb: installs to /opt/motobaze with a menu entry and a `motobaze` command ---
DEB="$WORK/deb"
mkdir -p "$DEB/DEBIAN" "$DEB/opt/motobaze" "$DEB/usr/bin" \
  "$DEB/usr/share/applications" "$DEB/usr/share/icons/hicolor/512x512/apps"
cp -r "$BUNDLE"/. "$DEB/opt/motobaze/"
ln -s /opt/motobaze/motobaze "$DEB/usr/bin/motobaze"
cp "$PKG/motobaze.desktop" "$DEB/usr/share/applications/"
python3 - "$DEB/usr/share/icons/hicolor/512x512/apps/motobaze.png" <<'PY' 2>/dev/null || cp assets/icon.png "$DEB/usr/share/icons/hicolor/512x512/apps/motobaze.png"
import sys
from PIL import Image
Image.open('assets/icon.png').resize((512, 512), Image.LANCZOS).save(sys.argv[1])
PY
cat > "$DEB/DEBIAN/control" <<CONTROL
Package: motobaze
Version: $VERSION
Section: net
Priority: optional
Architecture: amd64
Depends: libgtk-3-0 | libgtk-3-0t64
Installed-Size: $(du -sk "$DEB" | cut -f1)
Maintainer: Motobaze <noreply@motobaze.app>
Homepage: https://github.com/mzdbvwtj9r-blip/motobaze-messegnder
Description: Motobaze messenger
 Sign up with a phone number and a password, then chat in real time.
CONTROL
cat > "$DEB/DEBIAN/postinst" <<'POST'
#!/bin/sh
set -e
command -v update-desktop-database >/dev/null && update-desktop-database -q /usr/share/applications || true
command -v gtk-update-icon-cache >/dev/null && gtk-update-icon-cache -q -t /usr/share/icons/hicolor || true
POST
cp "$DEB/DEBIAN/postinst" "$DEB/DEBIAN/postrm"
chmod 755 "$DEB/DEBIAN/postinst" "$DEB/DEBIAN/postrm"
dpkg-deb --root-owner-group --build "$DEB" "$OUT/motobaze_${VERSION}_amd64.deb"

# --- AppImage: one file that runs on most Linux distributions, no install ---
APPDIR="$WORK/Motobaze.AppDir"
mkdir -p "$APPDIR/usr/lib/motobaze"
cp -r "$BUNDLE"/. "$APPDIR/usr/lib/motobaze/"
cp "$PKG/motobaze.desktop" "$APPDIR/"
cp "$DEB/usr/share/icons/hicolor/512x512/apps/motobaze.png" "$APPDIR/motobaze.png"
ln -s motobaze.png "$APPDIR/.DirIcon"
cat > "$APPDIR/AppRun" <<'APPRUN'
#!/bin/sh
HERE="$(dirname "$(readlink -f "$0")")"
exec "$HERE/usr/lib/motobaze/motobaze" "$@"
APPRUN
chmod 755 "$APPDIR/AppRun"
TOOL=${APPIMAGETOOL:-appimagetool}
ARCH=x86_64 "$TOOL" --appimage-extract-and-run --no-appstream "$APPDIR" "$OUT/Motobaze-${VERSION}-x86_64.AppImage"

echo "Made:"; ls -lh "$OUT"/*.deb "$OUT"/*.AppImage
