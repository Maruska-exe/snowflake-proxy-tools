#!/bin/bash
# install.sh — instalátor Snowflake Proxy Tools / installer
#
# Spuštění / how to run:
#   dvakrát klikni na install.sh → "Spustit" / double-click → "Run"
#   nebo v terminálu / or in a terminal:   bash install.sh
#
# S grafikou se otevře instalační okno s kroky (lib/installer-wizard.py).
# Bez něj se ptá v okýnkách nebo v terminálu, kroky jsou očíslované.
# With a desktop it opens a step-by-step installer window; otherwise it asks
# in small dialogs or in the terminal, with numbered steps.
#
# Instaluje jen do tvé domovské složky, žádné sudo.
# Installs only into your home folder, no sudo.
#
# Pro instalační okno / for the installer window:
#   bash install.sh --detect   vypíše, co na počítači našel (bez tajných údajů)
#   bash install.sh --apply    nainstaluje podle odpovědí ze standardního vstupu

set -u
HERE=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
# shellcheck source=lib/snowflake-common.sh
. "$HERE/lib/snowflake-common.sh" || { echo "missing lib/snowflake-common.sh" >&2; exit 1; }

MODE=ui
case "${1:-}" in
    --detect) MODE=detect ;;
    --apply)  MODE=apply ;;
esac

