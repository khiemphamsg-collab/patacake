#!/usr/bin/env bash
# Pat A Cake - áp dụng thương hiệu lên hệ thống dựa trên CaramOS.
#
# Chạy BÊN TRONG chroot (Cubic hoặc build-iso.sh):
#     bash /đường/dẫn/patacake-kit/scripts/apply-branding.sh
# Sau khi cài, chạy lại bất cứ lúc nào bằng:
#     sudo patacake-rebrand            # đầy đủ (tên, logo, icon, hình nền)
#     sudo patacake-rebrand --quick    # chỉ sửa tên hệ thống
# Thử nhanh ra một thư mục giả (không đụng vào hệ thống thật):
#     ROOT=/tmp/fakeroot bash scripts/apply-branding.sh
#
# Nguyên tắc: chỉ đổi phần HIỂN THỊ (tên, logo, hình nền, icon). Script KHÔNG đổi ID, số phiên bản,
# tên mã, kho phần mềm hay địa chỉ máy chủ, để App Center, Kiểm tra driver và Trung tâm cập nhật
# (caramos-ota) của CaramOS vẫn nhận ra hệ thống như cũ. Tên được sửa TRỰC TIẾP trên tệp hiện có
# (không dựng lại từ bản cũ), nên nếu OTA nâng số phiên bản thì số mới được giữ nguyên.
#
# Có thể chạy lại nhiều lần (idempotent), tệp không đổi thì không bị ghi lại.

set -euo pipefail

ROOT="${ROOT:-}"                       # rỗng = hệ thống hiện tại (trong chroot)
KIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

QUICK=0
for arg in "$@"; do
    case "$arg" in
        --quick) QUICK=1 ;;
        *) echo "Tham số không hợp lệ: $arg (chỉ có --quick)" >&2; exit 2 ;;
    esac
done

DISTRO_NAME="Pat A Cake"
DISTRO_ID="patacake"
DISTRO_VERSION="${DISTRO_VERSION:-1.0}"
# Bản của Pat A Cake: "Workstation" (Cinnamon, đầy đủ), "Lite" (Xfce, nhẹ). Để trống = không ghi tên bản.
EDITION="${EDITION:-}"
FULL_NAME="$DISTRO_NAME${EDITION:+ $EDITION}"
# Chỉ đặt khi bạn có trang web riêng. Để trống = giữ nguyên địa chỉ gốc của CaramOS.
HOME_URL="${HOME_URL:-}"
SUPPORT_URL="${SUPPORT_URL:-$HOME_URL}"
BUG_URL="${BUG_URL:-$HOME_URL}"
# SKIP_OSRELEASE=1: không đụng vào os-release / lsb-release.
SKIP_OSRELEASE="${SKIP_OSRELEASE:-0}"
# SKIP_OTA_HOOK=1: không bọc lệnh caramos-ota.
SKIP_OTA_HOOK="${SKIP_OTA_HOOK:-0}"
# SKIP_BOOT=1: không đổi màn hình khởi động (Plymouth) và theme GRUB.
SKIP_BOOT="${SKIP_BOOT:-0}"
# SKIP_LAYOUT=1: giữ thanh tác vụ "ba đảo" của CaramOS, không dùng bố cục kiểu Elementary.
SKIP_LAYOUT="${SKIP_LAYOUT:-0}"
# SKIP_GRID_MENU=1: không cài menu lưới ứng dụng Cinnamenu (kiểu "Show Applications" của Ubuntu).
SKIP_GRID_MENU="${SKIP_GRID_MENU:-0}"
# GRID_ZIP=/đường/dẫn/Cinnamenu@json.zip: dùng tệp đã tải sẵn (dựng ISO không cần mạng).
GRID_ZIP="${GRID_ZIP:-}"

# Ghi công: Pat A Cake dựa trên CaramOS của Vietnam Linux Family (xem CREDITS.txt).
BASED_ON="CaramOS - Vietnam Linux Family (VNLF)"
BASED_ON_URL="https://caramos.vietnamlinuxfamily.net"

