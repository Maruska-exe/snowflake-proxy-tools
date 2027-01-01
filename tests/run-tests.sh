#!/bin/bash
# run-tests.sh — testy s falešnými programy / tests with fake programs
#
# Nic skutečného nespouští: kdialog, systemctl, loginctl, podman, journalctl,
# curl, gio a další jsou nahrazené falešnými skripty, které jen zapisují,
# co by se stalo. Všechno běží v dočasné složce místo domovské.
#
# Spuštění / run:   bash tests/run-tests.sh

set -u
REPO=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
ROOT=$(mktemp -d "${TMPDIR:-/tmp}/sft-test.XXXXXX")
PASS=0; FAIL=0

ok()   { PASS=$((PASS + 1)); printf '  \033[32m✔\033[0m %s\n' "$1"; }
bad()  { FAIL=$((FAIL + 1)); printf '  \033[31m✘ %s\033[0m\n' "$1"; }
check() { local desc=$1; shift; if "$@" >/dev/null 2>&1; then ok "$desc"; else bad "$desc"; fi; }
section() { printf '\n\033[1m== %s\033[0m\n' "$1"; }

# ── falešné programy / fake programs ─────────────────────────────────────
FAKE="$ROOT/fakebin"; mkdir -p "$FAKE"
mk() { cat > "$FAKE/$1"; chmod +x "$FAKE/$1"; }

# kdialog: odpovědi bere postupně ze souboru $ANSWERS (yes/no/text)
mk kdialog <<'EOF'
#!/bin/bash
echo "kdialog $*" >> "$CALLS"
pop() { local l; l=$(head -n 1 "$ANSWERS"); sed -i '1d' "$ANSWERS"; printf '%s' "$l"; }
for a in "$@"; do case "$a" in
  --yesno) [ "$(pop)" = yes ]; exit ;;
  --inputbox|--menu|--combobox|--password) v=$(pop); [ "$v" = CANCEL ] && exit 1; printf '%s' "$v"; exit 0 ;;
  --msgbox|--error|--textbox) shift; echo "okno: $*" >> "$CALLS"; exit 0 ;;
  --passivepopup) exit 0 ;;
esac; done
EOF
mk systemctl <<'EOF'
#!/bin/bash
echo "systemctl $*" >> "$CALLS"
case "$*" in
  *show-environment*) exit 0 ;;
  *is-active*) echo "${FAKE_ACTIVE:-active}"; [ "${FAKE_ACTIVE:-active}" = active ] ;;
  *ActiveEnterTimestampMonotonic*) echo 100000000 ;;
esac
exit 0
EOF
mk loginctl <<'EOF'
#!/bin/bash
echo "loginctl $*" >> "$CALLS"
case "$*" in *show-user*) echo "${FAKE_LINGER:-no}" ;; esac
exit 0
EOF
mk podman <<'EOF'
#!/bin/bash
echo "podman $*" >> "$CALLS"
case "$1 $2" in
  "ps --filter") [ "${FAKE_ACTIVE:-active}" = active ] && echo "Up 5 minutes" ;;
  "image inspect") echo "2026-12-17T10:00:00Z" ;;
esac
exit 0
EOF
# journalctl: čte $JOURNAL ("epoch stroj podman[1]: zpráva"), umí --since/--until @epoch a -o cat
mk journalctl <<'EOF'
#!/bin/bash
mode=all; B=0; fmt=unix; prev=""
for a in "$@"; do
  case "$prev" in --until) mode=until; B=${a#@} ;; --since) mode=since; B=${a#@} ;; -o) [ "$a" = cat ] && fmt=cat ;; esac
  prev=$a
done
[ -f "${JOURNAL:-}" ] || exit 0
while read -r ts rest; do
  e=${ts%%.*}
  [ "$mode" = until ] && [ "$e" -ge "$B" ] && continue
  [ "$mode" = since ] && [ "$e" -lt "$B" ] && continue
  if [ "$fmt" = cat ]; then echo "${rest#* * }"; else echo "$ts $rest"; fi
done < "$JOURNAL"
EOF
# curl: zapíše parametry a obsah konfigurace (-K) zvlášť, ať jde ověřit, že tajné věci nejsou v parametrech
mk curl <<'EOF'
#!/bin/bash
echo "curl-argv $*" >> "$CALLS"
prev=""
for a in "$@"; do
  [ "$prev" = -K ] && sed 's/^/curl-config /' "$a" >> "$CALLS"
  prev=$a
done
# -N = poslouchání proudu zpráv: vypíše $FAKE_STREAM a skončí (jako spadlé spojení)
if [[ " $* " == *" -N "* ]]; then
  [ -n "${FAKE_STREAM:-}" ] && cat "$FAKE_STREAM"
  [ -n "${FAKE_CURL_ERR:-}" ] && echo "$FAKE_CURL_ERR" >&2
  # mrtvé spojení: nic nepošle a visí
  [ -n "${FAKE_STREAM_HANG:-}" ] && { echo "$$" > "$T/curl.pid"; sleep "$FAKE_STREAM_HANG"; }
  exit "${FAKE_CURL_RC:-0}"
fi
echo "curl-data $(cat)" >> "$CALLS"
[[ " $* " == *" -w "* ]] && [ "${FAKE_CURL_RC:-0}" = 0 ] && printf '200 0.123456'
exit "${FAKE_CURL_RC:-0}"
EOF
mk gio <<'EOF'
#!/bin/bash
echo "gio $*" >> "$CALLS"
if [ "$1" = move ]; then shift; [ "$1" = -T ] && shift; mv "$1" "$2"; fi
exit 0
EOF
mk xdg-user-dir <<'EOF'
#!/bin/bash
echo "$HOME/Plocha"
EOF
mk konsole <<'EOF'
#!/bin/bash
echo "konsole $*" >> "$CALLS"
EOF
mk hostname <<'EOF'
#!/bin/bash
echo testpc
EOF
mk tput <<'EOF'
#!/bin/bash
exit 0
EOF
mk clear <<'EOF'
#!/bin/bash
exit 0
EOF
mk notify-send <<'EOF'
#!/bin/bash
exit 0
EOF
# python3: jen pro "snowflake-tray --check"; výsledek řídí FAKE_TRAY
mk python3 <<'EOF'
#!/bin/bash
echo "python3 $*" >> "$CALLS"
for a in "$@"; do [ "$a" = --check ] && { [ "${FAKE_TRAY:-no}" = yes ]; exit; }; done
exit 0
EOF
mk getent <<'EOF'
#!/bin/bash
echo "1.2.3.4 $2"
EOF
mk timedatectl <<'EOF'
#!/bin/bash
echo yes
EOF
mk ip <<'EOF'
#!/bin/bash
case "$*" in *route*) echo "default via 10.0.0.1 dev wlan0" ;; *addr*) echo "wlan0 UP 10.0.0.5/24" ;; esac
EOF
mk pkill <<'EOF'
#!/bin/bash
echo "pkill $*" >> "$CALLS"
EOF

