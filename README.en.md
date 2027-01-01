# 🌨️ Snowflake Proxy Tools

**[Česká verze → README.md](README.md)**

A click-friendly kit for running a **Snowflake proxy** on Linux: a purple live dashboard,
settings without editing files, and optional phone notifications via **ntfy**.

**Snowflake** is a Tor Project project. Your computer becomes a small bridge that helps
people in censored countries (Iran, Russia, China…) reach the free internet. Nothing is
stored and traffic is encrypted. You cannot see what they do and they cannot see anything about you.

---

## What's inside

- **Snowflake proxy** in a Podman container. It starts by itself, also after a reboot.
- **Dashboard**, a window with an overview: how many people you help, data relayed, network state (NAT).
  - `R` reload numbers, `P` restart proxy, `N` settings, `T` diagnostics,
    `Q` close window (proxy keeps running), `X` turn Snowflake off completely
  - settings right in the dashboard, chosen by numbers (the numeric keypad works too), **Esc** = back:
    refresh interval, ntfy notifications and channels, server, test
- **Tray icon next to the clock**: click it to open the dashboard or diagnostics, stop or start the proxy.
- **Connection diagnostics**: checks the service, time, DNS and servers, explains NAT and saves a report to a file.
- **Phone notifications** via the ntfy app: a regular summary and an alert when the proxy is down.
- **Waiting for correct time**: older computers with a dead clock battery wake up with the wrong
  time. Snowflake waits until the time is fetched from the internet.

Everything installs **into your home folder only**. Nothing goes into the system and **no password (sudo)** is needed.

---

## By situation

### “I have a fresh computer and want to install it”

1. **You need Podman.** Fedora (also Kinoite and Silverblue) already has it. On Linux Mint, Ubuntu
   and Debian install it once in a terminal (it asks for your password):
   ```bash
   sudo apt install podman curl
   ```
   *(`curl` is only needed for phone notifications.)*