say() { printf '\033[1;33m[Pat A Cake]\033[0m %s\n' "$*"; }
esc() { printf '%s' "$1" | sed -e 's/[\\&|]/\\&/g'; }      # thoát ký tự đặc biệt cho sed

# ---------------------------------------------------------------- 1. Tên hiển thị
OSREL="$ROOT/etc/os-release"
LSB="$ROOT/etc/lsb-release"
SAVE_DIR="$ROOT/usr/share/patacake"

# Ghi đè (xuyên symlink) chỉ khi nội dung thật sự đổi. Trả 0 nếu đã ghi, 1 nếu không cần.
write_if_changed() {
    local target="$1" tmp="$2"
    if cmp -s "$tmp" "$target" 2>/dev/null; then rm -f "$tmp"; return 1; fi
    cat "$tmp" > "$target"
    rm -f "$tmp"
    return 0
}

rebrand_names() {
    local changed=0 tmp cur_pretty new_pretty
    local -a args

    if [ "$SKIP_OSRELEASE" = "1" ]; then
        say "SKIP_OSRELEASE=1: giữ nguyên os-release và lsb-release."
    else
        if [ -f "$OSREL" ]; then
            install -d "$SAVE_DIR"
            # Lưu bản gốc của CaramOS đúng một lần, để tham khảo hoặc khôi phục.
            if [ ! -e "$SAVE_DIR/os-release.caramos" ]; then cp -L "$OSREL" "$SAVE_DIR/os-release.caramos"; fi

            cur_pretty="$( (. "$OSREL" 2>/dev/null; printf '%s' "${PRETTY_NAME:-CaramOS}") || true )"
            case "$cur_pretty" in
                "$DISTRO_NAME"*) new_pretty="$cur_pretty" ;;
                *)               new_pretty="$FULL_NAME $DISTRO_VERSION (dựa trên $cur_pretty)" ;;
            esac
            args=(-E
                -e "s|^NAME=.*|NAME=\"$DISTRO_NAME\"|"
                -e "s|^PRETTY_NAME=.*|PRETTY_NAME=\"$(esc "$new_pretty")\"|"
                -e '/^LOGO=/d' -e '/^PATACAKE_/d')
            if [ -n "$HOME_URL" ];    then args+=(-e "s|^HOME_URL=.*|HOME_URL=\"$(esc "$HOME_URL")\"|"); fi
            if [ -n "$SUPPORT_URL" ]; then args+=(-e "s|^SUPPORT_URL=.*|SUPPORT_URL=\"$(esc "$SUPPORT_URL")\"|"); fi
            if [ -n "$BUG_URL" ];     then args+=(-e "s|^BUG_REPORT_URL=.*|BUG_REPORT_URL=\"$(esc "$BUG_URL")\"|"); fi

            tmp="$OSREL.patacake-new"
            sed "${args[@]}" "$OSREL" > "$tmp"
            printf 'LOGO=%s\nPATACAKE_VERSION=%s\nPATACAKE_BASED_ON="%s"\nPATACAKE_BASED_ON_URL="%s"\n' \
                "$DISTRO_ID" "$DISTRO_VERSION" "$BASED_ON" "$BASED_ON_URL" >> "$tmp"
            if [ -n "$EDITION" ]; then printf 'PATACAKE_EDITION="%s"\n' "$EDITION" >> "$tmp"; fi
            if write_if_changed "$OSREL" "$tmp"; then changed=1; fi
            # Nếu /usr/lib/os-release là tệp riêng (không phải symlink) thì đồng bộ.
            if [ ! -L "$OSREL" ] && [ -d "$ROOT/usr/lib" ] && ! cmp -s "$OSREL" "$ROOT/usr/lib/os-release" 2>/dev/null; then
                cp "$OSREL" "$ROOT/usr/lib/os-release"; changed=1
            fi
        else
            say "Không thấy os-release gốc, tạo bản tối thiểu."
            install -d "$ROOT/etc"
            cat > "$OSREL" <<EOT
