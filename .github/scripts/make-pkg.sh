#!/bin/bash
# Builds the macOS installer for the NOGAP panel. Called by `node scripts/build-panel.cjs --installer`:
#   make-pkg.sh <version> <bundle id> <extension folder> <out.pkg> <license.txt>
# The package installs the extension for all users in /Library/Application Support/Adobe/CEP/extensions
# and turns on PlayerDebugMode for the logged-in user (unsigned CEP extensions need it). Apple Silicon only.
set -euo pipefail
VERSION="$1"
BUNDLE="$2"
SRC="$3"
OUT="$4"
LICENSE="$5"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
DEST="Library/Application Support/Adobe/CEP/extensions/$BUNDLE"

mkdir -p "$WORK/root/$(dirname "$DEST")" "$WORK/scripts" "$WORK/resources"
cp -R "$SRC" "$WORK/root/$DEST"
chmod 755 "$WORK/root/$DEST/bin/ffmpeg" "$WORK/root/$DEST/bin/whisper/whisper-cli"
xattr -cr "$WORK/root" 2>/dev/null || true

cat >"$WORK/scripts/preinstall" <<EOF
#!/bin/bash
# Replace an earlier version completely (no leftover files).
rm -rf "/$DEST"
exit 0
EOF

cat >"$WORK/scripts/postinstall" <<'EOF'
#!/bin/bash
# Unsigned CEP extensions load only with PlayerDebugMode=1, set per user and per CEP version.
user="$(stat -f%Su /dev/console)"
if [ -n "$user" ] && [ "$user" != "root" ]; then
  for v in 11 12 13 14; do sudo -u "$user" defaults write "com.adobe.CSXS.$v" PlayerDebugMode 1; done
fi
exit 0
EOF
chmod 755 "$WORK/scripts/preinstall" "$WORK/scripts/postinstall"

pkgbuild --root "$WORK/root" --install-location / --scripts "$WORK/scripts" --identifier "$BUNDLE.pkg" --version "$VERSION" "$WORK/nogap.pkg"

# Installer screens: the license (without the UTF-8 BOM the NSIS copy needs) and a welcome note.
if head -c3 "$LICENSE" | od -An -tx1 | grep -q 'ef bb bf'; then tail -c +4 "$LICENSE"; else cat "$LICENSE"; fi >"$WORK/resources/license.txt"
cat >"$WORK/resources/welcome.txt" <<EOF
NOGAP $VERSION — Premiere silence cutter

Instala o painel do NOGAP no Adobe Premiere Pro (Mac com Apple Silicon: M1 ou mais novo).

Feche o Premiere antes de continuar. Depois, abra o Premiere e o painel em Janela › Extensões › NOGAP.
EOF
cat >"$WORK/distribution.xml" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
  <title>NOGAP $VERSION</title>
  <welcome file="welcome.txt"/>
  <license file="license.txt"/>
  <options customize="never" require-scripts="false" hostArchitectures="arm64"/>
  <domains enable_localSystem="true"/>
  <choices-outline><line choice="nogap"/></choices-outline>
  <choice id="nogap" visible="false"><pkg-ref id="$BUNDLE.pkg"/></choice>
  <pkg-ref id="$BUNDLE.pkg" version="$VERSION">nogap.pkg</pkg-ref>
</installer-gui-script>
EOF
productbuild --distribution "$WORK/distribution.xml" --resources "$WORK/resources" --package-path "$WORK" "$OUT"
