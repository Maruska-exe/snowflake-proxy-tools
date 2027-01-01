# shellcheck shell=bash
# snowflake-common.sh — společné funkce pro Snowflake Proxy Tools
# Shared functions for Snowflake Proxy Tools
#
# Tenhle soubor se nespouští sám, načítají ho ostatní skripty (bash).
# This file is not run on its own, other scripts load it (bash).

SFT_NAME=snowflake-proxy-tools
SFT_VERSION=0.3.4
SFT_UNIT=snowflake-proxy
SFT_CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/$SFT_NAME"
SFT_CONFIG="$SFT_CONFIG_DIR/config"
SFT_DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/$SFT_NAME"
SFT_STATE="$SFT_DATA_DIR/state"
SFT_BIN_DIR="$HOME/.local/bin"
SFT_UNIT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
SFT_APPS_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"

# ── Jazyk / language ─────────────────────────────────────────────────────
# UI_LANG z nastavení: cs = čeština, en = angličtina, auto = podle systému.
# UI_LANG in the settings: cs, en, or auto = follow the system.
sft_system_lang() { case "${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}" in cs*) echo cs ;; *) echo en ;; esac; }
sft_apply_lang() {
    local l=${UI_LANG:-auto}
    [ "$l" = cs ] || [ "$l" = en ] || l=$(sft_system_lang)
    if [ "$l" = cs ]; then SFT_CS=1; else SFT_CS=0; fi
}
sft_apply_lang
# t "česky" "english"  -> vypíše text ve správném jazyce
t() { if [ "$SFT_CS" = 1 ]; then printf '%s' "$1"; else printf '%s' "$2"; fi; }

# ── Nastavení / config ───────────────────────────────────────────────────
sft_defaults() {
    REFRESH=60              # obnovení dashboardu v sekundách
    NTFY_ENABLED=no         # posílat oznámení přes ntfy (yes/no)
    NTFY_SERVER=https://ntfy.sh
    NTFY_TOPICS=""          # kanály (topicy) oddělené mezerou — TAJNÉ
    NTFY_TOKEN=""           # přístupový token pro vlastní server — TAJNÉ
    NTFY_INTERVAL_MIN=30    # jak často posílat souhrn (minuty)
    NTFY_ALERT_DOWN=yes     # upozornit, když proxy neběží (yes/no)
    UI_LANG=auto            # jazyk: cs, en nebo auto (podle systému)
}

# Načte nastavení. Čte jen známé klíče a nic z nich nespouští.
sft_load_config() {
    sft_defaults
    [ -f "$SFT_CONFIG" ] || return 0
    local key val
    while IFS='=' read -r key val || [ -n "$key" ]; do
        case "$key" in
            REFRESH|NTFY_ENABLED|NTFY_SERVER|NTFY_TOPICS|NTFY_TOKEN|NTFY_INTERVAL_MIN|NTFY_ALERT_DOWN|UI_LANG)
                val=${val%\"}; val=${val#\"}
                printf -v "$key" '%s' "$val" ;;
        esac
    done < "$SFT_CONFIG"
    [[ "$REFRESH" =~ ^[0-9]+$ ]] && [ "$REFRESH" -ge 5 ] || REFRESH=60
    [[ "$NTFY_INTERVAL_MIN" =~ ^[0-9]+$ ]] && [ "$NTFY_INTERVAL_MIN" -ge 5 ] || NTFY_INTERVAL_MIN=30
    [ "$NTFY_ENABLED" = yes ] || NTFY_ENABLED=no
    [ "$NTFY_ALERT_DOWN" = no ] || NTFY_ALERT_DOWN=yes
    sft_valid_server "$NTFY_SERVER" || NTFY_SERVER=https://ntfy.sh
    local tp ok=""
    for tp in $NTFY_TOPICS; do sft_valid_topic "$tp" && ok="$ok $tp"; done
    NTFY_TOPICS=${ok# }
    case "$UI_LANG" in cs|en) ;; *) UI_LANG=auto ;; esac
    sft_apply_lang
    return 0
}

