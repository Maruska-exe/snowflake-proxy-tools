# 🌨️ Snowflake Proxy Tools

**[English version → README.en.md](README.en.md)**

Klikací sada pro provoz **Snowflake proxy** na Linuxu: fialový dashboard s přehledem,
nastavení bez editování souborů a volitelná oznámení do mobilu přes **ntfy**.

**Snowflake** je projekt Tor Projectu. Tvůj počítač se stane malým mostem, přes který se
lidé v zemích s cenzurou (Írán, Rusko, Čína…) dostanou na svobodný internet. Nic se
neukládá a provoz je šifrovaný. Ty neuvidíš, co dělají oni, a oni neuvidí nic o tobě.

---

## Co je v balíčku

- **Snowflake proxy** v kontejneru Podman. Spouští se sama, i po restartu počítače.
- **Dashboard**, tedy okno s přehledem: kolik lidem pomáháš, kolik dat přeneseno, stav sítě (NAT).
  - `R` načíst čísla znovu, `P` restartovat proxy, `N` nastavení, `T` diagnostika,
    `Q` zavřít okno (proxy běží dál), `X` vypnout Snowflake úplně
  - nastavení přímo v dashboardu, vybírá se čísly (i na numerické klávesnici), **Esc** = zpět:
    jak často obnovovat, oznámení ntfy a jejich kanály, server, test
- **Ikona v liště u hodin**: kliknutím otevřeš dashboard nebo diagnostiku, proxy zastavíš nebo spustíš.
- **Diagnostika spojení**: zkontroluje službu, čas, DNS a servery, vysvětlí NAT a uloží záznam do souboru.
- **Oznámení do mobilu** přes appku ntfy: pravidelný souhrn a upozornění, když proxy neběží.
- **Čekání na správný čas**: starší počítače s vybitou baterií hodin se po zapnutí
  probouzí se špatným časem. Snowflake počká, až si čas natáhne z internetu.

Všechno se instaluje **jen do tvé domovské složky**. Nic do systému a **bez hesla (sudo)**.

---

## Podle situace

### „Mám čistý počítač a chci to nainstalovat“

1. **Potřebuješ Podman.** Na Fedoře (i Kinoite a Silverblue) už je. Na Linux Mintu, Ubuntu
   a Debianu ho nainstaluješ jednou v terminálu (zeptá se na tvoje heslo):
   ```bash
   sudo apt install podman curl
   ```
   *(`curl` je potřeba jen pro oznámení do mobilu.)*