# nové prostředí pro každý test / fresh environment per test
newenv() {
    T="$ROOT/$1"; mkdir -p "$T/home/Plocha"
    export HOME="$T/home" CALLS="$T/calls" ANSWERS="$T/answers" JOURNAL="$T/journal"
    export XDG_CONFIG_HOME="$HOME/.config" XDG_DATA_HOME="$HOME/.local/share" XDG_STATE_HOME="$HOME/.local/state"
    export PATH="$FAKE:/usr/bin:/bin" DISPLAY=:0 XDG_CURRENT_DESKTOP=KDE LANG=cs_CZ.UTF-8 USER=tester
    export SFT_NO_WIZARD=1   # instalační okno (GTK) se tu netestuje, jen jeho zadní část --apply
    unset SFT_FORCE_TERMINAL FAKE_ACTIVE FAKE_LINGER FAKE_CURL_RC FAKE_TRAY
    : > "$CALLS"; : > "$ANSWERS"
}
answers() { printf '%s\n' "$@" > "$ANSWERS"; }
has_call() { grep -qF -- "$1" "$CALLS"; }
no_call()  { ! grep -qF -- "$1" "$CALLS"; }
cfg() { grep -q "^$1" "$HOME/.config/snowflake-proxy-tools/config"; }
now=$(date +%s)
journal_fixture() {
    {
        echo "$((now - 20 * 86400)).1 pc podman[1]: 2026/12/11 10:00:00 In the last 1m0s, there were 100 completed successful connections. Traffic Relayed ↓ 10 GB (1.00 KB/s), ↑ 1024 KB (0.10 KB/s)."
        echo "$((now - 20 * 86400 + 5)).1 pc podman[1]: 2026/12/11 10:00:05 NAT type: restricted"
        echo "$((now - 300)).1 pc podman[1]: 2027/01/01 00:00:00 Proxy starting"
        echo "$((now - 290)).1 pc podman[1]: 2027/01/01 00:00:10 NAT type: unrestricted"
        echo "$((now - 120)).1 pc podman[1]: 2027/01/01 00:03:00 In the last 1m0s, there were 2 completed successful connections. Traffic Relayed ↓ 1 GB (1.00 KB/s), ↑ 512 KB (0.10 KB/s)."
        echo "$((now - 60)).1 pc podman[1]: 2027/01/01 00:04:00 In the last 1m0s, there were 1 completed successful connections. Traffic Relayed ↓ 0 KB (0.00 KB/s), ↑ 0 KB (0.00 KB/s)."
    } > "$JOURNAL"
}