# Uloží nastavení. Soubor čte jen vlastník (chmod 600), jsou v něm tajné kanály.
sft_save_config() {
    mkdir -p "$SFT_CONFIG_DIR" || return 1
    local tmp="$SFT_CONFIG.tmp.$$"
    (
        umask 077
        {
            echo "# Snowflake Proxy Tools — $(t "nastavení" "settings")"
            echo "# $(t "Měň radši v dashboardu (klávesa N). Kanály a token jsou TAJNÉ." \
                      "Better change it in the dashboard (key N). Topics and token are SECRET.")"
            printf 'REFRESH=%s\n' "$REFRESH"
            printf 'NTFY_ENABLED=%s\n' "$NTFY_ENABLED"
            printf 'NTFY_SERVER=%s\n' "$NTFY_SERVER"
            printf 'NTFY_TOPICS="%s"\n' "$NTFY_TOPICS"
            printf 'NTFY_TOKEN="%s"\n' "$NTFY_TOKEN"
            printf 'NTFY_INTERVAL_MIN=%s\n' "$NTFY_INTERVAL_MIN"
            printf 'NTFY_ALERT_DOWN=%s\n' "$NTFY_ALERT_DOWN"
            printf 'UI_LANG=%s\n' "$UI_LANG"
        } > "$tmp"
    ) && mv "$tmp" "$SFT_CONFIG" && chmod 600 "$SFT_CONFIG"
}