PRETTY_NAME="$FULL_NAME $DISTRO_VERSION"
NAME="$DISTRO_NAME"
VERSION_ID="$DISTRO_VERSION"
ID=$DISTRO_ID
ID_LIKE="ubuntu debian"
LOGO=$DISTRO_ID
PATACAKE_VERSION=$DISTRO_VERSION
PATACAKE_BASED_ON="$BASED_ON"
PATACAKE_BASED_ON_URL="$BASED_ON_URL"
EOT
            changed=1
        fi

        if [ -f "$LSB" ]; then
            tmp="$LSB.patacake-new"
            sed -E "s|^DISTRIB_DESCRIPTION=.*|DISTRIB_DESCRIPTION=\"$FULL_NAME $DISTRO_VERSION\"|" "$LSB" > "$tmp"
            if write_if_changed "$LSB" "$tmp"; then changed=1; fi
        fi
    fi

    install -d "$ROOT/etc"
    printf '%s %s \\n \\l\nDựa trên CaramOS của Vietnam Linux Family (VNLF)\n\n' "$FULL_NAME" "$DISTRO_VERSION" > "$ROOT/etc/issue"
    printf '%s %s\nDựa trên CaramOS của Vietnam Linux Family (VNLF)\n' "$FULL_NAME" "$DISTRO_VERSION" > "$ROOT/etc/issue.net"

    if [ "$changed" = 1 ]; then say "Đã đặt lại tên hệ thống thành $DISTRO_NAME."; fi
}

if [ "$QUICK" = 1 ]; then
    rebrand_names
    exit 0
fi

say "Đổi tên hiển thị (os-release, lsb-release, issue) ..."
rebrand_names

# ---------------------------------------------------------------- 2. Logo (bánh pizza)
say "Cài logo pizza (bản đơn giản cho icon, bản chi tiết chỉ dùng trong hình nền) ..."
ICON_SVG="$KIT/assets/patacake-logo-simple.svg"
install -Dm644 "$ICON_SVG" "$ROOT/usr/share/pixmaps/patacake-logo.svg"
install -Dm644 "$ICON_SVG" "$ROOT/usr/share/icons/hicolor/scalable/apps/patacake.svg"

# Tạo PNG nếu có rsvg-convert (trong chroot sẽ tự cài nếu có mạng; khi chạy lại sau cài đặt thì không đụng tới apt).
if ! command -v rsvg-convert >/dev/null 2>&1 && [ -z "$ROOT" ] && [ "${PATACAKE_NO_APT:-0}" != "1" ]; then
    say "Cài librsvg2-bin để xuất PNG ..."
    (apt-get update -qq && apt-get install -y -qq librsvg2-bin) || say "Không cài được librsvg2-bin, bỏ qua PNG."
fi

WALL_FILE="patacake-wallpaper.svg"
install -Dm644 "$KIT/assets/patacake-wallpaper.svg" "$ROOT/usr/share/backgrounds/patacake/patacake-wallpaper.svg"
if command -v rsvg-convert >/dev/null 2>&1; then
    for s in 16 22 24 32 48 64 128 256 512; do
        install -d "$ROOT/usr/share/icons/hicolor/${s}x${s}/apps"
        rsvg-convert -w "$s" -h "$s" "$ICON_SVG" \
            -o "$ROOT/usr/share/icons/hicolor/${s}x${s}/apps/patacake.png"
    done
    rsvg-convert -w 1920 -h 1080 "$KIT/assets/patacake-wallpaper.svg" \
        -o "$ROOT/usr/share/backgrounds/patacake/patacake-wallpaper.png"
    WALL_FILE="patacake-wallpaper.png"
else
    say "Không có rsvg-convert: dùng hình nền SVG và các icon PNG vẽ sẵn trong bộ công cụ."
    for s in 32 48 64 128 256 512; do
        install -Dm644 "$KIT/assets/boot/logo-$s.png" "$ROOT/usr/share/icons/hicolor/${s}x${s}/apps/patacake.png"
    done
fi

