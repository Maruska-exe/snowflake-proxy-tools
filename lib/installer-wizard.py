#!/usr/bin/env python3
# installer-wizard.py — instalační okno s kroky / step-by-step installer window
#
# Spouští ho install.sh, když je k dispozici grafika a GTK 3.
# Started by install.sh when a desktop and GTK 3 are available.
#
# Samo nic neinstaluje: zeptá se na všechno, pak spustí „install.sh --apply“
# a ukazuje jeho průběh. Kanál ntfy posílá instalátoru přes standardní vstup,
# ne v parametrech příkazu.
# It installs nothing itself: it asks everything, then runs "install.sh --apply"
# and shows its progress. The ntfy channel goes via stdin, not command arguments.

import os
import re
import shlex
import subprocess
import sys
import threading

import gi

gi.require_version("Gtk", "3.0")
from gi.repository import GdkPixbuf, GLib, Gtk  # noqa: E402

HERE = sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
INSTALL = os.path.join(HERE, "install.sh")
ICON = os.path.join(HERE, "icons", "snowflake-dashboard.svg")
TOPIC_RE = re.compile(r"^[A-Za-z0-9_-]{1,64}$")
HOME = os.path.expanduser("~")

CSS = b"""
.sidebar { background-color: #2a1747; }
.sidebar label { color: #cdb6f5; }
.sb-title { font-weight: bold; font-size: 15px; color: #ffffff; }
.sb-version { font-size: 11px; color: #9c86c4; }
.step-current { font-weight: bold; color: #ffffff; }
.step-done { color: #a98ad8; }
.step-todo { color: #7d66a3; }
.page-title { font-size: 20px; font-weight: bold; color: #a46ee8; }
.hint { color: alpha(currentColor, 0.65); }
.ok { color: #2e9e4f; font-weight: bold; }
.bad { color: #d03030; font-weight: bold; }
.warn { color: #c98a00; font-weight: bold; }
.signature { color: #a46ee8; }
button.suggested-action { background-image: none; background-color: #8a4fd6; color: #ffffff; border-color: #6d37b8; }
button.suggested-action:disabled { background-color: #b9a3d9; color: #f0eaf8; }
textview.log, textview.log text { font-family: monospace; font-size: 11px; }
progressbar progress { background-color: #8a4fd6; border-color: #6d37b8; }
progressbar trough { min-height: 8px; }
"""


def detect():
    r = subprocess.run(["bash", INSTALL, "--detect"], stdout=subprocess.PIPE,
                       stderr=subprocess.DEVNULL, text=True)
    d = {"OLD": []}
    for line in r.stdout.splitlines():
        key, _, val = line.partition("=")
        if key == "OLD":
            d["OLD"].append(val)
        else:
            d[key] = val
    return d


def label(text, css=None, wrap=True, xalign=0.0, markup=False, selectable=False):
    lb = Gtk.Label()
    if markup:
        lb.set_markup(text)
    else:
        lb.set_text(text)
    lb.set_xalign(xalign)
    lb.set_line_wrap(wrap)
    lb.set_selectable(selectable)
    if wrap:
        lb.set_max_width_chars(60)
    if css:
        lb.get_style_context().add_class(css)
    return lb