2. **Stáhni si balíček:** otevři [nejnovější vydání](https://github.com/Maruska-exe/snowflake-proxy-tools/releases/latest)
   a dole v části **Assets** klikni na **Source code (zip)**. To je vyzkoušená verze.
   *(Zelené tlačítko **Code → Download ZIP** na hlavní stránce stáhne nejnovější stav,
   který ještě nemusí být vydaný.)*
3. **Rozbal ho:** dvakrát klikni na stažený ZIP a rozbal ho, třeba do složky *Stažené*.
4. **Spusť instalátor:** ve složce dvakrát klikni na **`install.sh`**. Když se systém zeptá, co s tím,
   vyber **Spustit** (*Run / Execute*).
   - *Kdyby se soubor jen otevřel jako text:* klikni do složky pravým tlačítkem →
     **Otevřít terminál zde** a napiš:
     ```bash
     bash install.sh
     ```
5. **Projdi instalační okno:** otevře se jedno okno s kroky vlevo
   (1 Jazyk, 2 Vítej, 3 Možnosti, 4 Oznámení do mobilu, 5 Shrnutí, 6 Instalace, 7 Hotovo).
   Klikáš na **Další ›**. Nic se nenainstaluje, dokud ve Shrnutí neklikneš na **Instalovat**.
   Všechno jde později změnit.
   - *Kdyby se místo okna ptal v malých okýnkách nebo v terminálu:* chybí grafická knihovna GTK pro Python
     (na Mintu `python3-gi`). Funguje to i tak, kroky jsou očíslované.
6. **Hotovo.** Dashboard otevřeš ikonou **Snowflake Dashboard** na ploše nebo v menu aplikací.

### „Musím se někde registrovat?“

**Ne.** Snowflake ani ntfy registraci nepotřebují. U ntfy si jen v appce vymyslíš název kanálu.

### „Chci oznámení do mobilu“

1. Nainstaluj do telefonu appku **ntfy** (F-Droid, Google Play nebo App Store).
2. V appce klikni na **+** a vymysli **název kanálu**, který nikdo neuhodne, třeba
   `snowflake-SEM-NAPIS-NECO-NAHODNEHO-123`. Použít jdou jen písmena, číslice, `_` a `-`.
   > ⚠️ **Název kanálu je tajný.** Kdo ho zná, vidí tvoje oznámení. Neposílej ho nikomu a nedávej ho na internet.
3. Otevři **dashboard → `N` (nastavení) → `4` (kanály) → `A` (přidat)**, napiš stejný název a Enter.
4. V nastavení dej **`2`**, aby byla oznámení zapnutá, a **`8`** pro zkušební oznámení.
   Do mobilu by ti mělo přijít „Funguje to!“.

### „Chci souhrn hned, nechci čekat“

V appce **ntfy** otevři svůj kanál a **pošli prázdnou zprávu**: nic nepiš a klikni na
tlačítko **odeslat** (šipka). ntfy z ní udělá zprávu „triggered“ a Snowflake do minuty
pošle souhrn. Stejně funguje, když napíšeš **`souhrn`**, **`stav`** nebo **`status`**.

- Povel funguje nejvýš jednou za minutu, častější se přeskočí.
- Z obsahu zprávy se nikdy nic nespouští. Jediné, co povel umí, je poslat souhrn.
- Kdo zná název kanálu, může si tak souhrn vyžádat taky. Proto je kanál tajný.
- Poslouchá to jen, když jsou oznámení zapnutá (`N` → `2`).

### „Oznámení mi nechodí“

- Zkus v dashboardu **`N` → `8`** (zkušební oznámení). Ukáže, jestli se odeslání povedlo.
- Spusť **diagnostiku** (`T` v dashboardu nebo v ikoně u hodin). Ukáže, jestli funguje DNS a je dostupný server ntfy.
- **`✘ … Could not resolve host`**: počítač nenajde server ntfy. Nejčastější příčina je DNS.
  Když máš síť rozdělenou do VLAN nebo blokuješ DNS (MikroTik, Pi-hole, AdGuard), povol
  z té sítě překlad adresy `ntfy.sh`.
- **`✘ … 403` nebo `401`**: vlastní server ntfy chce přihlášení. Nastav **přístupový token** (`N` → `6`).
- Zkontroluj, že máš v telefonu přihlášený **přesně stejný** název kanálu.

### „Zapomněla jsem název kanálu ntfy“

Dashboard → **`N`** → **`4`** (kanály) → **`V`** (zobrazit celé) a potvrď **`a`**. Pozor, aby ho nikdo neviděl na obrazovce.

### „Dashboard ukazuje NAT *restricted* nebo *moderate*“

*Moderate* je mezistupeň, proxy pomáhá skoro všem. *Restricted* je normální u mobilního internetu a u většiny domácích připojení. **Proxy pomáhá dál.**
Jen dostává trochu méně lidí. *Unrestricted* bývá jen na serveru s veřejnou IP adresou,
nebo doma s veřejnou IP a přesměrovanými porty.

### „Chci dashboard v angličtině“ / “I want English”

Dashboard → **`N`** → **`9`** (Jazyk / Language) → vyber. Jazyk jde vybrat i hned na začátku instalace.
Dashboard → **`N`** → **`9`** → pick **English**. You can also choose it at the start of the installation.

### „Zapomněla jsem, jak dashboard otevřít“

Ikona **Snowflake Dashboard** na ploše nebo v menu aplikací. V terminálu `snowflake-dashboard`.

### „Chci změnit, jak často se dashboard obnovuje“

Dashboard → **`N`** → **`1`** → vyber číslo. Ukládá se samo. **Esc** = zpět.

### „Chci Snowflake restartovat“

Dashboard → **`P`** → **`a`**, nebo ikona u hodin → **Restartovat proxy**. Asi na minutu přestane pomáhat, NAT se zjistí znovu za pár minut.
Tlačítko **`R`** nic nerestartuje, jen znovu načte čísla.

### „Chci Snowflake na chvíli vypnout“

Ikona u hodin → **Zastavit proxy**. Zapneš ji tamtéž (**Spustit proxy**) nebo restartem počítače.

### „Chci Snowflake vypnout úplně“

Dashboard → **`X`** → **`a`**, nebo ikona u hodin → **Vypnout Snowflake úplně (proxy i ikonu)**.
Samotné **`Q`** nic nevypíná, jen zavře okno. Proxy běží dál na pozadí a pomáhá.
Když máš zapnuté spouštění po startu, po restartu počítače se Snowflake zase sám spustí.

### „Jak se posouvám v diagnostice?“

Šipkami, kolečkem myši nebo PgUp a PgDn. **Esc** tě vrátí zpět.

### „Ikona u hodin chybí“

Na Linux Mintu, Ubuntu a Debianu jednou nainstaluj knihovnu a pak spusť znovu `install.sh`:
```bash
sudo apt install gir1.2-ayatanaappindicator3-0.1
```
Na Fedoře s KDE funguje bez instalace. Když jsi ikonu skryla, vrátíš ji v menu aplikací → **Snowflake v liště**.

### „Nechci, aby se Snowflake spouštěl po zapnutí počítače“

Spusť znovu `install.sh` a na otázku o spouštění odpověz **Ne**. Nastavení i kanály zůstanou.

### „Chci to celé odinstalovat“

V menu aplikací spusť **Odinstalovat Snowflake Proxy Tools**, nebo v terminálu:
```bash
bash ~/.local/share/snowflake-proxy-tools/uninstall.sh
```
Zeptá se, jestli si chceš nechat nastavení a stažený Snowflake.

### „Měla jsem starší, ručně udělanou verzi“

Instalátor ji najde, **zazálohuje** do `~/.local/share/snowflake-proxy-tools/backup-DATUM/`
a nahradí. Kanál ntfy ze souboru `~/.snowflake-ntfy-topic` převezme.

### „Instalace nebo něco jiného selhalo“

- Podívej se do záznamu instalace: `~/.local/share/snowflake-proxy-tools/install.log`
- Stav Snowflake zjistíš v terminálu:
  ```bash
  systemctl --user status snowflake-proxy
  ```
  *(`systemctl --user status` jen vypíše stav, nic nemění.)*
- **„Chybí program Podman“**: viz první krok výš.
- **„Nefungují uživatelské služby systemd“**: tvoje distribuce nepoužívá systemd
  (třeba Alpine, Void nebo Devuan). Tam tohle nepoběží.

---

## Pro zvědavé: co kam jde

| Co | Kde |
|---|---|
| příkazy `snowflake-dashboard`, `snowflake-notify`, `snowflake-listen`, `snowflake-wait-time`, `snowflake-diagnose`, `snowflake-tray` | `~/.local/bin/` |
| ikona u hodin po přihlášení | `~/.config/autostart/snowflake-tray.desktop` |
| služby `snowflake-proxy.service`, `snowflake-notify.service` + `.timer`, `snowflake-listen.service` (souhrn na povel) | `~/.config/systemd/user/` |
| nastavení (**tajné**, čte ho jen vlastník) | `~/.config/snowflake-proxy-tools/config` |
| knihovna, ikona, odinstalátor, záznam instalace, diagnostiky, zálohy | `~/.local/share/snowflake-proxy-tools/` |
| spouštěče v menu | `~/.local/share/applications/` |

Řádky začínající `#` jsou v souborech komentáře, tedy poznámky pro lidi. Počítač je přeskakuje.

**Soukromí:** kanály a token se nikde nevypisují celé, nejdou do logu a curl je dostává
přes dočasný vstup, ne jako parametry příkazu. Snowflake se při každém startu podívá po
novější verzi na `docker.io` (Docker Hub).

## Testy

```bash
bash tests/run-tests.sh
```
Všechno běží s falešnými programy v dočasné složce, nic skutečného se nespustí ani nezmění.

## Licence

Kód: [MIT](LICENSE). Ikona je upravená ikona `weather-snow-night` z KDE Breeze, licence LGPL-3.0,
viz [icons/LICENSE](icons/LICENSE). Snowflake je projekt [Tor Projectu](https://snowflake.torproject.org/).