# ---------------------------------------------------------------- 3. Bộ icon "PatACake"
# Kế thừa bộ icon đang dùng, chỉ thay biểu tượng menu Start và logo hệ thống bằng pizza.
ICON_PARENT="${ICON_PARENT:-}"
if [ -z "$ICON_PARENT" ]; then
    ICON_PARENT="$(grep -rhoE "^icon-theme='[^']+'" "$ROOT/usr/share/glib-2.0/schemas" 2>/dev/null \
                   | grep -v PatACake | tail -n1 | cut -d"'" -f2 || true)"
fi
: "${ICON_PARENT:=Mint-Y}"
if [ "$ICON_PARENT" = "Mint-Y" ]; then INHERITS="Mint-Y,hicolor"; else INHERITS="$ICON_PARENT,Mint-Y,hicolor"; fi
say "Tạo bộ icon PatACake (kế thừa $ICON_PARENT) ..."

THEME="$ROOT/usr/share/icons/PatACake"
install -d "$THEME/scalable/places" "$THEME/scalable/apps"
cat > "$THEME/index.theme" <<EOT
[Icon Theme]
Name=PatACake
Comment=Pat A Cake - menu Start hình pizza
Inherits=$INHERITS
Directories=scalable/places,scalable/apps

[scalable/places]
Size=64
MinSize=16
MaxSize=512
Type=Scalable
Context=Places

[scalable/apps]
Size=64
MinSize=16
MaxSize=512
Type=Scalable
Context=Applications
EOT
for n in start-here distributor-logo; do
    install -m644 "$ICON_SVG" "$THEME/scalable/places/$n.svg"
done
install -m644 "$ICON_SVG" "$THEME/scalable/apps/patacake.svg"

if [ -z "$ROOT" ] && command -v gtk-update-icon-cache >/dev/null 2>&1; then
    gtk-update-icon-cache -f -q /usr/share/icons/PatACake || true
    gtk-update-icon-cache -f -q /usr/share/icons/hicolor || true
fi

# ---------------------------------------------------------------- 4. Mặc định cho người dùng mới
say "Đặt icon theme và hình nền mặc định ..."
install -d "$ROOT/usr/share/glib-2.0/schemas"
cat > "$ROOT/usr/share/glib-2.0/schemas/99_patacake.gschema.override" <<EOT
[org.cinnamon.desktop.interface]
icon-theme='PatACake'

[org.gnome.desktop.interface]
icon-theme='PatACake'

[org.cinnamon.desktop.background]
picture-uri='file:///usr/share/backgrounds/patacake/$WALL_FILE'
picture-options='zoom'
EOT
if [ -z "$ROOT" ] && command -v glib-compile-schemas >/dev/null 2>&1; then
    glib-compile-schemas /usr/share/glib-2.0/schemas
fi

# Nút menu của Cinnamon: đặt mặc định dùng logo pizza (cố gắng hết sức, không bắt buộc).
APPLET_SCHEMA="$ROOT/usr/share/cinnamon/applets/menu@cinnamon.org/settings-schema.json"
if [ -f "$APPLET_SCHEMA" ] && command -v python3 >/dev/null 2>&1; then
    [ -e "$APPLET_SCHEMA.orig" ] || cp "$APPLET_SCHEMA" "$APPLET_SCHEMA.orig"
    python3 - "$APPLET_SCHEMA" <<'PY' || say "Không chỉnh được applet menu, bỏ qua (xem README)."
import json, sys
path = sys.argv[1]
with open(path, encoding="utf-8") as f:
    data = json.load(f)
changed = False
if "menu-icon" in data:
    data["menu-icon"]["default"] = "/usr/share/pixmaps/patacake-logo.svg"
    changed = True
if "menu-custom" in data:
    data["menu-custom"]["default"] = True
    changed = True
if changed:
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
PY
fi

# ---------------------------------------------------------------- 4b. Màn hình khởi động (logo đơn giản)
if [ "$SKIP_BOOT" = "1" ]; then
    say "SKIP_BOOT=1: bỏ qua màn hình khởi động."