LOG="$SFT_DATA_DIR/install.log"
log() { mkdir -p "$SFT_DATA_DIR"; printf '%s  %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$LOG"; }

# ── Zjištění / detection ─────────────────────────────────────────────────
detect() {
    IS_ROOT=no; [ "$(id -u)" -eq 0 ] && IS_ROOT=yes
    SYSTEMD_OK=no; systemctl --user show-environment >/dev/null 2>&1 && SYSTEMD_OK=yes
    PODMAN=$(command -v podman 2>/dev/null)
    CURL_OK=no; command -v curl >/dev/null 2>&1 && CURL_OK=yes
    TRAY_OK=no; "$HERE/bin/snowflake-tray" --check >/dev/null 2>&1 && TRAY_OK=yes

    OLD_FILES=(
        "$HOME/.local/bin/snowflake-live"
        "$HOME/.local/bin/snowflake-stats"
        "$HOME/.local/bin/snowflake-notify"
        "$HOME/.local/bin/snowflake-wait-time"
        "$HOME/.local/bin/snowflake-dashboard"
        "$HOME/.snowflake-ntfy-topic"
        "$SFT_UNIT_DIR/snowflake-proxy.service"
        "$SFT_UNIT_DIR/snowflake-proxy.service.d/10-wait-time.conf"
        "$SFT_UNIT_DIR/snowflake-notify.service"
        "$SFT_UNIT_DIR/snowflake-notify.timer"
        "$(sft_desktop_dir)/snowflake-dashboard.desktop"
    )
    found=()
    local f
    for f in "${OLD_FILES[@]}"; do [ -e "$f" ] && found+=("$f"); done
    BACKUP="$SFT_DATA_DIR/backup-$(date +%Y%m%d-%H%M%S)"

    sft_load_config
    # Kanál ze staré ruční verze (soubor ~/.snowflake-ntfy-topic). Nikde se nevypisuje.
    if [ -z "$NTFY_TOPICS" ] && [ -f "$HOME/.snowflake-ntfy-topic" ]; then
        local old_topic
        old_topic=$(head -n 1 "$HOME/.snowflake-ntfy-topic" | tr -d '[:space:]')
        sft_valid_topic "$old_topic" && { NTFY_TOPICS=$old_topic; NTFY_ENABLED=yes; MIGRATED_TOPIC=yes; }
    fi
    EXIST_TOPICS=$NTFY_TOPICS
}

# ── Provedení / apply ────────────────────────────────────────────────────
# Odpovědi: A_LANG A_ICON A_TRAY A_AUTOSTART A_NTFY A_TOPIC A_TEST A_START
# Hlášky jdou přes say: druh (STEP, WARN, ERROR, TEST_OK, TEST_FAIL, DONE) a text.
apply_install() {
    if [ "$IS_ROOT" = yes ]; then
        say ERROR "$(t "Nespouštěj instalátor jako root (ani přes sudo). Spusť ho jako svůj běžný uživatel." \
                       "Do not run the installer as root (or with sudo). Run it as your normal user.")"; return 1
    fi
    if [ "$SYSTEMD_OK" != yes ]; then
        say ERROR "$(t "Nefungují uživatelské služby systemd (systemctl --user). Bez nich to nepůjde." \
                       "systemd user services (systemctl --user) are not working. Cannot continue.")"; return 1
    fi
    if [ -z "$PODMAN" ]; then
        say ERROR "$(t "Chybí program Podman. Nainstaluj ho (Mint/Ubuntu/Debian: sudo apt install podman) a spusť instalátor znovu." \
                       "Podman is missing. Install it (Mint/Ubuntu/Debian: sudo apt install podman) and run the installer again.")"; return 1
    fi

    # záloha staré verze
    local f rel
    if [ ${#found[@]} -gt 0 ]; then
        say STEP "$(t "Zálohuji předchozí verzi…" "Backing up the previous version…")"
        for f in "${found[@]}"; do
            rel=${f#"$HOME"/}
            mkdir -p "$BACKUP/$(dirname "$rel")" && cp -a "$f" "$BACKUP/$rel" && log "záloha: $rel"
        done
    fi

    # nastavení
    say STEP "$(t "Ukládám nastavení…" "Saving settings…")"
    [ "${MIGRATED_TOPIC:-}" = yes ] && log "převzat kanál ntfy ze staré verze"
    case "${A_LANG:-}" in cs|en) UI_LANG=$A_LANG ;; esac
    sft_apply_lang
    if [ -n "${A_TOPIC:-}" ] && sft_valid_topic "$A_TOPIC"; then
        [[ " $NTFY_TOPICS " == *" $A_TOPIC "* ]] || NTFY_TOPICS=$(echo "$NTFY_TOPICS $A_TOPIC" | sed 's/^ //')
        log "přidán kanál ntfy"
    fi
    if [ "${A_NTFY:-no}" = yes ] && [ -n "$NTFY_TOPICS" ]; then NTFY_ENABLED=yes; else NTFY_ENABLED=no; fi
    if ! sft_save_config; then
        say ERROR "$(t "Nepodařilo se uložit nastavení do" "Could not save settings to") $SFT_CONFIG"; return 1
    fi

    # soubory
    say STEP "$(t "Kopíruji soubory…" "Copying files…")"
    local fail=0 u
    install -d "$SFT_BIN_DIR" "$SFT_UNIT_DIR" "$SFT_APPS_DIR" "$SFT_DATA_DIR/lib" "$SFT_DATA_DIR/icons" || fail=1
    for f in snowflake-dashboard snowflake-notify snowflake-listen snowflake-wait-time snowflake-diagnose snowflake-tray; do
        install -m 755 "$HERE/bin/$f" "$SFT_BIN_DIR/$f" || fail=1
    done
    install -m 644 "$HERE/lib/snowflake-common.sh" "$SFT_DATA_DIR/lib/snowflake-common.sh" || fail=1
    install -m 644 "$HERE/icons/snowflake-dashboard.svg" "$SFT_DATA_DIR/icons/snowflake-dashboard.svg" || fail=1
    install -m 755 "$HERE/uninstall.sh" "$SFT_DATA_DIR/uninstall.sh" || fail=1
    for u in snowflake-proxy.service snowflake-notify.service snowflake-notify.timer snowflake-listen.service; do
        sed "s|@PODMAN@|$PODMAN|g" "$HERE/systemd/$u" > "$SFT_UNIT_DIR/$u" || fail=1
    done
    # staré samostatné čekání na čas je teď přímo ve službě
    rm -f "$SFT_UNIT_DIR/snowflake-proxy.service.d/10-wait-time.conf"
    rmdir "$SFT_UNIT_DIR/snowflake-proxy.service.d" 2>/dev/null
    # staré příkazy (zazálohované výš) už nejsou potřeba
    rm -f "$HOME/.local/bin/snowflake-live" "$HOME/.local/bin/snowflake-stats" "$HOME/.snowflake-ntfy-topic"

    say STEP "$(t "Přidávám dashboard do menu aplikací…" "Adding the dashboard to the app menu…")"
    sft_write_launcher "$SFT_APPS_DIR/snowflake-dashboard.desktop" || fail=1
    {
        echo "[Desktop Entry]"
        echo "Type=Application"
        echo "Name=$(t "Odinstalovat Snowflake Proxy Tools" "Uninstall Snowflake Proxy Tools")"
        echo "Exec=bash $SFT_DATA_DIR/uninstall.sh"
        if [ "$SFT_UI" = terminal ]; then echo "Terminal=true"; else echo "Terminal=false"; fi
        echo "Icon=$SFT_DATA_DIR/icons/snowflake-dashboard.svg"
        echo "Categories=Settings;"
        echo "X-SnowflakeProxyTools=1"
    } > "$SFT_APPS_DIR/snowflake-proxy-tools-uninstall.desktop" || fail=1
    systemctl --user daemon-reload
    if [ "$fail" -ne 0 ]; then
        log "CHYBA při kopírování souborů"
        say ERROR "$(t "Některé soubory se nepodařilo nainstalovat. Podívej se do" "Some files could not be installed. See") ${LOG/#$HOME/\~}"
        return 1
    fi
    log "nainstalována verze $SFT_VERSION (podman: $PODMAN)"

    # ikona na ploše
    ICON=no
    if [ "${A_ICON:-no}" = yes ]; then
        say STEP "$(t "Vytvářím ikonu na ploše…" "Creating the desktop icon…")"
        if sft_desktop_icon; then ICON=yes; log "ikona na ploše: $(sft_desktop_dir)/snowflake-dashboard.desktop"
        else say WARN "$(t "Ikonu na plochu se nepodařilo vytvořit. Dashboard najdeš v menu aplikací." \
                           "Could not create the desktop icon. You will find the dashboard in the app menu.")"; fi
    else
        f="$(sft_desktop_dir)/snowflake-dashboard.desktop"
        [ -e "$f" ] && rm -f "$f" && log "stará ikona na ploše odebrána (je v záloze)"
    fi

    # ikona v liště
    TRAY=no
    if [ "$TRAY_OK" = yes ] && [ "${A_TRAY:-no}" = yes ]; then
        say STEP "$(t "Přidávám ikonu do lišty u hodin…" "Adding the icon next to the clock…")"
        TRAY=yes
        mkdir -p "$HOME/.config/autostart"
        for f in "$HOME/.config/autostart/snowflake-tray.desktop" "$SFT_APPS_DIR/snowflake-tray.desktop"; do
            {
                echo "[Desktop Entry]"
                echo "Type=Application"
                echo "Name=$(t "Snowflake v liště" "Snowflake tray icon")"
                echo "Comment=$(t "Ikona Snowflake u hodin" "Snowflake icon next to the clock")"
                echo "Exec=$SFT_BIN_DIR/snowflake-tray"
                echo "Icon=$SFT_DATA_DIR/icons/snowflake-dashboard.svg"
                echo "Terminal=false"
                echo "Categories=Network;"
                echo "X-SnowflakeProxyTools=1"
            } > "$f"
        done
        pkill -f "$SFT_BIN_DIR/snowflake-tray" 2>/dev/null
        setsid -f "$SFT_BIN_DIR/snowflake-tray" >/dev/null 2>&1 < /dev/null
        log "ikona v liště zapnutá (spouští se po přihlášení)"
    else
        pkill -f "$SFT_BIN_DIR/snowflake-tray" 2>/dev/null
        rm -f "$HOME/.config/autostart/snowflake-tray.desktop" "$SFT_APPS_DIR/snowflake-tray.desktop"
        [ "$TRAY_OK" = yes ] || log "ikona v liště přeskočena: chybí knihovna AppIndicator"
    fi

    # spouštění po startu
    LINGER_BY_US=$( [ -f "$SFT_STATE" ] && grep -q '^LINGER_BY_US=yes' "$SFT_STATE" && echo yes || echo no )
    AUTOSTART=no
    if [ "${A_AUTOSTART:-no}" = yes ]; then
        say STEP "$(t "Zapínám spouštění po startu počítače…" "Enabling start at boot…")"
        AUTOSTART=yes
        systemctl --user enable snowflake-proxy.service >/dev/null 2>&1 && log "zapnuto spouštění po startu"
        if [ "$(loginctl show-user "$USER" -p Linger --value 2>/dev/null)" != yes ]; then
            if loginctl enable-linger "$USER" 2>/dev/null; then
                LINGER_BY_US=yes; log "zapnut linger (běh bez přihlášení)"
            else
                say WARN "$(t "Snowflake se spustí po startu, ale až po tvém přihlášení. (Běh bez přihlášení systém nepovolil.)" \
                              "Snowflake will start after boot, but only once you log in. (The system did not allow running without login.)")"
            fi
        fi
    else
        systemctl --user disable snowflake-proxy.service >/dev/null 2>&1 && log "vypnuto spouštění po startu"
    fi

    sft_apply_notify_interval

    # zkušební oznámení
    if [ "$NTFY_ENABLED" = yes ] && [ "${A_TEST:-no}" = yes ]; then
        say STEP "$(t "Posílám zkušební oznámení…" "Sending a test notification…")"
        local out
        if out=$("$SFT_BIN_DIR/snowflake-notify" --test 2>&1); then
            say TEST_OK "$(t "Zkušební oznámení odesláno. Přišlo ti do mobilu?" "Test notification sent. Did it arrive on your phone?") $out"
        else
            say TEST_FAIL "$(t "Zkušební oznámení se nepodařilo odeslat. Zkontroluj internet a název kanálu (dashboard → N)." \
                               "Could not send the test notification. Check the internet and the channel name (dashboard → N).") $out"
        fi
    fi

    # spustit hned
    if [ "${A_START:-no}" = yes ]; then
        say STEP "$(t "Spouštím Snowflake… (poprvé stahuje pár desítek MB)" "Starting Snowflake… (the first start downloads a few dozen MB)")"
        if systemctl --user restart snowflake-proxy.service; then
            log "Snowflake spuštěn"
        else
            say WARN "$(t "Snowflake se nepodařilo spustit. Zkus v dashboardu diagnostiku (T)." \
                          "Could not start Snowflake. Try the diagnostics in the dashboard (T).")"
        fi
    fi

    {
        echo "VERSION=$SFT_VERSION"
        echo "INSTALLED=$(date '+%Y-%m-%d %H:%M:%S')"
        echo "LINGER_BY_US=$LINGER_BY_US"
        echo "ICON=$ICON"
        echo "TRAY=$TRAY"
        echo "AUTOSTART=$AUTOSTART"
    } > "$SFT_STATE"
    log "hotovo"
    say DONE "$ICON"
    return 0
}

# ══ Režim --detect: pro instalační okno / for the installer window ═══════
if [ "$MODE" = detect ]; then
    detect
    echo "VERSION=$SFT_VERSION"
    echo "ROOT=$IS_ROOT"
    echo "SYSTEMD=$SYSTEMD_OK"
    echo "PODMAN=$PODMAN"
    echo "CURL=$CURL_OK"
    echo "TRAY=$TRAY_OK"
    echo "SYSLANG=$(sft_system_lang)"
    echo "UI_LANG=$UI_LANG"
    echo "BACKUP=${BACKUP/#$HOME/\~}"
    echo "DESKTOP=$(sft_desktop_dir | sed "s|^$HOME|~|")"
    masked=""; for tp in $EXIST_TOPICS; do masked="$masked $(sft_mask "$tp")"; done
    echo "TOPICS_MASKED=${masked# }"
    echo "AUTOSTART_NOW=$(systemctl --user is-enabled snowflake-proxy.service 2>/dev/null)"
    for f in "${found[@]}"; do echo "OLD=${f/#$HOME/\~}"; done
    exit 0
fi

# ══ Režim --apply: odpovědi ze standardního vstupu ═══════════════════════
# Řádky KLÍČ=hodnota. Čtou se jen známé klíče, nic se z nich nespouští.
if [ "$MODE" = apply ]; then
    while IFS='=' read -r key val || [ -n "$key" ]; do
        case "$key" in
            LANG)                       [[ "$val" =~ ^(cs|en)$ ]] && A_LANG=$val ;;
            ICON|TRAY|AUTOSTART|NTFY|TEST|START)
                                        [[ "$val" =~ ^(yes|no)$ ]] && printf -v "A_$key" '%s' "$val" ;;
            TOPIC)                      sft_valid_topic "$val" && A_TOPIC=$val ;;
        esac
    done
    SFT_UI=none
    say() { local x=${2//$'\n'/ · }; printf '%s\t%s\n' "$1" "$x"; }
    detect
    apply_install
    exit $?
fi

# ══ Režim ui: zeptat se, pak provést / ask, then apply ═══════════════════
sft_pick_ui

# Grafické instalační okno (Python + GTK 3), když je k dispozici.
if [ -z "${SFT_NO_WIZARD:-}" ] && { [ -n "${DISPLAY:-}" ] || [ -n "${WAYLAND_DISPLAY:-}" ]; } && \
   python3 -c 'import gi; gi.require_version("Gtk", "3.0"); from gi.repository import Gtk' >/dev/null 2>&1; then
    exec python3 "$HERE/lib/installer-wizard.py" "$HERE"
fi

# Spuštěno dvojklikem bez terminálu a bez grafických oken? Otevři se v terminálu.
if [ "$SFT_UI" = terminal ] && [ ! -t 0 ] && [ -z "${SFT_RELAUNCHED:-}" ]; then
    export SFT_RELAUNCHED=1
    for term in konsole xfce4-terminal gnome-terminal x-terminal-emulator; do
        command -v "$term" >/dev/null 2>&1 || continue
        case "$term" in
            konsole)        exec konsole -e bash "$0" ;;
            xfce4-terminal) exec xfce4-terminal -x bash "$0" ;;
            gnome-terminal) exec gnome-terminal -- bash "$0" ;;
            *)              exec "$term" -e bash "$0" ;;
        esac
    done
    exit 1