# ── T1: čistá instalace / fresh install ──────────────────────────────────
section "T1 čistá instalace, všechno ano"
newenv t1
export FAKE_TRAY=yes
answers yes yes yes yes yes yes "tajny_kanal_123" yes yes
bash "$REPO/install.sh" > "$T/out" 2>&1
I="$HOME/.local"
check "příkazy nainstalované a spustitelné" test -x "$I/bin/snowflake-dashboard" -a -x "$I/bin/snowflake-notify" -a -x "$I/bin/snowflake-wait-time" -a -x "$I/bin/snowflake-diagnose" -a -x "$I/bin/snowflake-tray"
check "ikona v liště: spouštění po přihlášení" grep -q "^Exec=$I/bin/snowflake-tray" "$HOME/.config/autostart/snowflake-tray.desktop"
check "ikona v liště: spuštěná hned" has_call "python3 $I/bin/snowflake-tray"
check "knihovna, ikona, odinstalátor" test -f "$I/share/snowflake-proxy-tools/lib/snowflake-common.sh" -a -f "$I/share/snowflake-proxy-tools/icons/snowflake-dashboard.svg" -a -x "$I/share/snowflake-proxy-tools/uninstall.sh"
check "služba má doplněnou cestu k podmanu" grep -q "^ExecStart=$FAKE/podman run" "$HOME/.config/systemd/user/snowflake-proxy.service"
check "zastavení (kód 143) se nebere jako pád" grep -q "^SuccessExitStatus=143" "$HOME/.config/systemd/user/snowflake-proxy.service"
check "ve službě nezůstal zástupný text @PODMAN@" bash -c "! grep -q @PODMAN@ '$HOME/.config/systemd/user/'*"
check "spouštěč v menu" grep -q "^Exec=konsole .* -e $I/bin/snowflake-dashboard" "$I/share/applications/snowflake-dashboard.desktop"
check "Konsole bez posuvníku a modrého pruhu" bash -c 'grep -q ScrollBarPosition=2 "$1" && grep -q HighlightScrolledLines=false "$1"' _ "$I/share/applications/snowflake-dashboard.desktop"
check "ikona na ploše, spustitelná, se značkou" bash -c "test -x '$HOME/Plocha/snowflake-dashboard.desktop' && grep -q X-SnowflakeProxyTools=1 '$HOME/Plocha/snowflake-dashboard.desktop'"
check "nastavení jen pro vlastníka (600)" test "$(stat -c %a "$HOME/.config/snowflake-proxy-tools/config")" = 600
check "kanál uložen a oznámení zapnutá" bash -c "grep -q 'NTFY_TOPICS=\"tajny_kanal_123\"' '$HOME/.config/snowflake-proxy-tools/config' && grep -q NTFY_ENABLED=yes '$HOME/.config/snowflake-proxy-tools/config'"
check "zapnuto spouštění po startu" has_call "systemctl --user enable snowflake-proxy.service"
check "zapnut linger" has_call "loginctl enable-linger tester"
check "zapnut časovač oznámení" has_call "systemctl --user enable --now snowflake-notify.timer"
check "zapnut posluchač povelů" bash -c "grep -qF 'systemctl --user enable snowflake-listen.service' '$CALLS' && test -f '$HOME/.config/systemd/user/snowflake-listen.service' && test -x '$I/bin/snowflake-listen'"
check "interval oznámení 30 min" grep -q "OnUnitActiveSec=30min" "$HOME/.config/systemd/user/snowflake-notify.timer.d/10-interval.conf"
check "časovač má pojistku po (re)startu (OnActiveSec)" grep -q "^OnActiveSec=5min" "$HOME/.config/systemd/user/snowflake-notify.timer"
check "pojistka přežije doplněk s intervalem (ten pravidla maže)" bash -c "sed -n '/^OnUnitActiveSec=\$/,\$p' '$HOME/.config/systemd/user/snowflake-notify.timer.d/10-interval.conf' | grep -q '^OnActiveSec=5min'"
check "zkušební oznámení: adresa s kanálem v konfiguraci curl" has_call 'curl-config url = "https://ntfy.sh/tajny_kanal_123"'
check "kanál NENÍ v parametrech curl" bash -c "! grep '^curl-argv' '$CALLS' | grep -q tajny_kanal_123"
check "Snowflake spuštěn" has_call "systemctl --user restart snowflake-proxy.service"
check "stav: linger zapnul instalátor" grep -q LINGER_BY_US=yes "$I/share/snowflake-proxy-tools/state"
check "záznam instalace neobsahuje kanál" bash -c "! grep -q tajny_kanal_123 '$I/share/snowflake-proxy-tools/install.log'"
check "žádná otázka nezbyla nepoužitá" test ! -s "$ANSWERS"

# ── T4: odinstalace po T1 / uninstall ────────────────────────────────────
section "T4 odinstalace (nastavení smazat, obraz nechat)"
: > "$CALLS"
answers yes no no
bash "$I/share/snowflake-proxy-tools/uninstall.sh" > "$T/out-un" 2>&1
check "příkazy smazané" test ! -e "$I/bin/snowflake-dashboard" -a ! -e "$I/bin/snowflake-notify" -a ! -e "$I/bin/snowflake-wait-time"
check "služby smazané" test ! -e "$HOME/.config/systemd/user/snowflake-proxy.service" -a ! -e "$HOME/.config/systemd/user/snowflake-notify.timer"
check "služby zastavené" has_call "systemctl --user disable --now snowflake-proxy.service"
check "ikona na ploše i v menu pryč" test ! -e "$HOME/Plocha/snowflake-dashboard.desktop" -a ! -e "$I/share/applications/snowflake-dashboard.desktop"
check "ikona v liště pryč a ukončená" bash -c "test ! -e '$HOME/.config/autostart/snowflake-tray.desktop' && grep -q 'pkill -f $I/bin/snowflake-tray' '$CALLS'"
check "nastavení smazané" test ! -e "$HOME/.config/snowflake-proxy-tools/config"
check "linger vypnut (zapnul ho instalátor)" has_call "loginctl disable-linger tester"
check "obraz Snowflake nesmazán" no_call "podman rmi"
check "záznam instalace zůstal" test -f "$I/share/snowflake-proxy-tools/install.log"

