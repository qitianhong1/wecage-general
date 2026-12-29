#!/bin/bash
# Packs a finished guest build and copies it into the project on the Mac: pack-guest.sh <guest build dir> <pack dir> <project folder>
set -euo pipefail
g=$(realpath "$1"); mkdir -p "$2"; p=$(realpath "$2"); s=$3
for f in kernel initrd packages.tsv; do sudo -n install -m 644 -o "$(id -u)" -g "$(id -g)" "$g/$f" "$p/$f"; done
( cd "$g" && sudo -n tar --sparse --owner=0 --group=0 --mode=0644 -cf - system.img ) | xz -T0 -6 > "$p/system.tar.xz"
sha256sum "$p/system.tar.xz" | cut -c1-16 > "$p/system.version"
mkdir -p "$s/build/guest"
cp "$p"/* "$s/build/guest/"
cmp "$p/system.tar.xz" "$s/build/guest/system.tar.xz"; ls -l "$p"; echo COPIED