else
    say "Cài màn hình khởi động (Plymouth) và theme GRUB với logo pizza đơn giản ..."
    PLY="$ROOT/usr/share/plymouth/themes/patacake"
    install -d "$PLY"
    install -m644 "$KIT/boot/plymouth/patacake.plymouth" "$KIT/boot/plymouth/patacake.script" "$PLY/"
    install -m644 "$KIT/assets/boot/logo-256.png" "$PLY/logo.png"
    install -m644 "$KIT/assets/boot/bar-bg.png" "$KIT/assets/boot/bar-fg.png" "$PLY/"

    ALT=(update-alternatives)
    if [ -n "$ROOT" ]; then ALT+=(--root "$ROOT"); fi
    PLY_FILE=/usr/share/plymouth/themes/patacake/patacake.plymouth
    if "${ALT[@]}" --install /usr/share/plymouth/themes/default.plymouth default.plymouth "$PLY_FILE" 300 >/dev/null 2>&1 \
       && "${ALT[@]}" --set default.plymouth "$PLY_FILE" >/dev/null 2>&1; then
        say "  ✔ Plymouth: đã đặt theme patacake (máy cài mới tự nhúng vào initramfs)."
    else
        say "  ✘ Không đặt được theme Plymouth bằng update-alternatives."
    fi
    PLYCONF="$ROOT/etc/plymouth/plymouthd.conf"
    if [ -f "$PLYCONF" ]; then
        if grep -q '^Theme=' "$PLYCONF"; then
            sed -i 's|^Theme=.*|Theme=patacake|' "$PLYCONF"
        elif grep -q '^\[Daemon\]' "$PLYCONF"; then
            sed -i '/^\[Daemon\]/a Theme=patacake' "$PLYCONF"
        else
            printf '\n[Daemon]\nTheme=patacake\n' >> "$PLYCONF"
        fi
    fi

    GRUBT="$ROOT/usr/share/grub/themes/patacake"
    install -d "$GRUBT" "$ROOT/etc/default/grub.d"
    install -m644 "$KIT/boot/grub/theme.txt" "$GRUBT/theme.txt"
    install -m644 "$KIT/assets/boot/logo-128.png" "$GRUBT/logo.png"
    install -m644 "$KIT"/assets/boot/select_*.png "$GRUBT/"
    # Tên "zzz-" để được đọc sau cùng, thắng mọi GRUB_THEME đặt ở tệp khác.
    cat > "$ROOT/etc/default/grub.d/zzz-patacake.cfg" <<'EOT'
# Pat A Cake: theme GRUB đơn giản (logo pizza). Xoá tệp này rồi chạy "sudo update-grub" để bỏ.
GRUB_THEME="/usr/share/grub/themes/patacake/theme.txt"
EOT
fi

# ---------------------------------------------------------------- 4c. Bố cục kiểu Elementary (thay thanh tác vụ ba đảo)
if [ "$SKIP_LAYOUT" = "1" ]; then
    say "SKIP_LAYOUT=1: giữ thanh tác vụ ba đảo của CaramOS."
else
    say "Cài bố cục kiểu Elementary (thanh trên + dock dưới) ..."
    EXT="$ROOT/usr/share/cinnamon/extensions/patacake-elementary@patacake"
    install -d "$EXT" "$ROOT/usr/bin" "$ROOT/etc/xdg/autostart"
    install -m644 "$KIT/layout/extension/metadata.json" "$KIT/layout/extension/extension.js" \
                  "$KIT/layout/extension/patacake.css" "$EXT/"
    install -m755 "$KIT/layout/patacake-layout" "$ROOT/usr/bin/patacake-layout"
    install -m644 "$KIT/layout/patacake-layout.desktop" "$ROOT/etc/xdg/autostart/patacake-layout.desktop"
fi

# ---------------------------------------------------------------- 4e. Menu lưới ứng dụng kiểu Ubuntu (Cinnamenu)
# Cinnamenu của fredcw (Cinnamon Spices): menu có chế độ lưới, tìm kiếm, kéo to được.
# Được thêm vào CUỐI DOCK bởi patacake-layout, bên cạnh menu Start ở thanh trên.
GRID_UUID="Cinnamenu@json"
GRID_DIR="$ROOT/usr/share/cinnamon/applets/$GRID_UUID"