# ── T2: upgrade ze staré verze / upgrade from old layout ─────────────────
section "T2 upgrade ze staré ruční verze"
newenv t2
export FAKE_LINGER=yes
mkdir -p "$HOME/.local/bin" "$HOME/.config/systemd/user/snowflake-proxy.service.d"
for f in snowflake-live snowflake-stats snowflake-notify snowflake-wait-time; do echo "stary $f" > "$HOME/.local/bin/$f"; done
echo "stary_kanal_42" > "$HOME/.snowflake-ntfy-topic"
echo "[Service]" > "$HOME/.config/systemd/user/snowflake-proxy.service"
echo "stary" > "$HOME/.config/systemd/user/snowflake-proxy.service.d/10-wait-time.conf"
echo "stary" > "$HOME/.config/systemd/user/snowflake-notify.timer"
echo "stara ikona" > "$HOME/Plocha/snowflake-dashboard.desktop"
answers yes yes yes yes yes yes no
bash "$REPO/install.sh" > "$T/out" 2>&1
B=$(ls -d "$HOME/.local/share/snowflake-proxy-tools"/backup-* 2>/dev/null | head -n 1)
check "vznikla záloha" test -d "$B"
check "záloha obsahuje staré příkazy" test -f "$B/.local/bin/snowflake-live" -a -f "$B/.local/bin/snowflake-notify"
check "záloha obsahuje starý kanál a službu" test -f "$B/.snowflake-ntfy-topic" -a -f "$B/.config/systemd/user/snowflake-proxy.service"
check "záloha obsahuje starou ikonu" grep -q "stara ikona" "$B/Plocha/snowflake-dashboard.desktop"
check "starý kanál převzatý do nastavení" grep -q 'NTFY_TOPICS="stary_kanal_42"' "$HOME/.config/snowflake-proxy-tools/config"
check "staré soubory uklizené" test ! -e "$HOME/.local/bin/snowflake-live" -a ! -e "$HOME/.local/bin/snowflake-stats" -a ! -e "$HOME/.snowflake-ntfy-topic"
check "starý doplněk služby odebraný" test ! -e "$HOME/.config/systemd/user/snowflake-proxy.service.d/10-wait-time.conf"
check "nová služba místo staré" grep -q "snowflake-wait-time" "$HOME/.config/systemd/user/snowflake-proxy.service"
check "nová ikona místo staré" grep -q X-SnowflakeProxyTools=1 "$HOME/Plocha/snowflake-dashboard.desktop"
check "bez knihovny pro lištu: otázka se nepoložila, nic se nespustilo" test ! -e "$HOME/.config/autostart/snowflake-tray.desktop"
check "linger už byl zapnutý: instalátor ho nezapínal" bash -c "no() { ! grep -qF 'loginctl enable-linger' '$CALLS'; }; no && grep -q LINGER_BY_US=no '$HOME/.local/share/snowflake-proxy-tools/state'"
check "Snowflake se nerestartoval (odpověď ne)" no_call "systemctl --user restart snowflake-proxy.service"
check "kanál není v záznamu instalace" bash -c "! grep -q stary_kanal_42 '$HOME/.local/share/snowflake-proxy-tools/install.log'"
check "žádná otázka nezbyla nepoužitá" test ! -s "$ANSWERS"

# ── T3: odmítnutí hned na začátku / decline ──────────────────────────────
section "T3 odmítnutí na začátku"
newenv t3
answers yes no
bash "$REPO/install.sh" > "$T/out" 2>&1
check "nic se nenainstalovalo" test ! -e "$HOME/.local/bin/snowflake-dashboard" -a ! -e "$HOME/.config/snowflake-proxy-tools"

# ── T5: cizí ikona se stejným jménem / foreign icon ──────────────────────
section "T5 odinstalace nesmaže cizí soubor se stejným jménem"
newenv t5
answers yes yes no no no no
bash "$REPO/install.sh" > "$T/out" 2>&1
echo "[Desktop Entry]
Name=moje vlastni" > "$HOME/Plocha/snowflake-dashboard.desktop"
answers yes yes no
bash "$HOME/.local/share/snowflake-proxy-tools/uninstall.sh" > "$T/out-un" 2>&1
check "cizí ikona zůstala" grep -q "moje vlastni" "$HOME/Plocha/snowflake-dashboard.desktop"
check "nastavení zůstalo (odpověď ano)" test -f "$HOME/.config/snowflake-proxy-tools/config"
check "linger nevypnut (nezapnul ho instalátor)" no_call "disable-linger"

# ── T6: oznámení / notifications ─────────────────────────────────────────
section "T6 oznámení ntfy"
newenv t6
journal_fixture
mkdir -p "$HOME/.config/snowflake-proxy-tools"
printf 'NTFY_ENABLED=yes\nNTFY_TOPICS="kanal_a kanal_b"\nNTFY_TOKEN="tk_tajny_token_99"\n' > "$HOME/.config/snowflake-proxy-tools/config"
bash "$REPO/bin/snowflake-notify" > "$T/out" 2>&1
check "poslalo do obou kanálů" bash -c "grep -c '^curl-config url' '$CALLS' | grep -qx 2"
check "souhrn obsahuje dnešní spojení (3)" grep -qE "^Dnes: +3 spojení" "$CALLS"
check "souhrn obsahuje celkový součet (103)" grep -q "Celkem:   103" "$CALLS"
check "token jde v konfiguraci, ne v parametrech" bash -c "grep -q 'curl-config header = \"Authorization: Bearer tk_tajny_token_99\"' '$CALLS' && ! grep '^curl-argv' '$CALLS' | grep -q tk_tajny"
check "výstup nevypisuje kanály" bash -c "! grep -qE 'kanal_a|kanal_b|tk_tajny' '$T/out'"
: > "$CALLS"; FAKE_ACTIVE=failed bash "$REPO/bin/snowflake-notify" > "$T/out" 2>&1
check "když proxy neběží: upozornění s vysokou prioritou" has_call 'curl-config header = "Priority: high"'
: > "$CALLS"; sed -i 's/NTFY_ENABLED=yes/NTFY_ENABLED=no/' "$HOME/.config/snowflake-proxy-tools/config"
bash "$REPO/bin/snowflake-notify" > "$T/out" 2>&1
check "vypnutá oznámení: nic se neposílá" no_call "curl"
: > "$CALLS"; FAKE_CURL_RC=7 bash "$REPO/bin/snowflake-notify" --test > "$T/out" 2>&1; rc=$?
check "zkušební oznámení při chybě sítě vrátí chybu" test "$rc" -ne 0
check "chybová hláška bez názvu kanálu" bash -c "! grep -qE 'kanal_a|kanal_b' '$T/out'"

