#!/bin/bash
# PATACAKE-OTA-WRAPPER
#
# Bộ bọc của Pat A Cake cho lệnh caramos-ota.
# Bản gốc của CaramOS được dpkg-divert chuyển sang /usr/bin/caramos-ota.real
# (khi gói caramos-ota cập nhật, dpkg ghi bản mới đúng vào chỗ .real nên bộ bọc này không bị đè).
#
#   - Mọi lệnh KHÁC "--upgrade" (kiểm tra, --stats, --version ...): chạy thẳng bản gốc.
#   - "caramos-ota --upgrade ...": chạy bản gốc -> đặt lại thương hiệu Pat A Cake
#     -> khởi động lại theo AUTO_REBOOT trong /etc/patacake/patacake.conf.
#   - Từ CaramOS 1.5.0 máy còn tự cập nhật ngầm khi bạn đang làm việc (dịch vụ systemd). Lần cập nhật ngầm
#     đó chỉ được đặt lại thương hiệu, KHÔNG bao giờ bị khởi động lại bất ngờ (đổi bằng AUTO_REBOOT_UNATTENDED).

REAL=/usr/bin/caramos-ota.real
SELF=/usr/bin/caramos-ota
REBRAND=/usr/sbin/patacake-rebrand
CONF=/etc/patacake/patacake.conf
LOG=/var/log/patacake-ota.log

if [ ! -x "$REAL" ]; then
    echo "Pat A Cake: không thấy $REAL (bản gốc của caramos-ota)." >&2
    exit 127
fi

want_upgrade=0
for arg in "$@"; do
    case "$arg" in
        --upgrade|--upgrade=*) want_upgrade=1 ;;
    esac
done
if [ "$want_upgrade" != 1 ]; then
    exec "$REAL" "$@"
fi

# Đặt lại thương hiệu và khởi động lại cần quyền root. Tự nâng quyền qua pkexec
# (giống Trung tâm cập nhật) hoặc sudo, để luôn đi qua bộ bọc này.
if [ "$(id -u)" != 0 ]; then
    if command -v pkexec >/dev/null 2>&1; then exec pkexec "$SELF" "$@"; fi
    exec sudo "$SELF" "$@"
fi

AUTO_REBOOT=changed
AUTO_REBOOT_UNATTENDED=never
REBOOT_DELAY_MIN=1
if [ -r "$CONF" ]; then . "$CONF"; fi
case "$REBOOT_DELAY_MIN" in ''|*[!0-9]*) REBOOT_DELAY_MIN=1 ;; esac

fingerprint() {
    { cat /var/lib/dpkg/status /etc/os-release /etc/lsb-release /etc/linuxmint/info 2>/dev/null; } \
        | md5sum | cut -d' ' -f1
}

reboot_flag_before=0
if [ -e /run/reboot-required ]; then reboot_flag_before=1; fi
before="$(fingerprint)"

"$REAL" "$@"
rc=$?

after="$(fingerprint)"

# Luôn đặt lại thương hiệu, kể cả khi bản gốc báo lỗi (việc này vô hại và chạy lại được).
if "$REBRAND" >>"$LOG" 2>&1; then
    echo "Pat A Cake: đã đặt lại tên và logo (nhật ký: $LOG)."
else
    echo "Pat A Cake: patacake-rebrand báo lỗi, xem $LOG" >&2
fi

# Người dùng chủ động bấm cập nhật (Trung tâm cập nhật qua pkexec, sudo, terminal) hay lần chạy nền của systemd?
interactive=0
if [ -z "$INVOCATION_ID" ] && { [ -n "$PKEXEC_UID" ] || [ -n "$SUDO_USER" ] || [ -t 0 ]; }; then
    interactive=1
fi
policy="$AUTO_REBOOT"
if [ "$interactive" != 1 ]; then policy="$AUTO_REBOOT_UNATTENDED"; fi

# Có cần khởi động lại không?
do_reboot=0
if [ "$rc" -eq 0 ]; then
    case "$policy" in
        always)  do_reboot=1 ;;
        changed)
            if [ "$before" != "$after" ]; then do_reboot=1; fi
            if [ "$reboot_flag_before" = 0 ] && [ -e /run/reboot-required ]; then do_reboot=1; fi
            ;;
    esac
fi
# Đang chạy thử từ USB (live): khởi động lại chỉ làm mất phiên, nên bỏ qua.
if [ "$do_reboot" = 1 ] && grep -qw 'boot=casper' /proc/cmdline 2>/dev/null; then
    echo "Pat A Cake: đang ở phiên chạy thử (live), bỏ qua việc khởi động lại."
    do_reboot=0
fi

if [ "$do_reboot" = 1 ]; then
    if [ "$REBOOT_DELAY_MIN" -gt 0 ]; then when="+$REBOOT_DELAY_MIN"; else when="now"; fi
    msg="Pat A Cake: cập nhật xong, máy sẽ khởi động lại ($when). Huỷ bằng: sudo shutdown -c"
    echo "$msg"
    shutdown -r "$when" "$msg" \
        || echo "Pat A Cake: không đặt được lịch khởi động lại, hãy khởi động lại thủ công." >&2
fi

exit "$rc"
