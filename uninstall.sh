#!/bin/bash
# uninstall.sh — odinstalace Snowflake Proxy Tools / uninstaller
#
# Po instalaci leží v ~/.local/share/snowflake-proxy-tools/uninstall.sh
# a v menu aplikací jako „Odinstalovat Snowflake Proxy Tools“.
# After installing it lives in ~/.local/share/snowflake-proxy-tools/uninstall.sh
# and in the app menu as “Uninstall Snowflake Proxy Tools”.
#
# Maže jen soubory, které nainstaloval instalátor. Zálohy a záznam instalace nechá.
# Removes only files the installer put there. Backups and the install log stay.

set -u
HERE=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
for _lib in "$HERE/lib/snowflake-common.sh" \
            "${XDG_DATA_HOME:-$HOME/.local/share}/snowflake-proxy-tools/lib/snowflake-common.sh"; do
    [ -f "$_lib" ] && { . "$_lib"; break; }
done
[ -n "${SFT_NAME:-}" ] || { echo "missing snowflake-common.sh" >&2; exit 1; }

sft_load_config   # kvůli jazyku / for the language
sft_pick_ui
finish() {
    # v terminálu nech okno otevřené, ať je vidět výsledek
    if [ "$SFT_UI" = terminal ] && [ -t 0 ]; then
        printf '\n%s ' "$(t "Stiskni Enter pro zavření okna…" "Press Enter to close this window…")"; read -r _
    fi
    exit "$1"
}
LOG="$SFT_DATA_DIR/install.log"
log() { mkdir -p "$SFT_DATA_DIR"; printf '%s  %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$LOG"; }

ui_yesno "$(t "Opravdu odinstalovat Snowflake Proxy Tools?

Zastaví se Snowflake proxy, zmizí dashboard, ikona a oznámení." \
"Really uninstall Snowflake Proxy Tools?

The Snowflake proxy will stop, the dashboard, icon and notifications will be removed.")" || finish 0

KEEP_CONFIG=yes
[ -f "$SFT_CONFIG" ] && ! ui_yesno "$(t "Nechat si nastavení (včetně kanálů ntfy) pro případnou další instalaci?" \
                                        "Keep the settings (including ntfy channels) for a future installation?")" && KEEP_CONFIG=no

REMOVE_IMAGE=no
command -v podman >/dev/null 2>&1 && ui_yesno "$(t "Smazat i stažený Snowflake (obraz kontejneru, pár desítek MB)?" \
                                                   "Also delete the downloaded Snowflake (container image, a few dozen MB)?")" && REMOVE_IMAGE=yes

LINGER_BY_US=no
[ -f "$SFT_STATE" ] && grep -q '^LINGER_BY_US=yes' "$SFT_STATE" && LINGER_BY_US=yes

# služby / services
systemctl --user disable --now snowflake-notify.timer >/dev/null 2>&1
systemctl --user disable --now snowflake-listen.service >/dev/null 2>&1
systemctl --user disable --now snowflake-proxy.service >/dev/null 2>&1
command -v podman >/dev/null 2>&1 && podman rm -f snowflake-proxy >/dev/null 2>&1
log "odinstalace: služby zastaveny"

rm -f "$SFT_UNIT_DIR/snowflake-proxy.service" \
      "$SFT_UNIT_DIR/snowflake-notify.service" \
      "$SFT_UNIT_DIR/snowflake-notify.timer" \
      "$SFT_UNIT_DIR/snowflake-listen.service" \
      "$SFT_UNIT_DIR/snowflake-notify.timer.d/10-interval.conf"
rmdir "$SFT_UNIT_DIR/snowflake-notify.timer.d" 2>/dev/null
systemctl --user daemon-reload

pkill -f "$SFT_BIN_DIR/snowflake-tray" 2>/dev/null
rm -f "$SFT_BIN_DIR/snowflake-dashboard" "$SFT_BIN_DIR/snowflake-notify" "$SFT_BIN_DIR/snowflake-listen" "$SFT_BIN_DIR/snowflake-wait-time" \
      "$SFT_BIN_DIR/snowflake-diagnose" "$SFT_BIN_DIR/snowflake-tray"

# spouštěče jen, když jsou naše (mají značku X-SnowflakeProxyTools)
for f in "$SFT_APPS_DIR/snowflake-dashboard.desktop" \
         "$SFT_APPS_DIR/snowflake-proxy-tools-uninstall.desktop" \
         "$SFT_APPS_DIR/snowflake-tray.desktop" \
         "$HOME/.config/autostart/snowflake-tray.desktop" \
         "$(sft_desktop_dir)/snowflake-dashboard.desktop"; do
    [ -f "$f" ] && grep -q '^X-SnowflakeProxyTools=1' "$f" && rm -f "$f"
done

if [ "$KEEP_CONFIG" = no ]; then
    rm -f "$SFT_CONFIG"
    rmdir "$SFT_CONFIG_DIR" 2>/dev/null
    log "odinstalace: nastavení smazáno"
fi

if [ "$REMOVE_IMAGE" = yes ]; then
    podman rmi docker.io/thetorproject/snowflake-proxy:latest >/dev/null 2>&1 && log "odinstalace: obraz Snowflake smazán"
fi

if [ "$LINGER_BY_US" = yes ]; then
    loginctl disable-linger "$USER" 2>/dev/null && log "odinstalace: linger vypnut (zapnul ho instalátor)"
fi

rm -f "$SFT_DATA_DIR/lib/snowflake-common.sh" "$SFT_DATA_DIR/icons/snowflake-dashboard.svg" \
      "$SFT_DATA_DIR/uninstall.sh" "$SFT_STATE"
rmdir "$SFT_DATA_DIR/lib" "$SFT_DATA_DIR/icons" 2>/dev/null
log "odinstalace hotová"

left=""
ls -d "$SFT_DATA_DIR"/backup-* >/dev/null 2>&1 && left="

$(t "Zálohy starších verzí a záznam instalace zůstaly v" "Backups of older versions and the install log remain in")
${SFT_DATA_DIR/#$HOME/\~}"
ui_info "$(t "Odinstalováno." "Uninstalled.")$left"
finish 0