section "T13 souhrn na povel (triggered)"
newenv t13
mkdir -p "$HOME/.config/snowflake-proxy-tools"
printf 'NTFY_ENABLED=yes\nNTFY_TOPICS="kanal_a kanal_b"\nNTFY_TOKEN="tk_tajny_token_99"\n' > "$HOME/.config/snowflake-proxy-tools/config"
export FAKE_STREAM="$T/stream"
cat > "$FAKE_STREAM" <<'JSON'
{"id":"a1","time":1,"event":"open","topic":"kanal_a,kanal_b"}
{"id":"a2","time":2,"event":"keepalive","topic":"kanal_a,kanal_b"}
{"id":"a3","time":3,"event":"message","topic":"kanal_a","title":"Snowflake souhrn","message":"1h: 5 spojení"}
{"id":"a4","time":4,"event":"message","topic":"kanal_a","message":"triggered"}
{"id":"a5","time":5,"event":"message","topic":"kanal_b","message":"triggered"}
{"id":"a6","time":6,"event":"message","topic":"kanal_a","message":"$(touch /tmp/sft-pwned-listen)"}
{"id":"a7","time":7,"event":"message","topic":"kanal_a","message":"triggered a něco"}
JSON
SFT_LISTEN_GAP=60 bash "$REPO/bin/snowflake-listen" > "$T/out" 2>&1; rc=$?
check "na „triggered“ pošle souhrn (přes službu)" has_call "systemctl --user start --no-block snowflake-notify.service"
check "druhý povel do minuty přeskočen" bash -c "[ \$(grep -c 'start --no-block snowflake-notify' '$CALLS') -eq 1 ]"
check "vlastní souhrn ani jiný text povel nejsou" grep -q "přeskakuji" "$T/out"
check "obsah zprávy se nespustil" test ! -e /tmp/sft-pwned-listen
check "po konci spojení skončí s chybou (systemd ho spustí znovu)" test "$rc" -eq 1
check "oba kanály v adrese, v konfiguraci curl" has_call 'curl-config url = "https://ntfy.sh/kanal_a,kanal_b/json"'
check "kanály ani token nejsou v parametrech curl" bash -c "! grep '^curl-argv' '$CALLS' | grep -qE 'kanal_|tk_tajny'"
: > "$CALLS"
printf '{"event":"message","message":"Souhrn"}\n' > "$FAKE_STREAM"
SFT_LISTEN_GAP=0 bash "$REPO/bin/snowflake-listen" > "$T/out" 2>&1
check "povel „souhrn“ napsaný velkým písmenem taky funguje" has_call "start --no-block snowflake-notify"
: > "$CALLS"
FAKE_CURL_ERR="curl: (6) Could not resolve host for kanal_a and tk_tajny_token_99" FAKE_CURL_RC=6 \
    bash "$REPO/bin/snowflake-listen" > "$T/out" 2>&1
check "chybová hláška curl bez kanálu a tokenu" bash -c "grep -q 'Could not resolve' '$T/out' && ! grep -qE 'kanal_a|tk_tajny' '$T/out'"
printf '{"event":"open"}\n' > "$FAKE_STREAM"
start=$(date +%s)
FAKE_STREAM_HANG=20 SFT_LISTEN_IDLE=2 bash "$REPO/bin/snowflake-listen" > "$T/out" 2>&1; rc=$?
took=$(( $(date +%s) - start ))
check "mrtvé spojení pozná do pár sekund a skončí s chybou" bash -c "[ $rc -eq 1 ] && [ $took -lt 8 ] && grep -q 'spojení je nejspíš mrtvé' '$T/out'"
sleep 0.5
check "visící curl po sobě nenechá" bash -c "! kill -0 \$(cat '$T/curl.pid') 2>/dev/null"
sed -i 's/NTFY_ENABLED=yes/NTFY_ENABLED=no/' "$HOME/.config/snowflake-proxy-tools/config"
: > "$CALLS"; bash "$REPO/bin/snowflake-listen" > "$T/out" 2>&1; rc=$?
check "vypnutá oznámení: neposlouchá a skončí bez chyby" bash -c "[ $rc -eq 0 ] && ! grep -q curl '$CALLS'"
unset FAKE_STREAM