download_grid() {  # download_grid ĐÍCH.zip
    python3 - "$1" <<'PY'
import sys, urllib.request
url = "https://cinnamon-spices.linuxmint.com/files/applets/Cinnamenu@json.zip"
with urllib.request.urlopen(url, timeout=60) as r, open(sys.argv[1], "wb") as f:
    f.write(r.read())
PY
}

extract_grid() {  # extract_grid TỆP.zip THƯ_MỤC_ĐÍCH  (từ chối tệp zip có đường dẫn lạ)
    python3 - "$1" "$2" <<'PY'
import os, sys, zipfile
z = zipfile.ZipFile(sys.argv[1]); dest = os.path.realpath(sys.argv[2])
names = z.namelist()
if "Cinnamenu@json/metadata.json" not in names:
    sys.exit(2)
for n in names:
    target = os.path.realpath(os.path.join(dest, n))
    if not n.startswith("Cinnamenu@json/") or not target.startswith(dest + os.sep):
        sys.exit(3)
z.extractall(dest)
PY
}

if [ "$SKIP_GRID_MENU" = "1" ]; then
    say "SKIP_GRID_MENU=1: không cài menu lưới."
elif [ -f "$GRID_DIR/metadata.json" ]; then
    say "  ✔ Cinnamenu (menu lưới) đã có sẵn."
else
    GRID_TMP="$(mktemp -d)"
    GRID_FILE="$GRID_ZIP"
    if [ -z "$GRID_FILE" ] && [ -z "$ROOT" ]; then
        say "Tải Cinnamenu (menu lưới ứng dụng của fredcw) từ Cinnamon Spices ..."
        GRID_FILE="$GRID_TMP/Cinnamenu.zip"
        if ! download_grid "$GRID_FILE" 2>/dev/null; then GRID_FILE=""; fi
    fi
    if [ -n "$GRID_FILE" ] && [ -f "$GRID_FILE" ]; then
        install -d "$ROOT/usr/share/cinnamon/applets"
        if extract_grid "$GRID_FILE" "$ROOT/usr/share/cinnamon/applets"; then
            chmod -R a+rX "$GRID_DIR"
            say "  ✔ Đã cài Cinnamenu."
        else
            say "  ✘ Tệp Cinnamenu không đúng định dạng, bỏ qua (vẫn dùng menu mặc định)."
        fi
    else
        say "  ✘ Không tải được Cinnamenu (cần mạng khi dựng, hoặc đặt GRID_ZIP=...); bỏ qua, vẫn dùng menu mặc định."
    fi
    rm -rf "$GRID_TMP"
fi

# ---------------------------------------------------------------- 4d. Ghi công CaramOS và VNLF
say "Cài lời ghi công CaramOS / Vietnam Linux Family ..."
install -Dm644 "$KIT/CREDITS.txt" "$ROOT/usr/share/doc/patacake/CREDITS.txt"
install -d "$ROOT/usr/share/applications"
cat > "$ROOT/usr/share/applications/patacake-about.desktop" <<'EOT'
[Desktop Entry]
Type=Application
Name=Giới thiệu Pat A Cake
Comment=Ghi công CaramOS và Vietnam Linux Family
Exec=xdg-open /usr/share/doc/patacake/CREDITS.txt
Icon=patacake
Terminal=false
Categories=System;
EOT

# ---------------------------------------------------------------- 5. Công cụ dùng sau khi cài đặt
say "Cài patacake-rebrand, dịch vụ giữ tên khi khởi động và bộ bọc OTA ..."
RUNTIME="$ROOT/usr/share/patacake"
CONF="$ROOT/etc/patacake/patacake.conf"
install -d "$RUNTIME/scripts" "$ROOT/usr/sbin" "$ROOT/etc/patacake"