fi

# V terminálu nech okno na konci otevřené, ať je vidět výsledek.
finish() {
    if [ "$SFT_UI" = terminal ] && [ -n "${SFT_RELAUNCHED:-}" ]; then
        printf '\n%s ' "$(t "Stiskni Enter pro zavření okna…" "Press Enter to close this window…")"; read -r _
    fi
    exit "$1"
}

detect

# Očíslované kroky / numbered steps
STEP=0
next_step() { STEP=$((STEP + 1)); SFT_TITLE="Snowflake Proxy Tools · $(t "krok" "step") $STEP/$TOTAL"; }
TOTAL=$(( 7 + (${#found[@]} > 0 ? 1 : 0) ))
[ "$TRAY_OK" = yes ] && TOTAL=$((TOTAL + 1))

# 1. jazyk
next_step
if ui_lang_choice "$(sft_system_lang)"; then A_LANG=cs; else A_LANG=en; fi
UI_LANG=$A_LANG; sft_apply_lang; SFT_TITLE="Snowflake Proxy Tools · $(t "krok" "step") $STEP/$TOTAL"

# 2. přivítání a kontroly
next_step
if [ "$IS_ROOT" = yes ] || [ "$SYSTEMD_OK" != yes ] || [ -z "$PODMAN" ]; then
    msg=$( say() { [ "$1" = ERROR ] && printf '%s' "$2"; }; apply_install )
    ui_error "$msg"
    finish 1
fi
ui_yesno "$(t "Vítej! Nainstaluji Snowflake Proxy Tools $SFT_VERSION pro uživatele $USER.

• Snowflake proxy v kontejneru Podman (pomáhá lidem obcházet cenzuru přes Tor)
• fialový dashboard s přehledem a nastavením
• volitelně oznámení do mobilu přes ntfy

Všechno jen do tvé domovské složky, nic do systému, žádné heslo.
Pokračovat?" \
"Welcome! I will install Snowflake Proxy Tools $SFT_VERSION for user $USER.

• Snowflake proxy in a Podman container (helps people get around censorship via Tor)
• a purple dashboard with overview and settings
• optional phone notifications via ntfy

Everything goes into your home folder only, nothing into the system, no password.
Continue?")" || finish 0
[ "$CURL_OK" = yes ] || ui_info "$(t "Chybí program curl. Instalace proběhne, ale oznámení přes ntfy nebudou fungovat, dokud ho nenainstaluješ (sudo apt install curl)." \
                                     "curl is missing. Installation will continue, but ntfy notifications will not work until you install it (sudo apt install curl).")"

# 3. předchozí verze
if [ ${#found[@]} -gt 0 ]; then
    next_step
    list=$(printf '• %s\n' "${found[@]/#$HOME/\~}")
    ui_yesno "$(t "Našla jsem soubory z dřívější instalace:

$list

Zazálohuji je do
${BACKUP/#$HOME/\~}
a nahradím novou verzí. Tvůj kanál ntfy převezmu. Pokračovat?" \
"I found files from an earlier installation:

$list

I will back them up to
${BACKUP/#$HOME/\~}
and replace them with the new version. Your ntfy channel will be kept. Continue?")" || finish 0
fi

# 4. ikona na ploše
next_step
if ui_yesno "$(t "Vytvořit ikonu „Snowflake Dashboard“ na ploše?" "Create a “Snowflake Dashboard” icon on the desktop?")"; then A_ICON=yes; else A_ICON=no; fi

# 5. ikona v liště
A_TRAY=no
if [ "$TRAY_OK" = yes ]; then
    next_step
    if ui_yesno "$(t "Přidat ikonu Snowflake do lišty u hodin?

Kliknutím na ni otevřeš dashboard, spustíš diagnostiku,
nebo proxy zastavíš a spustíš. Objeví se po každém přihlášení." \
"Add a Snowflake icon to the tray next to the clock?

Click it to open the dashboard, run diagnostics,
or stop and start the proxy. It appears after every login.")"; then A_TRAY=yes; fi
fi

# 6. spouštění po startu
next_step
if ui_yesno "$(t "Spouštět Snowflake automaticky po zapnutí počítače?

Poběží na pozadí, i když nebudeš přihlášená." \
"Start Snowflake automatically when the computer starts?

It will run in the background even when you are not logged in.")"; then A_AUTOSTART=yes; else A_AUTOSTART=no; fi

# 7. oznámení
next_step
A_NTFY=no; A_TEST=no; A_TOPIC=""
if [ -n "$EXIST_TOPICS" ]; then
    A_NTFY=yes
    ui_info "$(t "Oznámení přes ntfy: našla jsem tvůj kanál a nechám ho zapnutý. Změnit ho můžeš v dashboardu (klávesa N)." \
                 "ntfy notifications: I found your channel and will keep it on. You can change it in the dashboard (key N).")"
elif [ "$CURL_OK" = yes ] && ui_yesno "$(t "Chceš dostávat souhrny do mobilu přes appku ntfy?

Potřebuješ appku ntfy v telefonu a v ní vymyšlený název kanálu.
Registrace není potřeba. Nastavit to jde i později v dashboardu (klávesa N)." \
"Do you want summaries on your phone via the ntfy app?

You need the ntfy app on your phone and a channel name you make up there.
No registration needed. You can also set it up later in the dashboard (key N).")"; then
    for try in 1 2 3; do
        topic=$(ui_input "$(t "Napiš název kanálu (písmena, číslice, _ a -, bez mezer).
Vymysli něco těžko uhodnutelného, kdo název zná, vidí tvoje oznámení." \
"Type the channel name (letters, digits, _ and -, no spaces).
Make it hard to guess, anyone who knows it can read your notifications.")" "") || break
        if sft_valid_topic "$topic"; then A_TOPIC=$topic; A_NTFY=yes; break; fi
        [ -z "$topic" ] && break
        ui_error "$(t "Tenhle název ntfy nepřijme. Jen písmena, číslice, _ a -." "ntfy will not accept this name. Only letters, digits, _ and -.")"
    done
    unset topic
fi
if [ "$A_NTFY" = yes ] && ui_yesno "$(t "Po instalaci poslat zkušební oznámení do mobilu?" "Send a test notification to your phone after installing?")"; then A_TEST=yes; fi

# 8. spustit hned
next_step
if ui_yesno "$(t "Spustit Snowflake hned po instalaci?

Poprvé se stáhne Snowflake (pár desítek MB), může to chvíli trvat." \
"Start Snowflake right after installing?

The first start downloads Snowflake (a few dozen MB), it can take a while.")"; then A_START=yes; else A_START=no; fi

# provedení
next_step
ui_note "$(t "Instaluji…" "Installing…")"
say() {
    case "$1" in
        STEP)      log "krok: $2" ;;
        WARN)      ui_info "$2" ;;
        ERROR)     ui_error "$2" ;;
        TEST_OK)   ui_info "$2" ;;
        TEST_FAIL) ui_error "$2" ;;
    esac
}
apply_install || finish 1

where=$( [ "$ICON" = yes ] && t "ikonou na ploše nebo v menu aplikací" "the desktop icon or the app menu" \
                           || t "v menu aplikací (Snowflake Dashboard)" "in the app menu (Snowflake Dashboard)")
ui_info "$(t "Hotovo! 🌨️

Dashboard otevřeš $where.
V dashboardu: R = načíst čísla znovu, P = restartovat proxy, N = nastavení, T = diagnostika, Q = zavřít.

Odinstalace: v menu aplikací „Odinstalovat Snowflake Proxy Tools“
Záznam instalace: ${LOG/#$HOME/\~}" \
"Done! 🌨️

Open the dashboard with $where.
In the dashboard: R = reload numbers, P = restart proxy, N = settings, T = diagnostics, Q = close.

Uninstall: “Uninstall Snowflake Proxy Tools” in the app menu
Install log: ${LOG/#$HOME/\~}")"
finish 0