# ── T7: dashboard a nastavení / dashboard and settings ───────────────────
section "T7 dashboard a nastavení"
newenv t7
journal_fixture
out=$(bash "$REPO/bin/snowflake-dashboard" --once 2>&1 | sed 's/\x1b\[[0-9;]*m//g')
check "NAT z posledního startu (unrestricted)" grep -q "NAT:     unrestricted" <<< "$out"
check "dnes 3 spojení" grep -qE "Dnes: +3 spojení" <<< "$out"
check "týden bez staré historie (3)" grep -qE "Týden: +3 spojení" <<< "$out"
check "celkem se starou historií (103)" grep -qE "Celkem: +103 spojení" <<< "$out"
check "uptime spočítaný" grep -q "Uptime: 0d" <<< "$out"
check "zobrazuje klávesy" grep -q "\[N\] nastavení" <<< "$out"
check "podpis na konci (nad verzí)" bash -c "tail -n 2 <<< \"\$1\" | grep -q 'Vyrobeno s láskou od Maruš a Claude 💜'" _ "$out"
check "oddíl Info pod událostmi" bash -c "awk '/Posledních 5 událostí/{e=1} /─── Info/{if(e)i=1} END{exit !i}' <<< \"\$1\"" _ "$out"
check "za řádky kláves ([Q], [X]) prázdný řádek" bash -c "grep -A1 '\[X\]' <<< \"\$1\" | tail -n 1 | grep -q '^\$'" _ "$out"
check "souhrn minuty rozdělený na dva řádky" bash -c "grep -q 'Za 1m0s: 1 úspěšných spojení' <<< \"\$1\" && grep -q 'Přeneseno:' <<< \"\$1\"" _ "$out"
check "klávesy jasně popsané" bash -c "grep -q 'načíst čísla znovu' <<< \"\$1\" && grep -q 'restartovat proxy' <<< \"\$1\" && grep -q 'diagnostika' <<< \"\$1\"" _ "$out"
# klávesy posíláme s pauzami, jako by je mačkal člověk (Esc se pozná jen podle pauzy za ním)
keys() { local k; for k in "$@"; do printf '%b' "$k"; sleep 0.3; done; }
D="$REPO/bin/snowflake-dashboard"
export SFT_FORCE_TERMINAL=1
keys N 1 3 '\e' Q | timeout 20 bash "$D" > /dev/null 2>&1
check "terminál: obnovování změněno na 5 min, Esc vrací zpět" grep -q "^REFRESH=300" "$HOME/.config/snowflake-proxy-tools/config"
keys N '\eOq' '\eOq' '\e' Q | timeout 20 bash "$D" > /dev/null 2>&1
check "numerická klávesnice funguje (1 → 30 s)" grep -q "^REFRESH=30" "$HOME/.config/snowflake-proxy-tools/config"
keys N 4 A 'novy_kanal\n' '\e' '\e' Q | timeout 20 bash "$D" > /dev/null 2>&1
check "terminál: přidán kanál" grep -q 'NTFY_TOPICS="novy_kanal"' "$HOME/.config/snowflake-proxy-tools/config"
keys N 4 A 'spatny kanal!\n' '\e' '\e' Q | timeout 20 bash "$D" > /dev/null 2>&1
check "terminál: neplatný kanál nepřijat" grep -q 'NTFY_TOPICS="novy_kanal"' "$HOME/.config/snowflake-proxy-tools/config"
keys N 4 V a x '\e' '\e' Q | timeout 20 bash "$D" > "$T/reveal" 2>&1
check "terminál: kanál jde zobrazit celý" grep -q "novy_kanal" "$T/reveal"
keys N 6 'abc' '\e' '\e' Q | timeout 20 bash "$D" > /dev/null 2>&1; rc=$?
check "terminál: z tokenu jde odejít přes Esc (beze změny)" bash -c "[ $rc -ne 124 ] && grep -q 'NTFY_TOKEN=\"\"' '$HOME/.config/snowflake-proxy-tools/config'"
keys N 2 3 3 '\e' Q | timeout 20 bash "$D" > /dev/null 2>&1
check "terminál: oznámení zapnutá" grep -q "^NTFY_ENABLED=yes" "$HOME/.config/snowflake-proxy-tools/config"
check "terminál: interval 60 min i v časovači" grep -q "OnUnitActiveSec=60min" "$HOME/.config/systemd/user/snowflake-notify.timer.d/10-interval.conf"
keys N 4 1 a '\e' '\e' Q | timeout 20 bash "$D" > /dev/null 2>&1
check "terminál: kanál smazán" grep -q 'NTFY_TOPICS=""' "$HOME/.config/snowflake-proxy-tools/config"
unset SFT_FORCE_TERMINAL
# s grafikou (DISPLAY) se nastavení pořád otevírá v dashboardu, ne v oknech
: > "$CALLS"
keys N 1 4 '\e' Q | timeout 20 bash "$D" > /dev/null 2>&1
check "s grafikou: nastavení v dashboardu (15 min), žádné okno" bash -c "grep -q '^REFRESH=900' '$HOME/.config/snowflake-proxy-tools/config' && ! grep -q kdialog '$CALLS'"
: > "$CALLS"
keys P a Q | timeout 20 bash "$D" > /dev/null 2>&1
check "klávesa P + a: restart proxy" has_call "systemctl --user restart snowflake-proxy"
: > "$CALLS"
keys P n Q | timeout 20 bash "$D" > /dev/null 2>&1
check "klávesa P + n: bez restartu" no_call "restart snowflake-proxy"
: > "$CALLS"
keys N 9 '\e' '\e' Q | timeout 20 bash "$D" > "$T/crumb" 2>&1
check "cesta v menu: Dashboard › Nastavení › Jazyk" grep -q "Dashboard › Nastavení › Jazyk / Language" "$T/crumb"
: > "$CALLS"
mkdir -p "$HOME/.config/autostart" && touch "$HOME/.config/autostart/snowflake-tray.desktop"
mkdir -p "$HOME/.local/bin" && cp "$REPO/bin/snowflake-tray" "$HOME/.local/bin/" && chmod 755 "$HOME/.local/bin/snowflake-tray"
FAKE_ACTIVE=inactive bash -c 'keys() { local k; for k in "$@"; do printf "%b" "$k"; sleep 0.3; done; }; keys Q' | FAKE_ACTIVE=inactive timeout 20 bash "$D" > /dev/null 2>&1
sleep 1
check "po otevření se vypnutý Snowflake sám zapne" has_call "systemctl --user start --no-block snowflake-proxy"
check "po otevření se rozsvítí ikona v liště" has_call "python3 $HOME/.local/bin/snowflake-tray"
: > "$CALLS"
keys Q | timeout 20 bash "$D" > /dev/null 2>&1
check "když běží, nic se nespouští" no_call "--no-block"
rm -f "$HOME/.config/autostart/snowflake-tray.desktop" "$HOME/.local/bin/snowflake-tray"
: > "$CALLS"
keys X a | timeout 20 bash "$D" > /dev/null 2>&1; rc=$?
check "klávesa X + a: proxy vypnutá a okno zavřené" bash -c "[ $rc -eq 0 ] && grep -qF 'systemctl --user stop snowflake-proxy' '$CALLS'"
check "klávesa X + a: zhasne i ikonu v liště" has_call "snowflake-tray"
check "pod podpisem název a verze" bash -c "bash '$D' --once | grep -q 'Snowflake Proxy Tools $(grep -oP '(?<=^SFT_VERSION=).*' '$REPO/lib/snowflake-common.sh')'"
: > "$CALLS"
keys X n Q | timeout 20 bash "$D" > /dev/null 2>&1
check "klávesa X + n: nic se nevypnulo" no_call "--user stop snowflake-proxy"
keys '\e[A' '\e[B' '\e[5~' Q | timeout 20 bash "$D" > "$T/arrows" 2>&1
check "šipky a PgUp nic nedělají (jedno vykreslení)" test "$(grep -c 'SNOWFLAKE PROXY — LIVE' "$T/arrows")" -eq 1
# čtení kláves
( . "$REPO/lib/snowflake-common.sh"
  for seq in '\e[5~' '\e[6~' '\eOq' '\e[A' '\eOB' '\e' 'x'; do printf '%b' "$seq" | { read_key; echo; }; done ) > "$T/keys"
