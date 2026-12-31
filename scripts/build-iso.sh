#!/usr/bin/env bash
# Dựng ISO Pat A Cake từ ISO CaramOS bằng dòng lệnh (thay cho Cubic).
#
#   sudo ./scripts/build-iso.sh CaramOS.iso [PatACake-1.0-amd64.iso]
#
# Cần: squashfs-tools, xorriso, rsync  (Fedora: sudo dnf install ... | Ubuntu/Mint: sudo apt install ...)
# Cần >= 20 GB trống và mạng (để cài librsvg2-bin trong chroot). Mất 30-90 phút tuỳ máy.
# Đừng chạy trong /tmp (Fedora để /tmp trong RAM).
# LƯU Ý: không nâng cấp kernel trong chroot (initrd/vmlinuz của ISO sẽ lệch).

set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Hãy chạy bằng sudo."; exit 1; }
SRC_ISO="${1:?Cách dùng: sudo $0 <CaramOS.iso> [PatACake.iso]}"
OUT_ISO="${2:-PatACake-1.0-amd64.iso}"
KIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="${WORK:-$PWD/build}"
NAME="Pat A Cake"

if command -v dnf >/dev/null 2>&1; then
    PKG_HINT="sudo dnf install squashfs-tools xorriso rsync"
else
    PKG_HINT="sudo apt install squashfs-tools xorriso rsync"
fi
for t in unsquashfs mksquashfs xorriso rsync; do
    command -v "$t" >/dev/null || { echo "Thiếu '$t'. Cài: $PKG_HINT"; exit 1; }
done
[ -f "$SRC_ISO" ] || { echo "Không thấy file $SRC_ISO"; exit 1; }

case "$WORK" in ""|/) echo "WORK không hợp lệ: '$WORK'"; exit 1;; esac
CHECK_DIR="$WORK"
while [ ! -d "$CHECK_DIR" ]; do CHECK_DIR="$(dirname "$CHECK_DIR")"; done   # thư mục có sẵn gần nhất
if [ "$(df --output=fstype "$CHECK_DIR" | tail -n1 | tr -d ' ')" = "tmpfs" ]; then
    echo "Thư mục làm việc nằm trên tmpfs (RAM) nên sẽ tràn bộ nhớ."
    echo "Hãy chạy trong thư mục dưới /home, hoặc đặt WORK=/đường/dẫn/khác."
    exit 1
fi
AVAIL_GB="$(df -BG --output=avail "$CHECK_DIR" | tail -n1 | tr -dc '0-9')"
if [ "${AVAIL_GB:-0}" -lt 20 ]; then
    echo "Chỉ còn ${AVAIL_GB:-0} GB trống tại $CHECK_DIR, cần ít nhất 20 GB."
    exit 1
fi

MNT="$WORK/mnt"; ISO="$WORK/iso"; R="$WORK/rootfs"

cleanup() {
    set +e
    for m in dev/pts dev proc sys; do umount -l "$R/$m" 2>/dev/null; done
    umount -l "$MNT" 2>/dev/null
    if [ -e "$R/etc/resolv.conf.patacake-bak" ]; then
        rm -f "$R/etc/resolv.conf"; mv "$R/etc/resolv.conf.patacake-bak" "$R/etc/resolv.conf"
    fi
}
trap cleanup EXIT

echo "==> 1/6  Giải nén ISO gốc"
rm -rf "$WORK"; mkdir -p "$MNT" "$ISO" "$R"
mount -o loop,ro "$SRC_ISO" "$MNT"
[ -f "$MNT/casper/filesystem.squashfs" ] || { echo "ISO này không có casper/filesystem.squashfs"; exit 1; }
rsync -a --exclude=/casper/filesystem.squashfs "$MNT"/ "$ISO"/
unsquashfs -f -d "$R" "$MNT/casper/filesystem.squashfs" >/dev/null
umount "$MNT"

echo "==> 2/6  Chuẩn bị chroot"
mount --bind /dev "$R/dev"; mount --bind /dev/pts "$R/dev/pts"
mount -t proc proc "$R/proc"; mount -t sysfs sys "$R/sys"
if [ -e "$R/etc/resolv.conf" ] || [ -L "$R/etc/resolv.conf" ]; then
    mv "$R/etc/resolv.conf" "$R/etc/resolv.conf.patacake-bak"
fi
cp -L /etc/resolv.conf "$R/etc/resolv.conf"

echo "==> 3/6  Áp dụng thương hiệu $NAME"
mkdir -p "$R/tmp/patacake-kit"
rsync -a --exclude=build "$KIT"/ "$R/tmp/patacake-kit"/
if [ -n "${GRID_ZIP:-}" ] && [ -f "$GRID_ZIP" ]; then   # Cinnamenu tải sẵn trên máy chủ -> chép vào chroot
    cp "$GRID_ZIP" "$R/tmp/Cinnamenu@json.zip"
    export GRID_ZIP=/tmp/Cinnamenu@json.zip