# Chép chính bộ công cụ này vào hệ thống để chạy lại được sau khi cài (bỏ qua nếu đang chạy từ đó).
if [ "$(readlink -f "$KIT")" != "$(readlink -f "$RUNTIME")" ]; then
    install -m755 "$KIT/scripts/apply-branding.sh" "$KIT/scripts/caramos-ota-wrapper.sh" "$RUNTIME/scripts/"
    cp -a "$KIT/assets" "$KIT/boot" "$KIT/layout" "$KIT/CREDITS.txt" "$RUNTIME/"
fi

# Cấu hình (không ghi đè nếu bạn đã sửa).
if [ ! -e "$CONF" ]; then
    cat > "$CONF" <<EOT
# Cấu hình Pat A Cake. Được đọc bởi patacake-rebrand và bộ bọc caramos-ota.
DISTRO_VERSION="$DISTRO_VERSION"
EDITION="$EDITION"
HOME_URL="$HOME_URL"
SUPPORT_URL="$SUPPORT_URL"
BUG_URL="$BUG_URL"

# Sau "caramos-ota --upgrade":
#   changed = khởi động lại nếu bản cập nhật có thay đổi gì (mặc định)
#   always  = luôn khởi động lại
#   never   = không bao giờ
AUTO_REBOOT="changed"
# Số phút chờ trước khi khởi động lại (0 = ngay). Huỷ bằng: sudo shutdown -c
REBOOT_DELAY_MIN="1"
EOT
fi

# Khoá mới được thêm vào cả tệp cấu hình cũ, không đụng tới giá trị bạn đã sửa.
conf_default() {  # conf_default TÊN GIÁ_TRỊ "chú thích"
    if ! grep -q "^$1=" "$CONF"; then printf '\n# %s\n%s="%s"\n' "$3" "$1" "$2" >> "$CONF"; fi
}
conf_default EDITION "$EDITION" "Tên bản: Workstation, Lite hoặc để trống"
conf_default AUTO_REBOOT_UNATTENDED never "Lần tự cập nhật nền của CaramOS (systemd): never = không khởi động lại bất ngờ; changed hoặc always = làm như AUTO_REBOOT"
conf_default GRID_MENU 1 "1 = thêm nút menu lưới ứng dụng (Cinnamenu) vào cuối dock ở lần đăng nhập đầu; 0 = không thêm"
conf_default ELEMENTARY_LAYOUT 1 "1 = dùng bố cục kiểu Elementary (thanh trên + dock dưới); 0 = giữ thanh tác vụ ba đảo của CaramOS"

# Lệnh áp dụng lại thương hiệu.
cat > "$ROOT/usr/sbin/patacake-rebrand" <<'EOT'
#!/bin/bash
# Áp dụng lại thương hiệu Pat A Cake. Chạy lại bao nhiêu lần cũng được.
#   sudo patacake-rebrand          # đầy đủ (tên, logo, icon, hình nền)
#   sudo patacake-rebrand --quick  # chỉ sửa tên hệ thống
set -a
[ -r /etc/patacake/patacake.conf ] && . /etc/patacake/patacake.conf
set +a
export PATACAKE_NO_APT=1
exec /usr/share/patacake/scripts/apply-branding.sh "$@"
EOT
chmod 755 "$ROOT/usr/sbin/patacake-rebrand"

# Mỗi lần khởi động: sửa nhanh tên hệ thống (phòng khi bản cập nhật đã ghi đè lúc không đi qua bộ bọc).
install -d "$ROOT/etc/systemd/system/multi-user.target.wants"
cat > "$ROOT/etc/systemd/system/patacake-rebrand.service" <<'EOT'
[Unit]
Description=Pat A Cake: giữ tên hệ thống sau khi cập nhật
After=local-fs.target

[Service]
Type=oneshot
ExecStart=/usr/sbin/patacake-rebrand --quick

[Install]
WantedBy=multi-user.target
EOT
ln -sf ../patacake-rebrand.service "$ROOT/etc/systemd/system/multi-user.target.wants/patacake-rebrand.service"

