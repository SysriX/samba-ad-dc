#!/bin/bash
# Copies the samba-ad-dc template into Unraid's user templates, so it shows up
# under Docker -> Add Container -> Template. Run on the Unraid server:
#   curl -fsSL https://raw.githubusercontent.com/SysriX/samba-ad-dc/main/unraid/install-template.sh | bash
set -euo pipefail

URL="https://raw.githubusercontent.com/SysriX/samba-ad-dc/main/unraid/samba-ad-dc.xml"
DIR="/boot/config/plugins/dockerMan/templates-user"
DEST="$DIR/my-samba-ad-dc.xml"

[ -d /boot/config ] || { echo "This does not look like an Unraid server (/boot/config missing)." >&2; exit 1; }
mkdir -p "$DIR"

tmp="$(mktemp)"
curl -fsSL "$URL" -o "$tmp"
grep -q '<Container' "$tmp" || { echo "Download is not a template, aborting." >&2; rm -f "$tmp"; exit 1; }

if [ -f "$DEST" ]; then
  cp "$DEST" "$DEST.bak"
  echo "Existing template backed up to $DEST.bak"
fi
mv "$tmp" "$DEST"
echo "Template installed: $DEST"
echo "Now open Docker -> Add Container -> Template -> samba-ad-dc"