check "klávesy: PgUp PgDn num1 ↑ ↓ Esc x" test "$(tr '\n' ' ' < "$T/keys")" = "PGUP PGDN 1 UP DOWN ESC x "
check "nastavení pořád 600" test "$(stat -c %a "$HOME/.config/snowflake-proxy-tools/config")" = 600

# ── T10: diagnostika / diagnostics ───────────────────────────────────────
section "T10 diagnostika"
newenv t10
journal_fixture
mkdir -p "$HOME/.config/snowflake-proxy-tools"
printf 'NTFY_ENABLED=yes\nNTFY_TOPICS="tajny_diag_kanal"\nNTFY_TOKEN="tk_diag_token_77"\n' > "$HOME/.config/snowflake-proxy-tools/config"
printf 'x' | timeout 60 bash "$REPO/bin/snowflake-diagnose" > "$T/out" 2>&1; rc=$?
R=$(ls "$HOME/.local/share/snowflake-proxy-tools"/diagnostika-*.txt 2>/dev/null | head -n 1)
check "doběhla a uložila záznam" bash -c "[ $rc -eq 0 ] && [ -f '$R' ]"
check "záznam jen pro vlastníka (600)" test "$(stat -c %a "$R")" = 600
check "záznam neobsahuje kanál ani token" bash -c "! grep -qE 'tajny_diag_kanal|tk_diag_token_77' '$R' '$T/out'"
check "vysvětluje NAT" grep -q "unrestricted = nejlepší stav" "$R"
check "zkouší broker, relay i ntfy" bash -c "grep -q 'broker' '$R' && grep -q 'relay' '$R' && grep -q 'server ntfy' '$R'"
check "shrnutí: vše v pořádku" grep -q "Vypadá to dobře" "$R"
check "záznam v souboru je bez barev" bash -c "! grep -q $'\e' '$R'"
check "na obrazovce fialové nadpisy" grep -q $'\e\[38;5;213m' "$T/out"
FAKE_ACTIVE=failed bash "$REPO/bin/snowflake-diagnose" < /dev/null > "$T/out2" 2>&1
check "když proxy neběží, hlásí problém" grep -q "neběží, stav: failed" "$T/out2"

# ── T12: režim pro instalační okno (--detect, --apply) ──────────────────
section "T12 instalační okno: zjištění a instalace podle odpovědí"
newenv t12
echo "stary_tajny_77" > "$HOME/.snowflake-ntfy-topic"
bash "$REPO/install.sh" --detect > "$T/detect" 2>&1
check "--detect: najde starý kanál jen zamaskovaný" bash -c "grep -q '^TOPICS_MASKED=sta•••' '$T/detect' && ! grep -q stary_tajny_77 '$T/detect'"
check "--detect: najde podman a starý soubor" bash -c "grep -q '^PODMAN=$FAKE/podman' '$T/detect' && grep -q '^OLD=~/.snowflake-ntfy-topic' '$T/detect'"
check "--detect nic nezměnil" test -f "$HOME/.snowflake-ntfy-topic" -a ! -e "$HOME/.local/bin/snowflake-dashboard"
printf 'LANG=en\nICON=yes\nTRAY=no\nAUTOSTART=yes\nNTFY=yes\nTOPIC=novy_z_okna\nTEST=yes\nSTART=no\nEVIL=$(touch %s/pwned)\n' "$T" \
    | bash "$REPO/install.sh" --apply > "$T/apply" 2>&1; rc=$?