# Bộ bọc lệnh caramos-ota: chạy bản gốc, rồi đặt lại thương hiệu, rồi khởi động lại.
OTA_BIN="$ROOT/usr/bin/caramos-ota"
WRAPPER_SRC="$KIT/scripts/caramos-ota-wrapper.sh"
if [ "$SKIP_OTA_HOOK" = "1" ]; then
    say "SKIP_OTA_HOOK=1: không bọc caramos-ota."
elif [ ! -e "$OTA_BIN" ]; then
    say "  ✘ Không thấy /usr/bin/caramos-ota, bỏ qua bộ bọc OTA."
else
    DIVERT=(dpkg-divert)
    if [ -n "$ROOT" ]; then DIVERT+=(--root "$ROOT"); fi
    hook_ok=1
    if ! "${DIVERT[@]}" --list /usr/bin/caramos-ota 2>/dev/null | grep -q 'caramos-ota\.real'; then
        if [ -z "$ROOT" ] && ! dpkg -S /usr/bin/caramos-ota >/dev/null 2>&1; then
            say "  ! /usr/bin/caramos-ota không thuộc gói dpkg nào: nếu OTA tự cập nhật bằng cách chép tệp, bộ bọc có thể bị ghi đè."
        fi
        if ! "${DIVERT[@]}" --local --rename --divert /usr/bin/caramos-ota.real --add /usr/bin/caramos-ota; then
            say "  ✘ dpkg-divert thất bại, không bọc OTA."
            hook_ok=0
        fi
    fi
    if [ "$hook_ok" = 1 ] && ! cmp -s "$WRAPPER_SRC" "$OTA_BIN"; then
        install -m755 "$WRAPPER_SRC" "$OTA_BIN"
    fi
fi

# ---------------------------------------------------------------- 6. Các thành phần của CaramOS còn nguyên?
# Chỉ báo cáo, không sửa gì. Nếu thấy dấu ✘ thì ISO gốc của bạn đặt tên khác dự kiến.
say "Kiểm tra App Center, Kiểm tra driver, Trung tâm cập nhật ..."
check() {
    local label="$1" f; shift
    for f in "$@"; do
        if [ -e "$ROOT$f" ]; then say "  ✔ $label"; return 0; fi
    done
    say "  ✘ KHÔNG THẤY: $label (đã tìm: $*)"
    return 0
}
check "App Center"                          /usr/bin/caramos-app-center /usr/share/caramos-app-center
check "App Center mở ở lần đăng nhập đầu"   /etc/xdg/autostart/caramos-app-center-first-run.desktop
check "Kiểm tra driver"                     /usr/bin/caramos-driver-check
check "Trung tâm cập nhật (caramos-ota)"    /usr/bin/caramos-ota.real /usr/bin/caramos-ota
if grep -qs 'PATACAKE-OTA-WRAPPER' "$OTA_BIN" 2>/dev/null; then
    say "  ✔ Bộ bọc OTA đã cài (bản gốc ở /usr/bin/caramos-ota.real)"
else
    say "  ✘ Bộ bọc OTA chưa được cài"
fi
check "Theme Plymouth Pat A Cake"           /usr/share/plymouth/themes/patacake/patacake.plymouth
check "Theme GRUB Pat A Cake"               /usr/share/grub/themes/patacake/theme.txt
check "Bố cục Elementary (patacake-layout)" /usr/bin/patacake-layout
check "Menu lưới Cinnamenu"                 /usr/share/cinnamon/applets/Cinnamenu@json/metadata.json
check "Ghi công CaramOS / VNLF"             /usr/share/doc/patacake/CREDITS.txt
if grep -rqs "vietnamlinuxfamily" "$ROOT/etc/apt/sources.list.d" "$ROOT/etc/apt/sources.list" 2>/dev/null; then
    say "  ✔ Kho cập nhật CaramOS (PPA) còn trong APT"
else
    say "  ✘ KHÔNG THẤY kho cập nhật CaramOS trong APT"
fi

say "Xong. $DISTRO_NAME $DISTRO_VERSION đã được áp dụng thương hiệu."