# Topic ntfy smí mít jen písmena, číslice, _ a -, nejvýš 64 znaků.
sft_valid_topic() { [[ "$1" =~ ^[A-Za-z0-9_-]{1,64}$ ]]; }
sft_valid_server() { [[ "$1" =~ ^https?://[A-Za-z0-9.-]+(:[0-9]+)?(/[A-Za-z0-9._~/-]*)?$ ]]; }

# Zamaskuje tajný text: "abcdef123" -> "abc•••"
sft_mask() { local s=$1; [ ${#s} -le 3 ] && printf '•••' || printf '%s•••' "${s:0:3}"; }

# Lidský popis intervalu v sekundách/minutách
sft_human_secs() {
    local s=$1
    if [ "$s" -lt 60 ]; then t "každých $s s" "every $s s"
    elif [ "$s" -eq 60 ]; then t "každou minutu" "every minute"
    elif [ $((s % 60)) -eq 0 ]; then t "každých $((s / 60)) min" "every $((s / 60)) min"
    else t "každých $s s" "every $s s"; fi
}
sft_human_mins() {
    local m=$1
    if [ "$m" -lt 60 ]; then t "každých $m min" "every $m min"
    elif [ "$m" -eq 60 ]; then t "každou hodinu" "every hour"
    elif [ $((m % 60)) -eq 0 ]; then t "každé $((m / 60)) h" "every $((m / 60)) h"
    else t "každých $m min" "every $m min"; fi
}

# Nastaví, jak často časovač posílá oznámení (doplněk k časovači).
sft_apply_notify_interval() {
    local d="$SFT_UNIT_DIR/snowflake-notify.timer.d"
    mkdir -p "$d" || return 1
    # Prázdné „OnUnitActiveSec=“ smaže VŠECHNA pravidla časovače (i OnActiveSec),
    # proto se pojistka 5 min po spuštění musí přidat znovu.
    # An empty assignment resets ALL timer rules, so OnActiveSec is re-added.
    printf '# %s\n[Timer]\nOnUnitActiveSec=\nOnActiveSec=5min\nOnUnitActiveSec=%smin\n' \
        "$(t "Vytváří Snowflake Proxy Tools, měň v dashboardu." "Made by Snowflake Proxy Tools, change it in the dashboard.")" \
        "$NTFY_INTERVAL_MIN" > "$d/10-interval.conf"
    systemctl --user daemon-reload 2>/dev/null
    if [ "$NTFY_ENABLED" = yes ]; then
        systemctl --user enable --now snowflake-notify.timer >/dev/null 2>&1
        systemctl --user restart snowflake-notify.timer >/dev/null 2>&1
        # posluchač povelů „triggered“ (restart, ať vezme nové kanály)
        systemctl --user enable snowflake-listen.service >/dev/null 2>&1
        systemctl --user restart snowflake-listen.service >/dev/null 2>&1
    else
        systemctl --user disable --now snowflake-notify.timer >/dev/null 2>&1
        systemctl --user disable --now snowflake-listen.service >/dev/null 2>&1
    fi
    return 0
}

# ── Statistiky / statistics ──────────────────────────────────────────────
# Čte jen jednu kopii každého řádku (ten, který zapsal podman).
sft_journal() { journalctl --user -u "$SFT_UNIT" _COMM=podman --no-pager "$@" 2>/dev/null; }

# Spočítá statistiky z logu. Výstup: řádky "klíč<TAB>hodnota", události "ev<TAB>…".
# Parametry: $1 = od kdy číst (epoch, prázdné = celá historie)
# Proměnné: SFT_BASE_TC/TD/TU/NAT = součty starší historie (viz sft_load_base)
sft_stats() {
    local since_arg=() now midnight
    [ -n "${1:-}" ] && since_arg=(--since "@$1")
    now=$(date +%s)
    midnight=$(date -d "today 00:00" +%s)
    sft_journal -o short-unix "${since_arg[@]}" \
    | LC_ALL=C awk -v now="$now" -v midnight="$midnight" \
        -v btc="${SFT_BASE_TC:-0}" -v btd="${SFT_BASE_TD:-0}" -v btu="${SFT_BASE_TU:-0}" \
        -v nat="${SFT_BASE_NAT:-}" '
    function mb(v, u) { if (u == "KB") return v / 1024; if (u == "MB") return v; if (u == "GB") return v * 1024; return 0 }
    function amount(s, arrow,   a) {
        if (match(s, arrow " [0-9.]+ [KMG]B")) { split(substr(s, RSTART, RLENGTH), a, " "); return mb(a[2] + 0, a[3]) }
        return 0
    }
    {
        t = $1 + 0
        msg = $0
        sub(/^[^ ]+ [^ ]+ [^ ]+ /, "", msg)   # pryč "čas stroj podman[pid]:"
        sub(/^[0-9][0-9][0-9][0-9]\/[0-9][0-9]\/[0-9][0-9] [0-9][0-9]:[0-9][0-9]:[0-9][0-9] /, "", msg)
        if (msg ~ /there were [0-9]+ completed/) {
            n = msg; sub(/.*there were /, "", n); n = n + 0
            d = amount(msg, "↓"); u = amount(msg, "↑")
            tc += n; td += d; tu += u
            if (t >= now - 3600)   h1 += n
            if (t >= now - 21600)  h6 += n
            if (t >= midnight)   { dc += n; dd += d; du += u }
            if (t >= now - 604800) wk += n
            ns++; rc[ns % 10] = n; rd[ns % 10] = d; ru[ns % 10] = u
            last = msg
        }
        # NAT: poslední zjištění od posledního startu (podle pořadí, ne času:
        # po studeném startu bez baterie CMOS mají první řádky špatný čas)
        if (msg ~ /Proxy starting/) nat = ""
        if (msg ~ /NAT type:/) { nat = msg; sub(/.*NAT type: /, "", nat); sub(/ .*/, "", nat) }
        if (msg ~ /Proxy starting|NAT type|there were|[Ee]rror/) { ne++; evt[ne % 5] = t; evm[ne % 5] = msg }
    }
    END {
        for (i in rc) { c10 += rc[i]; d10 += rd[i]; u10 += ru[i] }
        tc += btc; td += btd; tu += btu
        sub(/^In the last /, "", last)
        printf "last\t%s\nnat\t%s\n", last, nat
        printf "c10\t%d\nd10\t%.1f\nu10\t%.1f\n", c10, d10, u10
        printf "h1\t%d\nh6\t%d\ndc\t%d\ndd\t%.1f\ndu\t%.1f\nwk\t%d\n", h1, h6, dc, dd, du, wk
        printf "tc\t%d\ntd\t%.1f\ntu\t%.1f\n", tc, td, tu
        for (i = ne - 4; i <= ne; i++) if (i > 0) printf "ev\t%s  %s\n", strftime("%d.%m. %H:%M", int(evt[i % 5])), evm[i % 5]
    }'
}

# Sečte starší historii (do $1 epoch) jednou, ať se pak čte jen novější část.
sft_load_base() {
    local until=$1
    read -r SFT_BASE_TC SFT_BASE_TD SFT_BASE_TU SFT_BASE_NAT < <(
        sft_journal -o cat --until "@$until" \
        | LC_ALL=C awk '
        function mb(v, u) { if (u == "KB") return v / 1024; if (u == "MB") return v; if (u == "GB") return v * 1024; return 0 }
        function amount(s, arrow,   a) {
            if (match(s, arrow " [0-9.]+ [KMG]B")) { split(substr(s, RSTART, RLENGTH), a, " "); return mb(a[2] + 0, a[3]) }
            return 0
        }
        /there were [0-9]+ completed/ { n = $0; sub(/.*there were /, "", n); tc += n + 0; td += amount($0, "↓"); tu += amount($0, "↑") }
        /Proxy starting/ { nat = "" }
        /NAT type:/ { nat = $0; sub(/.*NAT type: /, "", nat); sub(/ .*/, "", nat) }
        END { printf "%d %.3f %.3f %s\n", tc, td, tu, nat }')
}

# Uptime služby podle času od startu počítače (nezmate ho špatné hodiny).
# Vypíše sekundy, nebo -1, když služba neběží.
sft_uptime_secs() {
    local mono up
    mono=$(systemctl --user show "$SFT_UNIT" -p ActiveEnterTimestampMonotonic --value 2>/dev/null)
    up=$(cut -d. -f1 /proc/uptime)
    if [ "$(systemctl --user is-active "$SFT_UNIT" 2>/dev/null)" = active ] \
       && [[ "$mono" =~ ^[0-9]+$ ]] && [ "$mono" -gt 0 ]; then
        echo $(( up - mono / 1000000 ))
    else
        echo -1
    fi
}

sft_fmt_dur() { local s=$1; echo "$((s / 86400))d $(( (s % 86400) / 3600 ))h $(( (s % 3600) / 60 ))m $((s % 60))s"; }

# ── Dialogy / dialogs ────────────────────────────────────────────────────
# Grafická okna přes kdialog (KDE) nebo zenity (GNOME, Xfce, Cinnamon),
# jinak otázky v terminálu.
sft_pick_ui() {
    SFT_UI=terminal
    if [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] && [ -z "${SFT_FORCE_TERMINAL:-}" ]; then
        if command -v kdialog >/dev/null 2>&1; then SFT_UI=kdialog
        elif command -v zenity >/dev/null 2>&1; then SFT_UI=zenity; fi
    fi
}

SFT_TITLE="Snowflake Proxy Tools"

# ano/ne otázka; návratový kód 0 = ano
ui_yesno() {
    case "$SFT_UI" in
        kdialog) kdialog --title "$SFT_TITLE" --yesno "$1" ;;
        zenity)  zenity --question --title "$SFT_TITLE" --width 420 --text "$1" ;;
        *)
            local a
            while true; do
                printf '\n%s [%s] ' "$1" "$(t "a/n" "y/n")"
                read -r a || return 1
                case "$a" in a|A|ano|y|Y|yes) return 0 ;; n|N|ne|no) return 1 ;; esac
            done ;;
    esac
}

# zadání textu; $1 otázka, $2 výchozí hodnota. Výsledek vypíše na stdout.
ui_input() {
    case "$SFT_UI" in
        kdialog) kdialog --title "$SFT_TITLE" --inputbox "$1" "${2:-}" ;;
        zenity)  zenity --entry --title "$SFT_TITLE" --width 420 --text "$1" --entry-text "${2:-}" ;;
        *)
            local a
            printf '\n%s\n> ' "$1" >&2
            read -r a || return 1
            printf '%s' "${a:-${2:-}}" ;;
    esac
}