C="$HOME/.config/snowflake-proxy-tools/config"
check "--apply: doběhl a hlásí DONE" bash -c "[ $rc -eq 0 ] && grep -q '^DONE' '$T/apply'"
check "--apply: hlásí kroky anglicky" grep -q "^STEP	Copying files" "$T/apply"
check "--apply: jazyk uložen (en)" grep -q "^UI_LANG=en" "$C"
check "--apply: starý i nový kanál, oznámení zapnutá" bash -c "grep -q 'NTFY_TOPICS=\"stary_tajny_77 novy_z_okna\"' '$C' && grep -q NTFY_ENABLED=yes '$C'"
check "--apply: neznámý klíč se nespustil" test ! -e "$T/pwned"
check "--apply: výstup ani záznam neobsahují kanály" bash -c "! grep -qE 'stary_tajny_77|novy_z_okna' '$T/apply' '$HOME/.local/share/snowflake-proxy-tools/install.log'"
check "--apply: zkušební oznámení odesláno" grep -q "^TEST_OK" "$T/apply"
check "--apply: Snowflake nespuštěn (START=no)" no_call "restart snowflake-proxy.service"
out=$(bash "$HOME/.local/bin/snowflake-dashboard" --once 2>&1 | sed 's/\x1b\[[0-9;]*m//g')
check "dashboard po instalaci v angličtině" grep -q "Made with love by Maruš & Claude" <<< "$out"
export SFT_FORCE_TERMINAL=1
keys N 9 1 '\e' Q | timeout 20 bash "$HOME/.local/bin/snowflake-dashboard" > /dev/null 2>&1
check "nastavení: jazyk přepnut na češtinu" grep -q "^UI_LANG=cs" "$C"
out=$(bash "$HOME/.local/bin/snowflake-dashboard" --once 2>&1 | sed 's/\x1b\[[0-9;]*m//g')
check "dashboard po přepnutí česky" grep -q "Vyrobeno s láskou" <<< "$out"
unset SFT_FORCE_TERMINAL
printf 'LANG=cs\nNTFY=yes\n' | ( export USER=tester; bash -c 'id() { echo 0; }; export -f id; bash "$1" --apply' _ "$REPO/install.sh" ) > "$T/root" 2>&1
check "--apply jako root odmítne" grep -q "^ERROR	Nespouštěj instalátor jako root" "$T/root"

# ── T11: ikona v liště (syntaxe) / tray icon (syntax) ───────────────────
section "T11 ikona v liště"
check "Python skript jde přeložit" /usr/bin/python3 -c "import ast,sys; ast.parse(open(sys.argv[1]).read())" "$REPO/bin/snowflake-tray"
check "instalační okno jde přeložit" /usr/bin/python3 -c "import ast,sys; ast.parse(open(sys.argv[1]).read())" "$REPO/lib/installer-wizard.py"

# ── T8: bezpečné čtení nastavení / safe config parsing ───────────────────
section "T8 nastavení se nespouští jako kód"
newenv t8
mkdir -p "$HOME/.config/snowflake-proxy-tools"
printf 'REFRESH=$(touch %s/pwned)\nNTFY_TOPICS="ok_kanal; rm -rf ~"\nEVIL=1\nNTFY_SERVER=javascript:alert(1)\n' "$T" > "$HOME/.config/snowflake-proxy-tools/config"
( . "$REPO/lib/snowflake-common.sh"; sft_load_config
  echo "REFRESH=$REFRESH"; echo "TOPICS=$NTFY_TOPICS"; echo "SERVER=$NTFY_SERVER"; echo "EVIL=${EVIL:-unset}" ) > "$T/out"
check "příkaz v nastavení se nespustil" test ! -e "$T/pwned"
check "neplatné obnovování → výchozí 60" grep -q "^REFRESH=60" "$T/out"
check "neplatné části kanálů zahozené (žádné ; ani ~)" bash -c "grep -q '^TOPICS=' '$T/out' && ! grep '^TOPICS=' '$T/out' | grep -q '[;~]'"
check "neplatný server → výchozí ntfy.sh" grep -q "^SERVER=https://ntfy.sh" "$T/out"
check "neznámý klíč ignorován" grep -q "^EVIL=unset" "$T/out"

# ── T9: čekání na čas v sh / wait-time in plain sh ───────────────────────
section "T9 čekání na čas (BusyBox sh, dash)"
newenv t9
mkdir -p "$T/w"
printf '#!/bin/sh\n:\n' > "$T/w/sleep"
printf '#!/bin/sh\nn=$(cat "%s/n" 2>/dev/null || echo 0); n=$((n+1)); echo $n > "%s/n"\n[ $n -ge 3 ] && echo yes || echo no\n' "$T" "$T" > "$T/w/timedatectl"
chmod +x "$T/w/"*
for SH in "busybox sh" dash; do
    command -v "${SH%% *}" >/dev/null || { printf '  \033[33m– %s není nainstalovaný, přeskočeno\033[0m\n' "$SH"; continue; }
    rm -f "$T/n"; PATH="$T/w:$PATH" $SH "$REPO/bin/snowflake-wait-time" > "$T/out" 2>&1; rc=$?
    check "$SH: počká na 3. pokus a vrátí 0" bash -c "[ $rc -eq 0 ] && [ \$(cat '$T/n') -eq 3 ] && grep -q synchronizovaný '$T/out'"
done

# ── výsledek / result ────────────────────────────────────────────────────
printf '\n\033[1mVýsledek: %d OK, %d chyb\033[0m  (dočasná složka: %s)\n' "$PASS" "$FAIL" "$ROOT"
[ "$FAIL" -eq 0 ]
