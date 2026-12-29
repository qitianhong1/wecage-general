#!/bin/bash
# Builds the guest system disk on Debian arm64. Run as root: build.sh <mmdebstrap> <empty output dir>
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
mm=${1:?mmdebstrap path}
export PATH="$(dirname "$(realpath "$mm")"):$PATH"
out=$(realpath "${2:?output dir}")
root=${out:?}/root
[ ! -e "$root" ] || { echo "$root already exists" >&2; exit 1; }

pk=$(grep -vE '^(#|$)' "$here/packages.txt" | paste -sd,)
"$mm" --mode=root --variant=minbase --architectures=arm64 --include="$pk" \
  --aptopt='APT::Install-Recommends "false"' --aptopt='Acquire::Retries "5"' \
  --dpkgopt='path-exclude=/usr/share/man/*' --dpkgopt='path-exclude=/usr/share/info/*' \
  --dpkgopt='path-exclude=/usr/share/doc/*' --dpkgopt='path-include=/usr/share/doc/*/copyright' \
  --dpkgopt='path-exclude=/usr/share/locale/*' --dpkgopt='path-include=/usr/share/locale/zh_CN/*' \
  --dpkgopt='path-include=/usr/share/locale/locale.alias' \
  trixie "$root" \
  'deb http://deb.debian.org/debian trixie main' \
  'deb http://deb.debian.org/debian trixie-updates main' \
  'deb http://security.debian.org/debian-security trixie-security main'

cp -r "$here/overlay/." "$root/"
chown -R root:root "$root/usr/lib/wxcage" "$root/etc/systemd" "$root/etc/X11/xorg.conf.d" \
  "$root/etc/xdg/openbox" "$root/etc/fstab" "$root/etc/modules-load.d"
chmod -R u=rwX,go=rX "$root/etc/systemd" "$root/etc/X11" "$root/etc/xdg/openbox" "$root/etc/fstab" "$root/etc/modules-load.d"
chmod 755 "$root" "$root/usr" "$root/usr/lib" "$root/etc" "$root/usr/lib/wxcage" "$root"/usr/lib/wxcage/*

guest() { chroot "${root:?}" /usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C.UTF-8 "$@"; }

mkdir -p "$root/etc/skel/.config/fcitx5" "$root/data"
cat > "$root/etc/skel/.config/fcitx5/profile" <<'P'
[Groups/0]
Name=默认
Default Layout=us
DefaultIM=pinyin
[Groups/0/Items/0]
Name=keyboard-us
Layout=
[Groups/0/Items/1]
Name=pinyin
Layout=
[GroupOrder]
0=默认
P
guest useradd -u 1000 -U -m -s /bin/bash -G audio,video,input wx
guest passwd -l root >/dev/null
guest passwd -l wx >/dev/null
echo 'zh_CN.UTF-8 UTF-8' > "$root/etc/locale.gen"
guest locale-gen
echo 'LANG=zh_CN.UTF-8' > "$root/etc/default/locale"
echo wechat > "$root/etc/hostname"
printf '127.0.0.1 localhost wechat\n::1 localhost\n' > "$root/etc/hosts"
ln -s /data/app/current/opt/wechat "$root/opt/wechat"

guest systemctl enable systemd-networkd systemd-networkd-wait-online systemd-resolved systemd-timesyncd \
  wxcage-data wxcage-wechat wxcage-xorg wxcage-session wxcage-agent
guest systemctl mask getty@tty1.service apt-daily.timer apt-daily-upgrade.timer e2scrub_all.timer fstrim.timer
guest systemctl set-default multi-user.target
mkdir -p "$root/etc/systemd/journald.conf.d" "$root/etc/systemd/logind.conf.d"
printf '[Journal]\nStorage=volatile\nRuntimeMaxUse=16M\n' > "$root/etc/systemd/journald.conf.d/small.conf"
printf '[Login]\nHandlePowerKey=poweroff\nNAutoVTs=0\nReserveVT=0\n' > "$root/etc/systemd/logind.conf.d/wxcage.conf"
ln -sf ../run/systemd/resolve/stub-resolv.conf "$root/etc/resolv.conf"

# Keep only the drivers an Apple virtual machine can use.
kv=$(ls "$root/usr/lib/modules")
[ -n "$kv" ] && [ -d "$root/usr/lib/modules/$kv/kernel" ]
md=${root:?}/usr/lib/modules/${kv:?}
want="virtio_pci virtio_blk virtio_net virtio_gpu virtio_snd virtio_console virtio_balloon virtio_rng virtio_input
vmw_vsock_virtio_transport virtiofs xhci_pci xhci_hcd usbhid hid_generic evdev ext4 gpio_keys gpio_pl061 snd_seq
snd_pcm uinput rtc_pl031 crc32c_generic af_packet"
: > "$out/keep"
for m in $want; do
  { guest modprobe -S "$kv" --show-depends "$m" 2>/dev/null || true; } | awk '$1=="insmod"{print $2}' >> "$out/keep"
done
sed -i 's#^/lib/#/usr/lib/#' "$out/keep"
sort -u -o "$out/keep" "$out/keep"
[ "$(wc -l < "$out/keep")" -gt 8 ] || { echo "driver list looks wrong" >&2; exit 1; }
find "$md/kernel" -type f -name '*.ko*' | while read -r f; do
  grep -qxF "${f#"$root"}" "$out/keep" || rm -f -- "$f"
done
guest depmod "$kv"
mkdir -p "$root/etc/initramfs-tools/conf.d"
printf 'MODULES=list\nCOMPRESS=zstd\n' > "$root/etc/initramfs-tools/conf.d/wxcage"
printf 'virtio_pci\nvirtio_blk\next4\n' >> "$root/etc/initramfs-tools/modules"
guest update-initramfs -u -k "$kv" || guest update-initramfs -c -k "$kv"
cp "$root/boot/vmlinuz-$kv" "$out/kernel"
cp "$root/boot/initrd.img-$kv" "$out/initrd"
file "$out/kernel" | grep -q 'ARM64 boot executable Image' || { echo "kernel is not a plain Image" >&2; exit 1; }

# No identity may ship in the image: every install makes its own.
rm -rf "${root:?}"/boot/* "${root:?}"/var/lib/apt/lists/* "${root:?}"/var/cache/apt/* "${root:?}"/var/log/*
rm -f "${root:?}/var/lib/systemd/random-seed" "${root:?}/var/lib/dbus/machine-id"
: > "$root/etc/machine-id"

guest dpkg-query -W -f '${Installed-Size}\t${Package}\t${Version}\n' | sort -rn > "$out/packages.tsv"
"$here/image.sh" "$out"