ui_info() {
    case "$SFT_UI" in
        kdialog) kdialog --title "$SFT_TITLE" --msgbox "$1" ;;
        zenity)  zenity --info --title "$SFT_TITLE" --width 420 --text "$1" ;;
        *)       printf '\n%s\n' "$1" ;;
    esac
}

ui_error() {
    case "$SFT_UI" in
        kdialog) kdialog --title "$SFT_TITLE" --error "$1" ;;
        zenity)  zenity --error --title "$SFT_TITLE" --width 420 --text "$1" ;;
        *)       printf '\n!!! %s\n' "$1" >&2 ;;
    esac
}

# ── Klávesy / keys ───────────────────────────────────────────────────────
# Přečte jednu klávesu. Rozumí i numerické klávesnici, šipkám a PgUp/PgDn,
# které terminál posílá jako víc znaků (Esc + …). Samotný Esc vrátí "ESC".
# $1 = čekání v sekundách (prázdné = bez omezení). Nic nezmáčknuto = návratový kód 1.
read_key() {
    local k c seq=""
    if [ -n "${1:-}" ]; then IFS= read -rsn1 -t "$1" k || return 1
    else IFS= read -rsn1 k || return 1; fi
    if [ "$k" = $'\e' ]; then
        while IFS= read -rsn1 -t 0.05 c; do
            seq+=$c
            [ "$seq" = "[" ] || [ "$seq" = "O" ] && continue
            [[ "$c" == [A-Za-z~] ]] && break
        done
        case "$seq" in
            Op) k=0 ;; Oq) k=1 ;; Or) k=2 ;; Os) k=3 ;; Ot) k=4 ;;
            Ou) k=5 ;; Ov) k=6 ;; Ow) k=7 ;; Ox) k=8 ;; Oy) k=9 ;;
            OM) k=ENTER ;; '[A'|OA) k=UP ;; '[B'|OB) k=DOWN ;;
            '[5~') k=PGUP ;; '[6~') k=PGDN ;; '[H'|OH|'[1~') k=HOME ;; '[F'|OF|'[4~') k=END ;;
            "") k=ESC ;;
            *)  k=OTHER ;;
        esac
    elif [ -z "$k" ]; then
        k=ENTER
    fi
    printf '%s' "$k"
}