fi
chroot "$R" /bin/bash /tmp/patacake-kit/scripts/apply-branding.sh
chroot "$R" apt-get clean
rm -rf "$R/tmp/patacake-kit"
chroot "$R" dpkg-query -W --showformat='${Package}\t${Version}\n' > "$ISO/casper/filesystem.manifest"
cleanup; trap - EXIT

echo "==> 4/6  Nén lại filesystem.squashfs (lâu nhất)"
mksquashfs "$R" "$ISO/casper/filesystem.squashfs" -noappend -comp xz -b 1M
printf '%s' "$(du -sx --apparent-size --block-size=1 "$R" | cut -f1)" > "$ISO/casper/filesystem.size"

echo "==> 5/6  Đổi tên trong menu khởi động"
# Chỉ đổi chữ hiển thị (menuentry / menu label / menu title), không đụng tới dòng tham số kernel.
for f in $(grep -rIl -e 'CaramOS' -e 'Linux Mint' "$ISO/boot/grub" "$ISO/isolinux" 2>/dev/null || true); do
    sed -i -E "/^[[:space:]]*(menuentry|menu label|menu title)/I { s/CaramOS/$NAME/g; s/Linux Mint/$NAME/g }" "$f"
done
if [ -f "$ISO/.disk/info" ]; then
    sed -i -e "s/CaramOS/$NAME/g" -e "s/Linux Mint/$NAME/g" "$ISO/.disk/info"
fi
# Theme cho menu khởi động từ USB (logo pizza đơn giản). Chỉ thêm khi menu hiện có đã dùng chế độ đồ hoạ
# (gfxterm), để không làm hỏng việc boot. Bản gốc được giữ ở boot/grub/grub.cfg.caramos. Tắt: ISO_GRUB_THEME=0
echo "    Các tệp cấu hình boot trong ISO (gửi cho mình nếu muốn chỉnh tiếp):"
( cd "$ISO" && find boot/grub isolinux -maxdepth 2 -type f \( -name '*.cfg' -o -name '*.txt' \) 2>/dev/null | head -20 | sed 's/^/      /' ) || true
if [ "${ISO_GRUB_THEME:-1}" = "1" ] && [ -f "$ISO/boot/grub/grub.cfg" ]; then
    if grep -q 'gfxterm' "$ISO/boot/grub/grub.cfg"; then
        [ -e "$ISO/boot/grub/grub.cfg.caramos" ] || cp "$ISO/boot/grub/grub.cfg" "$ISO/boot/grub/grub.cfg.caramos"
        install -d "$ISO/boot/grub/patacake"
        cp "$KIT/boot/grub/theme.txt" "$ISO/boot/grub/patacake/theme.txt"
        cp "$KIT/assets/boot/logo-128.png" "$ISO/boot/grub/patacake/logo.png"
        cp "$KIT"/assets/boot/select_*.png "$ISO/boot/grub/patacake/"
        cat >> "$ISO/boot/grub/grub.cfg" <<'EOT'

# --- Pat A Cake: theme menu khởi động (thêm bởi build-iso.sh; bản gốc: grub.cfg.caramos) ---
if [ -f /boot/grub/patacake/theme.txt ]; then
    if [ -f /boot/grub/font.pf2 ]; then loadfont /boot/grub/font.pf2; fi
    insmod gfxmenu
    insmod png
    set theme=/boot/grub/patacake/theme.txt
fi
EOT
        echo "    Đã thêm theme Pat A Cake vào menu khởi động từ USB."
    else
        echo "    grub.cfg của ISO không dùng gfxterm: bỏ qua theme menu USB (không làm hỏng việc boot)."
    fi
fi
( cd "$ISO" && rm -f md5sum.txt \
  && find . -type f -print0 | xargs -0 md5sum | grep -v -e 'isolinux/boot.cat' > md5sum.txt )

echo "==> 6/6  Tạo ISO (giữ nguyên cấu hình boot BIOS/UEFI của ISO gốc)"
xorriso -indev "$SRC_ISO" -outdev "$OUT_ISO" -overwrite on \
        -volid "PAT_A_CAKE_1" -map "$ISO" / -boot_image any replay

echo "Xong: $OUT_ISO  - hãy thử trong máy ảo (BIOS và UEFI) trước khi ghi ra USB."
echo "Lưu ý: màn hình chờ (Plymouth) của phiên chạy thử từ USB vẫn là của CaramOS, vì nó nằm trong initrd của ISO."
echo "       Màn hình chờ mới có sau khi cài, vì trình cài đặt tạo lại initramfs cho máy đã cài."