2. **Download the kit:** open the [latest release](https://github.com/Maruska-exe/snowflake-proxy-tools/releases/latest)
   and under **Assets** click **Source code (zip)**. That is the tested version.
   *(The green **Code → Download ZIP** button on the main page downloads the newest state,
   which may not be released yet.)*
3. **Unpack it:** double-click the downloaded ZIP and extract it, e.g. into *Downloads*.
4. **Run the installer:** in the folder double-click **`install.sh`**. If the system asks what to do,
   choose **Run** / **Execute**.
   - *If the file just opens as text:* right-click inside the folder → **Open Terminal Here** and type:
     ```bash
     bash install.sh
     ```
5. **Go through the installer window:** one window opens with the steps on the left
   (1 Language, 2 Welcome, 3 Options, 4 Phone notifications, 5 Summary, 6 Installing, 7 Done).
   Click **Next ›**. Nothing is installed until you click **Install** on the Summary page.
   Everything can be changed later.
   - *If it asks in small dialogs or in a terminal instead:* the GTK library for Python is missing
     (on Mint `python3-gi`). It works anyway, the steps are numbered.
6. **Done.** Open the dashboard with the **Snowflake Dashboard** icon on the desktop or in the app menu.

### “Do I have to register anywhere?”

**No.** Neither Snowflake nor ntfy needs an account. For ntfy you just make up a channel name in the app.

### “I want phone notifications”

1. Install the **ntfy** app on your phone (F-Droid, Google Play or App Store).
2. In the app tap **+** and make up a **channel name** nobody can guess, e.g.
   `snowflake-TYPE-SOMETHING-RANDOM-123`. Only letters, digits, `_` and `-` work.
   > ⚠️ **The channel name is a secret.** Anyone who knows it can read your notifications. Don't share it or post it online.
3. Open **dashboard → `N` (settings) → `4` (channels) → `A` (add)**, type the same name and press Enter.
4. In the settings press **`2`** to turn notifications on and **`8`** for a test notification.
   “It works!” should arrive on your phone.

### “I want a summary right now”

In the **ntfy** app open your channel and **send an empty message**: type nothing and tap
the **send** button (arrow). ntfy turns it into the message “triggered” and Snowflake sends a
summary within a minute. Typing **`summary`** or **`status`** works too.

- At most once a minute, more frequent commands are skipped.
- Nothing from the message content is ever executed. The only thing the command does is send a summary.
- Anyone who knows the channel name can request a summary too. That is why the channel is secret.
- It only listens while notifications are on (`N` → `2`).

### “Notifications don't arrive”

- Try **`N` → `8`** (test notification) in the dashboard. It shows whether sending worked.
- Run the **diagnostics** (`T` in the dashboard or from the clock icon). It shows whether DNS works and the ntfy server is reachable.
- **`✘ … Could not resolve host`**: the computer cannot find the ntfy server, usually a DNS problem.
  If your network is split into VLANs or you filter DNS (MikroTik, Pi-hole, AdGuard), allow
  resolving `ntfy.sh` from that network.
- **`✘ … 403` or `401`**: your own ntfy server requires login. Set an **access token** (`N` → `6`).
- Check that your phone is subscribed to **exactly the same** channel name.

### “I forgot my ntfy channel name”

Dashboard → **`N`** → **`4`** (channels) → **`V`** (show in full) and confirm with **`y`**. Make sure nobody sees your screen.

### “The dashboard shows NAT *restricted* or *moderate*”

*Moderate* is an in-between level, the proxy helps almost everyone. *Restricted* is normal on mobile internet and on most home connections. **The proxy still helps.**
It just gets a few fewer people. *Unrestricted* is usually only possible on a server with a
public IP address, or at home with a public IP and forwarded ports.

### “I want the dashboard in Czech (or English)”

Dashboard → **`N`** → **`9`** (Jazyk / Language) → pick one. You can also choose the language at the start of the installation.

### “I forgot how to open the dashboard”

The **Snowflake Dashboard** icon on the desktop or in the app menu. In a terminal: `snowflake-dashboard`.

### “I want to change how often the dashboard refreshes”

Dashboard → **`N`** → **`1`** → pick a number. It saves automatically. **Esc** = back.

### “I want to restart Snowflake”

Dashboard → **`P`** → **`y`**, or clock icon → **Restart proxy**. It stops helping for about a minute, NAT is detected again within a few minutes.
The **`R`** key restarts nothing, it only reloads the numbers.

### “I want to turn Snowflake off for a while”

Clock icon → **Stop proxy**. Turn it back on there (**Start proxy**) or by restarting the computer.

### “I want to turn Snowflake off completely”

Dashboard → **`X`** → **`y`**, or clock icon → **Turn Snowflake off completely (proxy and icon)**.
**`Q`** alone turns nothing off, it only closes the window. The proxy keeps running in the background and helping.
If start-at-boot is on, Snowflake starts again after a reboot.

### “How do I scroll in the diagnostics?”

Arrows, mouse wheel, or PgUp and PgDn. **Esc** takes you back.

### “The clock icon is missing”

On Linux Mint, Ubuntu and Debian install the library once, then run `install.sh` again:
```bash
sudo apt install gir1.2-ayatanaappindicator3-0.1
```
On Fedora with KDE it works without installing anything. If you hid the icon, bring it back from the app menu → **Snowflake tray icon**.

### “I don't want Snowflake to start when the computer starts”

Run `install.sh` again and answer **No** to the start-at-boot question. Settings and channels stay.

### “I want to uninstall everything”

Run **Uninstall Snowflake Proxy Tools** from the app menu, or in a terminal:
```bash
bash ~/.local/share/snowflake-proxy-tools/uninstall.sh
```
It asks whether to keep your settings and the downloaded Snowflake.

### “I had an older, hand-made version”

The installer finds it, **backs it up** to `~/.local/share/snowflake-proxy-tools/backup-DATE/`
and replaces it. It keeps the ntfy channel from `~/.snowflake-ntfy-topic`.

### “The installation or something else failed”

- Look at the install log: `~/.local/share/snowflake-proxy-tools/install.log`
- Check Snowflake's state in a terminal:
  ```bash
  systemctl --user status snowflake-proxy
  ```
  *(`systemctl --user status` only prints the state, it changes nothing.)*
- **“Podman is missing”**: see the first step above.
- **“systemd user services are not working”**: your distribution does not use systemd
  (e.g. Alpine, Void, Devuan). This kit will not run there.

---

## For the curious: what goes where

| What | Where |
|---|---|
| commands `snowflake-dashboard`, `snowflake-notify`, `snowflake-listen`, `snowflake-wait-time`, `snowflake-diagnose`, `snowflake-tray` | `~/.local/bin/` |
| clock icon at login | `~/.config/autostart/snowflake-tray.desktop` |
| services `snowflake-proxy.service`, `snowflake-notify.service` + `.timer`, `snowflake-listen.service` (summary on request) | `~/.config/systemd/user/` |
| settings (**secret**, readable only by you) | `~/.config/snowflake-proxy-tools/config` |
| library, icon, uninstaller, install log, diagnostics, backups | `~/.local/share/snowflake-proxy-tools/` |
| menu launchers | `~/.local/share/applications/` |

Lines starting with `#` in the files are comments, notes for humans. The computer skips them.

**Privacy:** channels and the token are never printed in full, never logged, and curl gets them
through a temporary input, not as command arguments. On every start Snowflake checks
`docker.io` (Docker Hub) for a newer version.

## Tests

```bash
bash tests/run-tests.sh
```
Everything runs with fake programs in a temporary folder, nothing real is run or changed.

## License

Code: [MIT](LICENSE). The icon is a modified `weather-snow-night` icon from KDE Breeze, LGPL-3.0,
see [icons/LICENSE](icons/LICENSE). Snowflake is a [Tor Project](https://snowflake.torproject.org/) project.