# Vypne vypisování zmáčknutých kláves do okna (jinak by třeba kolečko myši
# nebo šipky psaly do obrazovky nesmysly). sft_tty_restore vrátí původní stav.
sft_tty_quiet() {
    [ -t 0 ] || return 0
    [ -n "${SFT_STTY:-}" ] || SFT_STTY=$(stty -g 2>/dev/null)
    stty -echo 2>/dev/null
}
sft_tty_restore() { [ -n "${SFT_STTY:-}" ] && stty "$SFT_STTY" 2>/dev/null; return 0; }

# ── NAT ──────────────────────────────────────────────────────────────────
# Lidské vysvětlení typu NAT, který hlásí Snowflake. $1 = typ
sft_nat_explain() {
    case "$1" in
        unrestricted) t "unrestricted = nejlepší stav, proxy se dá spojit s kýmkoliv. Bývá hlavně na serverech s veřejnou IP." \
                        "unrestricted = best case, anyone can connect to the proxy. Usually only on servers with a public IP." ;;
        moderate)     t "moderate = mezistupeň mezi restricted a unrestricted (hlásí ho novější verze Snowflake). Proxy pomáhá, jen ne úplně všem. Nic se neděje." \
                        "moderate = an in-between level (reported by newer Snowflake versions). The proxy helps, just not everyone. Nothing is wrong." ;;
        restricted)   t "restricted = běžný stav doma a na mobilním internetu (NAT u operátora nebo routeru). Proxy pomáhá dál, jen dostává méně lidí." \
                        "restricted = normal at home and on mobile internet (NAT at the provider or router). The proxy still helps, it just gets fewer people." ;;
        unknown|"")   t "unknown = Snowflake typ zatím nezjistil (krátce po startu), nebo se mu test nepovedl. Když to trvá dlouho, zkus diagnostiku (T)." \
                        "unknown = Snowflake has not detected the type yet (just after start) or the test failed. If it lasts, run the diagnostics (T)." ;;
        *)            t "$1 = typ, který tenhle nástroj nezná. Nejspíš nová verze Snowflake." \
                        "$1 = a type this tool does not know, probably a newer Snowflake version." ;;
    esac
}

