#!/bin/bash
# Second half of build.sh: applies the overlay, drops unused files and writes system.img. Run as root: image.sh <output dir>
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out=$(realpath "${1:?output dir}")
root=${out:?}/root
[ -d "$root/usr/lib/wxcage" ]
cp -r "$here/overlay/." "$root/"
chown -R root:root "$root/usr/lib/wxcage" "$root/etc/systemd" "$root/etc/X11/xorg.conf.d" "$root/etc/xdg/openbox" "$root/etc/fstab" "$root/etc/modules-load.d"
chmod -R u=rwX,go=rX "$root/etc/systemd" "$root/etc/X11" "$root/etc/xdg/openbox" "$root/etc/fstab" "$root/etc/modules-load.d"
chmod 755 "$root" "$root/etc" "$root/usr" "$root/usr/lib" "$root/usr/lib/wxcage" "$root"/usr/lib/wxcage/*
# Pulled in by dependencies but never used here: C preprocessor, print fonts, serif fonts, locale sources.
rm -rf "${root:?}/usr/libexec/gcc" "${root:?}/usr/share/fonts/opentype/urw-base35" "${root:?}/usr/share/fonts/type1/urw-base35" \
  "${root:?}/usr/share/poppler" "${root:?}/usr/share/i18n" "${root:?}/usr/share/ghostscript"
rm -f "${root:?}"/usr/share/fonts/opentype/noto/NotoSerifCJK-*.ttc
# Device trees for ARM boards, PostScript support (pulled in by the screenshot tool), the database of physical hardware, documentation.
rm -rf "${root:?}"/usr/lib/linux-image-* "${root:?}/usr/lib/udev/hwdb.d" "${root:?}/usr/lib/udev/hwdb.bin" "${root:?}/etc/udev/hwdb.d" \
  "${root:?}/usr/share/man" "${root:?}/usr/share/info" "${root:?}/usr/share/lintian" "${root:?}/usr/share/bug"
find "${root:?}/usr/share/doc" -mindepth 1 \( -type f -o -type l \) ! -name copyright -delete # licences stay
find "${root:?}/usr/share/doc" -mindepth 1 -type d -empty -delete
rm -f "${root:?}"/usr/lib/aarch64-linux-gnu/libgs.so.* "${root:?}"/usr/lib/aarch64-linux-gnu/libspectre.so.* \
  "${root:?}/usr/lib/aarch64-linux-gnu/imlib2/loaders/ps.so"
# The system is replaced as a whole, so nothing is installed inside it. dpkg-deb stays: get-wechat unpacks WeChat with it.
rm -rf "${root:?}/var/lib/dpkg/info" "${root:?}/var/lib/apt" "${root:?}/var/cache/apt" "${root:?}/usr/lib/apt" "${root:?}/etc/apt"
rm -f "${root:?}"/usr/bin/apt "${root:?}"/usr/bin/apt-* "${root:?}"/usr/lib/aarch64-linux-gnu/libapt-p*.so.*
[ -x "$root/usr/bin/dpkg-deb" ]
w="${root:?}/etc/systemd/system"
rm -f "$w"/timers.target.wants/apt-daily.timer "$w"/timers.target.wants/apt-daily-upgrade.timer "$w"/timers.target.wants/dpkg-db-backup.timer \
  "$w"/timers.target.wants/e2scrub_all.timer "$w"/multi-user.target.wants/e2scrub_reap.service "$w"/getty.target.wants/getty@tty1.service
ln -sfn /dev/null "$w/systemd-hwdb-update.service"
du -xsh "$root"
rm -f "${out:?}/system.img"
truncate -s 1536M "$out/system.img"
mkfs.ext4 -q -F -L wxsystem -m 1 -d "$root" "$out/system.img"
e2fsck -fn "$out/system.img" | tail -1
ls -lsh "$out/system.img"
echo BUILD_OK