class Wizard(Gtk.Window):
    def __init__(self):
        super().__init__(title="Snowflake Proxy Tools")
        self.d = detect()
        self.lang = self.d.get("UI_LANG") if self.d.get("UI_LANG") in ("cs", "en") else self.d.get("SYSLANG", "cs")
        self.ans = {
            "ICON": True,
            "TRAY": self.d.get("TRAY") == "yes",
            "AUTOSTART": True,
            "START": True,
            "NTFY": bool(self.d.get("TOPICS_MASKED")),
            "TOPIC": "",
            "TEST": True,
        }
        self.installing = False
        self.finished = False
        self.proc = None

        prov = Gtk.CssProvider()
        prov.load_from_data(CSS)
        Gtk.StyleContext.add_provider_for_screen(self.get_screen(), prov, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)

        self.set_default_size(820, 580)
        self.set_position(Gtk.WindowPosition.CENTER)
        try:
            self.set_icon_from_file(ICON)
        except GLib.Error:
            pass
        self.connect("delete-event", self.on_delete)

        root = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL)
        self.add(root)

        # levý fialový pruh s kroky
        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        outer.get_style_context().add_class("sidebar")
        outer.set_size_request(230, -1)
        root.pack_start(outer, False, False, 0)
        self.sidebar = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        for side in ("top", "bottom", "start", "end"):
            getattr(self.sidebar, f"set_margin_{side}")(20)
        outer.pack_start(self.sidebar, True, True, 0)

        right = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        root.pack_start(right, True, True, 0)
        self.stack = Gtk.Stack()
        self.stack.set_transition_type(Gtk.StackTransitionType.SLIDE_LEFT_RIGHT)
        self.stack.set_transition_duration(180)
        right.pack_start(self.stack, True, True, 0)
        right.pack_start(Gtk.Separator(), False, False, 0)

        bar = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        bar.set_border_width(12)
        right.pack_start(bar, False, False, 0)
        self.btn_cancel = Gtk.Button()
        self.btn_cancel.connect("clicked", lambda _b: self.close())
        bar.pack_start(self.btn_cancel, False, False, 0)
        self.btn_next = Gtk.Button()
        self.btn_next.get_style_context().add_class("suggested-action")
        self.btn_next.connect("clicked", self.on_next)
        bar.pack_end(self.btn_next, False, False, 0)
        self.btn_back = Gtk.Button()
        self.btn_back.connect("clicked", self.on_back)
        bar.pack_end(self.btn_back, False, False, 0)

        self.build()
        self.show_all()
        self.go(0)

    # ── pomocné ──────────────────────────────────────────────────────────
    def t(self, cs, en):
        return cs if self.lang == "cs" else en

    def page_box(self, title):
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        box.set_border_width(28)
        box.pack_start(label(title, "page-title", wrap=False), False, False, 0)
        return box

    def check(self, key, text, hint=None, sensitive=True):
        row = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        cb = Gtk.CheckButton(label=text)
        cb.set_active(self.ans[key] and sensitive)
        cb.set_sensitive(sensitive)
        cb.connect("toggled", lambda w: self.ans.__setitem__(key, w.get_active()) or self.update_buttons())
        row.pack_start(cb, False, False, 0)
        if hint:
            h = label(hint, "hint")
            h.set_margin_start(28)
            row.pack_start(h, False, False, 0)
        return row

    # ── stavba stránek (znovu po změně jazyka) ───────────────────────────
    def build(self):
        self.building = True
        for ch in self.stack.get_children():
            self.stack.remove(ch)
        for ch in self.sidebar.get_children():
            self.sidebar.remove(ch)

        self.pages = []   # (id, název kroku)
        self.add_page("lang", self.t("Jazyk", "Language"), self.page_lang())
        self.add_page("welcome", self.t("Vítej", "Welcome"), self.page_welcome())
        if self.d["OLD"]:
            self.add_page("old", self.t("Předchozí verze", "Previous version"), self.page_old(), scroll=False)
        self.add_page("options", self.t("Možnosti", "Options"), self.page_options())
        self.add_page("ntfy", self.t("Oznámení do mobilu", "Phone notifications"), self.page_ntfy())
        self.add_page("summary", self.t("Shrnutí", "Summary"), Gtk.Box())
        self.add_page("install", self.t("Instalace", "Installing"), self.page_install(), scroll=False)
        self.add_page("done", self.t("Hotovo", "Done"), self.page_done())

        # levý pruh
        try:
            pb = GdkPixbuf.Pixbuf.new_from_file_at_size(ICON, 72, 72)
            self.sidebar.pack_start(Gtk.Image.new_from_pixbuf(pb), False, False, 4)
        except GLib.Error:
            pass
        self.sidebar.pack_start(label("Snowflake\nProxy Tools", "sb-title", wrap=False, xalign=0.5), False, False, 0)
        self.sidebar.pack_start(label(self.t("verze ", "version ") + self.d.get("VERSION", "?"),
                                      "sb-version", wrap=False, xalign=0.5), False, False, 0)
        spacer = Gtk.Box()
        spacer.set_size_request(-1, 14)
        self.sidebar.pack_start(spacer, False, False, 0)
        self.step_labels = []
        for i, (_pid, name) in enumerate(self.pages):
            lb = label(f"{i + 1}   {name}", wrap=False)
            self.sidebar.pack_start(lb, False, False, 2)
            self.step_labels.append(lb)
        self.sidebar.pack_end(label(self.t("Vyrobeno s láskou\nod Maruš a Claude 💜", "Made with love\nby Maruš & Claude 💜"),
                                    "signature", wrap=False, xalign=0.5), False, False, 0)

        self.btn_cancel.set_label(self.t("Zrušit", "Cancel"))
        self.btn_back.set_label(self.t("‹ Zpět", "‹ Back"))
        self.set_title(self.t("Snowflake Proxy Tools — instalace", "Snowflake Proxy Tools — setup"))
        self.sidebar.show_all()
        self.stack.show_all()
        self.building = False

    def add_page(self, pid, name, widget, scroll=True):
        self.pages.append((pid, name))
        self.stack.add_named(self.scroll(widget) if scroll else widget, pid)

    @staticmethod
    def scroll(widget):
        """Stránka s posuvníkem pro případ, že se nevejde do okna."""
        sw = Gtk.ScrolledWindow()
        sw.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        sw.add(widget)
        return sw

    # 1 jazyk
    def page_lang(self):
        box = self.page_box("Vyber jazyk / Choose language")
        box.pack_start(label("Jazyk instalátoru, dashboardu a oznámení. Změnit ho jde i později v nastavení.\n"
                             "Language of the installer, the dashboard and notifications. You can change it later in the settings.",
                             "hint"), False, False, 0)
        rb_cs = Gtk.RadioButton.new_with_label(None, "Čeština")
        rb_en = Gtk.RadioButton.new_with_label_from_widget(rb_cs, "English")
        (rb_cs if self.lang == "cs" else rb_en).set_active(True)
        rb_cs.connect("toggled", lambda w: w.get_active() and self.set_lang("cs"))
        rb_en.connect("toggled", lambda w: w.get_active() and self.set_lang("en"))
        for rb in (rb_cs, rb_en):
            rb.set_margin_start(8)
            box.pack_start(rb, False, False, 0)
        return box

    def set_lang(self, lang):
        if lang != self.lang:
            self.lang = lang
            GLib.idle_add(self.rebuild)

    def rebuild(self):
        self.build()
        self.go(0)
        return False

    # 2 vítej + kontroly
    def page_welcome(self):
        box = self.page_box(self.t("Vítej! 🌨️", "Welcome! 🌨️"))
        box.pack_start(label(self.t(
            "Nainstaluji Snowflake Proxy Tools. Tvůj počítač se stane malým mostem, přes který se lidé "
            "v zemích s cenzurou dostanou na svobodný internet (projekt Tor).\n\n"
            "• Snowflake proxy v kontejneru Podman\n"
            "• fialový dashboard s přehledem, nastavením a diagnostikou\n"
            "• volitelně ikona u hodin a oznámení do mobilu přes ntfy\n\n"
            "Všechno jen do tvé domovské složky, nic do systému, žádné heslo.",
            "I will install Snowflake Proxy Tools. Your computer becomes a small bridge that helps people "
            "in censored countries reach the free internet (a Tor project).\n\n"
            "• Snowflake proxy in a Podman container\n"
            "• a purple dashboard with overview, settings and diagnostics\n"
            "• optionally a clock icon and phone notifications via ntfy\n\n"
            "Everything goes into your home folder only, nothing into the system, no password.")), False, False, 0)

        grid = Gtk.Grid(column_spacing=10, row_spacing=6)
        grid.set_margin_top(6)
        checks = [
            (self.d.get("ROOT") != "yes", self.t("běžný uživatel (ne root)", "normal user (not root)"),
             self.t("Nespouštěj instalátor jako root ani přes sudo.", "Do not run the installer as root or with sudo."), True),
            (self.d.get("SYSTEMD") == "yes", self.t("uživatelské služby systemd", "systemd user services"),
             self.t("Tvoje distribuce nepoužívá systemd, tady to nepoběží.", "Your distribution does not use systemd, this will not run here."), True),
            (bool(self.d.get("PODMAN")), "Podman",
             self.t("Chybí. Nainstaluj ho (Mint/Ubuntu/Debian: sudo apt install podman) a spusť instalátor znovu.",
                    "Missing. Install it (Mint/Ubuntu/Debian: sudo apt install podman) and run the installer again."), True),
            (self.d.get("CURL") == "yes", self.t("curl (pro oznámení do mobilu)", "curl (for phone notifications)"),
             self.t("Chybí, oznámení nepůjdou (sudo apt install curl). Zbytek ano.",
                    "Missing, notifications will not work (sudo apt install curl). Everything else will."), False),
        ]
        self.blocked = False
        for row, (ok, name, fix, required) in enumerate(checks):
            grid.attach(label("✔" if ok else ("✘" if required else "!"), "ok" if ok else ("bad" if required else "warn"),
                              wrap=False), 0, row, 1, 1)
            grid.attach(label(name if ok else f"{name}: {fix}", wrap=True), 1, row, 1, 1)
            if required and not ok:
                self.blocked = True
        box.pack_start(label(self.t("Kontrola počítače", "Computer check"), wrap=False, markup=False), False, False, 0)
        box.pack_start(grid, False, False, 0)
        return box

    # 3 předchozí verze
    def page_old(self):
        box = self.page_box(self.t("Předchozí verze", "Previous version"))
        box.pack_start(label(self.t(
            f"Našla jsem soubory z dřívější instalace. Zazálohuju je do\n{self.d.get('BACKUP', '')}\n"
            "a nahradím novou verzí. Tvůj kanál ntfy převezmu.",
            f"I found files from an earlier installation. I will back them up to\n{self.d.get('BACKUP', '')}\n"
            "and replace them with the new version. Your ntfy channel will be kept.")), False, False, 0)
        sw = Gtk.ScrolledWindow()
        sw.set_vexpand(True)
        sw.add(label("\n".join("• " + f for f in self.d["OLD"]), "hint", wrap=False, selectable=True))
        box.pack_start(sw, True, True, 0)
        return box

    # 4 možnosti
    def page_options(self):
        box = self.page_box(self.t("Možnosti", "Options"))
        box.pack_start(self.check("ICON", self.t("Ikona „Snowflake Dashboard“ na ploše", "“Snowflake Dashboard” icon on the desktop"),
                                  self.t(f"Do složky {self.d.get('DESKTOP', '')}. V menu aplikací bude dashboard vždycky.",
                                         f"In {self.d.get('DESKTOP', '')}. The dashboard is always in the app menu.")), False, False, 0)
        tray_ok = self.d.get("TRAY") == "yes"
        box.pack_start(self.check("TRAY", self.t("Ikona v liště u hodin", "Icon in the tray next to the clock"),
                                  self.t("Kliknutím otevřeš dashboard nebo diagnostiku, proxy zastavíš a spustíš.",
                                         "Click it to open the dashboard or diagnostics, stop and start the proxy.")
                                  if tray_ok else
                                  self.t("Na tomhle počítači nejde: chybí knihovna AppIndicator (viz návod).",
                                         "Not available here: the AppIndicator library is missing (see the guide)."),
                                  sensitive=tray_ok), False, False, 0)
        box.pack_start(self.check("AUTOSTART", self.t("Spouštět Snowflake po zapnutí počítače", "Start Snowflake when the computer starts"),
                                  self.t("Poběží na pozadí, i když nebudeš přihlášená.", "It runs in the background even when you are not logged in.")),
                       False, False, 0)
        box.pack_start(self.check("START", self.t("Spustit Snowflake hned po instalaci", "Start Snowflake right after installing"),
                                  self.t("Poprvé se stáhne pár desítek MB, může to chvíli trvat.",
                                         "The first start downloads a few dozen MB, it can take a while.")), False, False, 0)
        return box

    # 5 oznámení
    def page_ntfy(self):
        box = self.page_box(self.t("Oznámení do mobilu", "Phone notifications"))
        curl_ok = self.d.get("CURL") == "yes"
        existing = self.d.get("TOPICS_MASKED", "")
        box.pack_start(label(self.t(
            "Souhrn do mobilu přes appku ntfy a upozornění, když proxy neběží. Registrace není potřeba: "
            "v appce ntfy si jen vymyslíš název kanálu a stejný napíšeš sem. Nastavit to jde i později v dashboardu (klávesa N).",
            "A summary on your phone via the ntfy app and an alert when the proxy is down. No registration: "
            "just make up a channel name in the ntfy app and type the same one here. You can also set it up later in the dashboard (key N).")),
            False, False, 0)
        box.pack_start(self.check("NTFY", self.t("Posílat oznámení do mobilu", "Send notifications to my phone"),
                                  None if curl_ok else self.t("Nejde: chybí program curl.", "Not available: curl is missing."),
                                  sensitive=curl_ok), False, False, 0)
        if existing:
            box.pack_start(label(self.t(f"Tvůj kanál z předchozí instalace zůstane: {existing}",
                                        f"Your channel from the previous installation stays: {existing}"), "ok"), False, False, 0)

        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        row.pack_start(label(self.t("Nový kanál:", "New channel:") if existing else self.t("Název kanálu:", "Channel name:"),
                             wrap=False), False, False, 0)
        self.topic_entry = Gtk.Entry()
        self.topic_entry.set_visibility(False)
        self.topic_entry.set_placeholder_text("SEM-NAPIS-NAZEV-KANALU" if self.lang == "cs" else "TYPE-YOUR-CHANNEL-NAME")
        self.topic_entry.set_text(self.ans["TOPIC"])
        self.topic_entry.set_width_chars(32)
        self.topic_entry.connect("changed", self.on_topic)
        row.pack_start(self.topic_entry, True, True, 0)
        show = Gtk.CheckButton(label=self.t("zobrazit", "show"))
        show.connect("toggled", lambda w: self.topic_entry.set_visibility(w.get_active()))
        row.pack_start(show, False, False, 0)
        row.set_sensitive(curl_ok)
        box.pack_start(row, False, False, 0)
        self.topic_msg = label("", "hint")
        box.pack_start(self.topic_msg, False, False, 0)
        box.pack_start(label(self.t("⚠️ Název kanálu je tajný: kdo ho zná, vidí tvoje oznámení. Jen písmena, číslice, _ a -.",
                                    "⚠️ The channel name is secret: anyone who knows it can read your notifications. Only letters, digits, _ and -."),
                             "hint"), False, False, 0)
        box.pack_start(self.check("TEST", self.t("Po instalaci poslat zkušební oznámení", "Send a test notification after installing"),
                                  sensitive=curl_ok), False, False, 0)
        self.on_topic(self.topic_entry)
        return box

    def on_topic(self, entry):
        self.ans["TOPIC"] = entry.get_text().strip()
        self.update_buttons()

    def ntfy_problem(self):
        """Text chyby na stránce oznámení, nebo None."""
        topic = self.ans["TOPIC"]
        if topic and not TOPIC_RE.match(topic):
            return self.t("Tenhle název ntfy nepřijme: jen písmena, číslice, _ a -, bez mezer.",
                          "ntfy will not accept this name: only letters, digits, _ and -, no spaces.")
        if self.ans["NTFY"] and not topic and not self.d.get("TOPICS_MASKED"):
            return self.t("Napiš název kanálu, nebo oznámení vypni.", "Type a channel name, or turn notifications off.")
        return None

    # 6 shrnutí (sestaví se při zobrazení)
    def fill_summary(self):
        old = self.stack.get_child_by_name("summary")
        self.stack.remove(old)
        box = self.page_box(self.t("Shrnutí", "Summary"))
        yes, no = "✔", "–"
        notif = self.ans["NTFY"] and (self.ans["TOPIC"] or self.d.get("TOPICS_MASKED"))
        items = [
            (True, self.t("Snowflake proxy, dashboard a diagnostika do tvé domovské složky",
                          "Snowflake proxy, dashboard and diagnostics into your home folder")),
            (bool(self.d["OLD"]), self.t("záloha předchozí verze", "backup of the previous version")),
            (self.ans["ICON"], self.t("ikona na ploše", "desktop icon")),
            (self.ans["TRAY"] and self.d.get("TRAY") == "yes", self.t("ikona v liště u hodin", "tray icon next to the clock")),
            (self.ans["AUTOSTART"], self.t("spouštění po zapnutí počítače", "start when the computer starts")),
            (bool(notif), self.t("oznámení do mobilu přes ntfy", "phone notifications via ntfy")),
            (bool(notif) and self.ans["TEST"], self.t("zkušební oznámení", "test notification")),
            (self.ans["START"], self.t("spustit Snowflake hned", "start Snowflake right away")),
        ]
        items = [it for i, it in enumerate(items)
                 if not (i == 1 and not self.d["OLD"]) and not (i == 3 and self.d.get("TRAY") != "yes")]
        grid = Gtk.Grid(column_spacing=10, row_spacing=6)
        for row, (on, text) in enumerate(items):
            grid.attach(label(yes if on else no, "ok" if on else "hint", wrap=False), 0, row, 1, 1)
            grid.attach(label(text, None if on else "hint"), 1, row, 1, 1)
        box.pack_start(grid, False, False, 0)
        box.pack_start(label(self.t("Klikni na „Instalovat“. Nic se nestane, dokud to neuděláš.",
                                    "Click “Install”. Nothing happens until you do."), "hint"), False, False, 8)
        wrapped = self.scroll(box)
        wrapped.show_all()
        self.stack.add_named(wrapped, "summary")
        # pořadí ve stacku nevadí, přepíná se podle jména

    # 7 instalace
    def page_install(self):
        box = self.page_box(self.t("Instaluji…", "Installing…"))
        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        self.spinner = Gtk.Spinner()
        row.pack_start(self.spinner, False, False, 0)
        self.inst_status = label(self.t("Připravuji…", "Preparing…"))
        row.pack_start(self.inst_status, True, True, 0)
        box.pack_start(row, False, False, 0)
        self.progress = Gtk.ProgressBar()
        box.pack_start(self.progress, False, False, 0)
        sw = Gtk.ScrolledWindow()
        sw.set_vexpand(True)
        self.log_view = Gtk.TextView()
        self.log_view.set_editable(False)
        self.log_view.set_cursor_visible(False)
        self.log_view.set_wrap_mode(Gtk.WrapMode.WORD_CHAR)
        self.log_view.get_style_context().add_class("log")
        sw.add(self.log_view)
        box.pack_start(sw, True, True, 0)
        return box

    # 8 hotovo (doplní se po instalaci)
    def page_done(self):
        box = self.page_box(self.t("Hotovo! 🌨️", "Done! 🌨️"))
        self.done_box = box
        return box

    # ── navigace ─────────────────────────────────────────────────────────
    def go(self, idx):
        self.idx = idx
        pid = self.pages[idx][0]
        if pid == "summary":
            self.fill_summary()
        self.stack.set_visible_child_name(pid)
        for i, lb in enumerate(self.step_labels):
            ctx = lb.get_style_context()
            for c in ("step-current", "step-done", "step-todo"):
                ctx.remove_class(c)
            ctx.add_class("step-current" if i == idx else ("step-done" if i < idx else "step-todo"))
        self.update_buttons()
        if pid == "install" and not self.installing and not self.finished:
            self.start_install()

    def update_buttons(self):
        if getattr(self, "building", False) or not hasattr(self, "idx") or self.idx >= len(self.pages):
            return
        pid = self.pages[self.idx][0]
        self.btn_back.set_visible(pid not in ("lang", "install", "done"))
        self.btn_cancel.set_visible(pid not in ("install", "done"))
        if pid == "summary":
            self.btn_next.set_label(self.t("Instalovat", "Install"))
        elif pid == "done":
            self.btn_next.set_label(self.t("Zavřít", "Close"))
        else:
            self.btn_next.set_label(self.t("Další ›", "Next ›"))
        ok = True
        if pid == "welcome" and self.blocked:
            ok = False
        if pid == "ntfy":
            prob = self.ntfy_problem()
            self.topic_msg.set_text(prob or "")
            ctx = self.topic_msg.get_style_context()
            (ctx.add_class if prob else ctx.remove_class)("bad")
            ok = prob is None
        if pid == "install":
            ok = False
        self.btn_next.set_sensitive(ok)

    def on_next(self, _b):
        pid = self.pages[self.idx][0]
        if pid == "done":
            Gtk.main_quit()
            return
        self.go(self.idx + 1)

    def on_back(self, _b):
        if self.idx > 0:
            self.go(self.idx - 1)

    def on_delete(self, *_a):
        if self.installing:
            return True          # během instalace okno nezavírat
        Gtk.main_quit()
        return False

    # ── instalace ────────────────────────────────────────────────────────
    def start_install(self):
        self.installing = True
        self.spinner.start()
        self.buf = self.log_view.get_buffer()
        self.steps_seen = 0
        self.warnings, self.test_msg, self.error, self.icon_done = [], None, None, "no"
        yn = lambda v: "yes" if v else "no"   # noqa: E731
        answers = {
            "LANG": self.lang,
            "ICON": yn(self.ans["ICON"]),
            "TRAY": yn(self.ans["TRAY"] and self.d.get("TRAY") == "yes"),
            "AUTOSTART": yn(self.ans["AUTOSTART"]),
            "NTFY": yn(self.ans["NTFY"]),
            "TEST": yn(self.ans["TEST"]),
            "START": yn(self.ans["START"]),
        }
        if self.ans["TOPIC"]:
            answers["TOPIC"] = self.ans["TOPIC"]
        data = "".join(f"{k}={v}\n" for k, v in answers.items())
        self.proc = subprocess.Popen(["bash", INSTALL, "--apply"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                     stderr=subprocess.STDOUT, text=True, start_new_session=True)
        self.proc.stdin.write(data)
        self.proc.stdin.close()
        threading.Thread(target=self.reader, daemon=True).start()

    def reader(self):
        for line in self.proc.stdout:
            kind, _, text = line.rstrip("\n").partition("\t")
            GLib.idle_add(self.on_line, kind, text)
        rc = self.proc.wait()
        GLib.idle_add(self.on_finished, rc)

    def append(self, text):
        self.buf.insert(self.buf.get_end_iter(), text + "\n")

    def on_line(self, kind, text):
        if kind == "STEP":
            self.steps_seen += 1
            self.inst_status.set_text(text)
            self.progress.set_fraction(min(0.95, self.steps_seen / 9))
            self.append("• " + text)
        elif kind == "WARN":
            self.warnings.append(text)
            self.append("! " + text)
        elif kind == "ERROR":
            self.error = text
            self.append("✘ " + text)
        elif kind in ("TEST_OK", "TEST_FAIL"):
            self.test_msg = (kind == "TEST_OK", text)
            self.append(("✔ " if kind == "TEST_OK" else "✘ ") + text)
        elif kind == "DONE":
            self.icon_done = text
        elif kind:
            self.append(line_clean(kind + (" " + text if text else "")))
        return False

    def on_finished(self, rc):
        self.installing = False
        self.finished = True
        self.spinner.stop()
        self.progress.set_fraction(1.0)
        self.fill_done(rc == 0 and not self.error)
        self.go([p[0] for p in self.pages].index("done"))
        return False

    def fill_done(self, ok):
        box = self.done_box
        for ch in box.get_children()[1:]:
            box.remove(ch)
        title = box.get_children()[0]
        if not ok:
            title.set_text(self.t("Instalace se nepovedla", "Installation failed"))
            box.pack_start(label(self.error or self.t("Neznámá chyba.", "Unknown error."), "bad"), False, False, 0)
            box.pack_start(label(self.t("Záznam instalace: ~/.local/share/snowflake-proxy-tools/install.log",
                                        "Install log: ~/.local/share/snowflake-proxy-tools/install.log"), "hint",
                                 selectable=True), False, False, 0)
            box.show_all()
            return
        where = self.t("ikonou na ploše nebo v menu aplikací", "with the desktop icon or from the app menu") \
            if self.icon_done == "yes" else self.t("v menu aplikací (Snowflake Dashboard)", "from the app menu (Snowflake Dashboard)")
        box.pack_start(label(self.t(
            f"Snowflake Proxy Tools jsou nainstalované. Dashboard otevřeš {where}.\n\n"
            "V dashboardu: R = načíst čísla znovu, P = restartovat proxy, N = nastavení, T = diagnostika, "
            "Q = zavřít okno, X = vypnout Snowflake úplně.",
            f"Snowflake Proxy Tools are installed. Open the dashboard {where}.\n\n"
            "In the dashboard: R = reload numbers, P = restart proxy, N = settings, T = diagnostics, "
            "Q = close window, X = turn Snowflake off completely.")), False, False, 0)
        if self.test_msg:
            box.pack_start(label(self.test_msg[1], "ok" if self.test_msg[0] else "bad"), False, False, 0)
        for w in self.warnings:
            box.pack_start(label("! " + w, "warn"), False, False, 0)
        box.pack_start(label(self.t("Odinstalace: v menu aplikací „Odinstalovat Snowflake Proxy Tools“.",
                                    "Uninstall: “Uninstall Snowflake Proxy Tools” in the app menu."), "hint"), False, False, 0)
        btn = Gtk.Button(label=self.t("Otevřít dashboard", "Open dashboard"))
        btn.set_halign(Gtk.Align.START)
        btn.connect("clicked", self.open_dashboard)
        box.pack_start(btn, False, False, 6)
        box.show_all()

    def open_dashboard(self, _b):
        path = os.path.join(os.environ.get("XDG_DATA_HOME", os.path.join(HOME, ".local/share")),
                            "applications", "snowflake-dashboard.desktop")
        try:
            with open(path, encoding="utf-8") as f:
                for line in f:
                    if line.startswith("Exec="):
                        subprocess.Popen(shlex.split(line[5:].strip()), start_new_session=True)
                        return
        except OSError:
            pass


def line_clean(s):
    return s.replace("\t", " ")


def main():
    Wizard()
    Gtk.main()
    return 0


if __name__ == "__main__":
    sys.exit(main())