# Výběr jazyka (dvojjazyčně). $1 = výchozí jazyk (cs/en).
# Návratový kód 0 = čeština, 1 = angličtina.
ui_lang_choice() {
    local def=${1:-cs} text="Vyber jazyk / Choose language"
    case "$SFT_UI" in
        kdialog) kdialog --title "$SFT_TITLE" --yes-label "Čeština" --no-label "English" --yesno "$text" ;;
        zenity)  zenity --question --title "$SFT_TITLE" --ok-label "Čeština" --cancel-label "English" --text "$text" ;;
        *)
            local a
            printf '\n%s\n  [1] Čeština\n  [2] English\n> ' "$text"
            read -r a
            case "$a" in 1) return 0 ;; 2) return 1 ;; *) [ "$def" = cs ] ;; esac ;;
    esac
}

# krátké oznámení, které nečeká na kliknutí
ui_note() {
    case "$SFT_UI" in
        kdialog) kdialog --title "$SFT_TITLE" --passivepopup "$1" 5 2>/dev/null & ;;
        zenity)  command -v notify-send >/dev/null && notify-send "$SFT_TITLE" "$1" ;;
        *)       printf '… %s\n' "$1" ;;
    esac
    return 0
}

# ── Plocha / desktop ─────────────────────────────────────────────────────
sft_desktop_dir() {
    local d
    d=$(xdg-user-dir DESKTOP 2>/dev/null)
    [ -n "$d" ] && [ "$d" != "$HOME" ] || d="$HOME/Desktop"
    printf '%s' "$d"
}

# Najde terminál a vypíše řádek Exec= pro spouštěč dashboardu.
# Když žádný známý terminál není, použije Terminal=true (otevře výchozí terminál).
# V Konsoli bez posuvníku a bez modrého pruhu u odrolovaných řádků.
KONSOLE_OPTS="--hide-menubar --hide-tabbar -p ScrollBarPosition=2 -p HighlightScrolledLines=false"
sft_launcher_exec() {
    local cmd="$SFT_BIN_DIR/snowflake-dashboard"
    if command -v konsole >/dev/null 2>&1 && [ "${XDG_CURRENT_DESKTOP:-}" = KDE ]; then
        echo "Exec=konsole $KONSOLE_OPTS -e $cmd"; echo "Terminal=false"
    elif command -v xfce4-terminal >/dev/null 2>&1; then
        echo "Exec=xfce4-terminal --title \"Snowflake\" --hide-menubar --hide-scrollbar --geometry 90x38 -x $cmd"; echo "Terminal=false"
    elif command -v gnome-terminal >/dev/null 2>&1; then
        echo "Exec=gnome-terminal --geometry=90x38 -- $cmd"; echo "Terminal=false"
    elif command -v konsole >/dev/null 2>&1; then
        echo "Exec=konsole $KONSOLE_OPTS -e $cmd"; echo "Terminal=false"
    else
        echo "Exec=$cmd"; echo "Terminal=true"
    fi
}

# Zapíše spouštěč (.desktop). $1 = cílový soubor
sft_write_launcher() {
    local f=$1
    {
        echo "[Desktop Entry]"
        echo "Type=Application"
        echo "Name=Snowflake Dashboard"
        echo "Comment=$(t "Živý přehled Snowflake proxy" "Live overview of the Snowflake proxy")"
        sft_launcher_exec
        echo "Icon=$SFT_DATA_DIR/icons/snowflake-dashboard.svg"
        echo "Categories=Network;"
        echo "X-SnowflakeProxyTools=1"
    } > "$f"
}

# Ikona na plochu: připraví ji celou pod skrytým jménem a pak přesune,
# ať ji správce plochy uvidí rovnou hotovou a důvěryhodnou.
sft_desktop_icon() {
    local dir target tmp sum
    dir=$(sft_desktop_dir)
    mkdir -p "$dir" || return 1
    target="$dir/snowflake-dashboard.desktop"
    tmp="$dir/.snowflake-dashboard.desktop.tmp"
    sft_write_launcher "$tmp" || return 1
    chmod 755 "$tmp"
    if command -v gio >/dev/null 2>&1; then
        gio set "$tmp" metadata::trusted true 2>/dev/null          # GNOME, Cinnamon
        sum=$(sha256sum "$tmp" | cut -d' ' -f1)
        gio set -t string "$tmp" metadata::xfce-exe-checksum "$sum" 2>/dev/null   # Xfce
        gio move -T "$tmp" "$target" 2>/dev/null || mv -f "$tmp" "$target"
    else
        mv -f "$tmp" "$target"
    fi
}
