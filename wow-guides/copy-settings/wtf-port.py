#!/usr/bin/env python3
"""wtf-port.py - copy WoW character and addon settings from one client to another
(for example live -> PTR), renaming the realm (and optionally the character
GUIDs) inside the addons' SavedVariables, and optionally filling extra
characters (a second copy of the same character) with the same settings.

Python 3.8+, standard library only. Works on Windows and macOS.
Close BOTH game clients before running it. Log in once with every target
character on the target client first, so its folders exist.

Example (macOS or Linux; on Windows use py instead of python3 and C:\\... paths):

  python3 wtf-port.py \\
    --src "/Applications/World of Warcraft/_anniversary_/WTF" \\
    --dst "/Applications/World of Warcraft/_classic_era_ptr_/WTF" \\
    --src-account MYACCOUNT --dst-account "123456789#2" \\
    --src-realm "Thunderstrike" --dst-realm "Classic Anniversary PTR Realm" \\
    --char "Mychar=Mychar,Mychars" \\
    --skip TradeSkillMaster --config

Character GUIDs (optional, /dump UnitGUID("player") in game on each one):
    --char "Mychar@Player-1111-0AAAAAAA=Mychar@Player-2222-0BBBBBBB,Mychars@Player-2222-0CCCCCCC"

Run with --dry-run first: it only reports what it would do.
"""
import argparse, datetime, hashlib, os, re, shutil, struct, sys, time

LETTER = r"A-Za-z\x80-\xff"
ACCOUNT_FILES = ["bindings-cache.wtf", "macros-cache.txt", "config-cache.wtf", "edit-mode-cache-account.txt"]
CHAR_FILES = ["config-cache.wtf", "macros-cache.txt", "layout-local.txt", "chat-cache.txt",
              "edit-mode-cache-character.txt", "tts-cache-character.txt"]
# cache.md5 record slot of each file (24-byte records: md5, little-endian unix time, 4 pad bytes)
ACCOUNT_MD5 = {0: "config-cache.wtf", 1: "bindings-cache.wtf", 2: "macros-cache.txt", 5: "edit-mode-cache-account.txt"}
CHAR_MD5 = {0: "config-cache.wtf", 2: "macros-cache.txt", 3: "layout-local.txt", 4: "chat-cache.txt",
            5: "tts-cache-character.txt", 8: "edit-mode-cache-character.txt"}
SYNC_CVARS = ["synchronizeSettings", "synchronizeConfig", "synchronizeBindings", "synchronizeMacros", "synchronizeChatFrames"]
# Config.wtf lines that belong to the installation, never copied between clients
INSTALL_CVARS = re.compile(r"^(portal|agentUID|lastCharacterIndex|CACHE-.*|engineSurvey.*|ClientSettings_.*|hwDetect|"
                           r"plunderstormRealm|currentGameMode|accountName|accountList|realmName|realmList.*|gxAdapter)$")


def latin(b):  # bytes <-> str without changing a single byte
    return b.decode("latin-1")


def u8(s):     # a name as it appears in a file (UTF-8 bytes read as latin-1)
    return s.encode("utf-8").decode("latin-1")


def norm(realm):
    return realm.replace(" ", "").replace("-", "").replace("'", "")


class Char:
    def __init__(self, spec):
        src, _, dst = spec.partition("=")
        self.name, self.guid = self._split(src)
        targets = [self._split(x) for x in (dst.split(",") if dst else [src])]
        self.targets = [t for t in targets if t[0]]

    @staticmethod
    def _split(s):
        n, _, g = s.strip().partition("@")
        return n.strip(), (g.strip() or None)


# ---------------------------------------------------------------- Lua table walker
class Walker:
    """Walks a SavedVariables file and records where each table entry starts and ends."""

    def __init__(self, text, match):
        self.t, self.i, self.match, self.edits = text, 0, match, []

    def ws(self):
        t = self.t
        while self.i < len(t):
            if t[self.i] in " \t\r\n":
                self.i += 1
            elif t.startswith("--", self.i):
                j = t.find("\n", self.i)
                self.i = len(t) if j < 0 else j
            else:
                break

    def string(self):
        t, q, j = self.t, self.t[self.i], self.i + 1
        while t[j] != q:
            j += 2 if t[j] == "\\" else 1
        raw, self.i = t[self.i + 1:j], j + 1
        return raw

    def value(self, look):
        self.ws()
        c = self.t[self.i]
        if c == "{":
            self.table(look)
        elif c in "\"'":
            self.string()
        else:
            self.i = re.compile(r"[^\s,}\]]+").match(self.t, self.i).end()

    def table(self, look):
        t = self.t
        self.i += 1
        while True:
            self.ws()
            if t[self.i] == "}":
                self.i += 1
                return
            start, raw = self.i, None
            if t[self.i] == "[":
                self.i += 1
                self.ws()
                if t[self.i] in "\"'":
                    raw = self.string()
                else:
                    self.value(False)
                self.ws()
                self.i += 1  # ]
                self.ws()
                self.i += 1  # =
            hit = self.match(raw) if (look and raw is not None) else None
            self.value(look and not hit)
            j = self.i
            while j < len(t) and t[j] in " \t":
                j += 1
            if j < len(t) and t[j] in ",;":
                j += 1
            while j < len(t) and t[j] in " \t":
                j += 1
            if t.startswith("--", j):
                k = t.find("\n", j)
                j = len(t) if k < 0 else k
            if t.startswith("\r\n", j):
                j += 2
            elif t.startswith("\n", j):
                j += 1
            self.i = j
            if hit:
                line = t.rfind("\n", 0, start) + 1
                if t[line:start].strip() == "":
                    self.edits.append((line, j, raw, hit))

    def run(self):
        t = self.t
        while True:
            self.ws()
            if self.i >= len(t):
                return
            m = re.compile(r"[A-Za-z_][A-Za-z0-9_]*\s*=").match(t, self.i)
            if not m:
                raise ValueError("unexpected text at byte %d" % self.i)
            self.i = m.end()
            self.value(True)


# ---------------------------------------------------------------- conversion
class Converter:
    def __init__(self, a):
        self.src_realm, self.dst_realm = u8(a.src_realm), u8(a.dst_realm)
        self.chars = a.chars

    def convert(self, text, target_file_text):
        """realm + GUID rename, then one entry per target character for every key naming a source character"""
        new_sp, new_no = self.dst_realm, norm(self.dst_realm)
        normalised = new_sp != new_no and target_file_text is not None and new_no in target_file_text
        old_sp, old_no = self.src_realm, norm(self.src_realm)
        if normalised:  # this addon writes "Name-Realm" without spaces; keep its realm fields spaced
            text = re.sub(r'(\["realm"\] = ")' + re.escape(old_sp) + '"', lambda m: m.group(1) + new_sp + '"', text)
            text = text.replace(old_sp, new_no)
            if old_no != old_sp:
                text = text.replace(old_no, new_no)
        else:
            text = text.replace(old_sp, new_sp)
            if old_no != old_sp:
                text = re.sub(r"(?<=-)" + re.escape(old_no) + r"(?![" + LETTER + "])", new_sp, text)
        for c in self.chars:
            if c.guid and c.targets[0][1]:
                for old, new in self._guid_forms(c.guid, c.targets[0][1]):
                    text = text.replace(old, new)
        realm = "(?:" + re.escape(new_sp) + "|" + re.escape(new_no) + ")"
        rules = []
        for c in self.chars:
            first = c.targets[0]
            pat = re.compile(r"(?<![" + LETTER + r"])" + re.escape(u8(c.name)) + r"(?=\s?-\s?" + realm +
                             r"|\s?-\s?[A-Za-z]+ - " + realm + r"| of " + realm + r"|@" + realm + r"|_" + realm + ")")
            rules.append((c, pat, first))
        if not any(len(c.targets) > 1 or c.targets[0][0] != c.name for c in self.chars):
            return text, 0

        def match(raw):
            for c, pat, first in rules:
                g = first[1] and self._hex(first[1])
                if pat.search(raw) or (g and g in raw):
                    return (c, pat)
            return None

        w = Walker(text, match)
        w.run()
        out, n = text, 0
        for line, end, raw, (c, pat) in sorted(w.edits, key=lambda e: -e[0]):
            entry = out[line:end]
            copies = []
            for tname, tguid in c.targets:
                key = pat.sub(u8(tname), raw)
                g0, g1 = c.targets[0][1], tguid
                if g0 and g1:
                    for old, new in self._guid_forms(g0, g1):
                        key = key.replace(old, new)
                copies.append(entry.replace('"' + raw + '"', '"' + key + '"', 1))
            keep_original = c.name in [t[0] for t in c.targets]
            new = (entry if keep_original else "") + "".join(x for x in copies if x != entry)
            out = out[:line] + new + out[end:]
            n += 1
        return out, n

    @staticmethod
    def _hex(guid):
        return guid.split("-")[-1]

    def _guid_forms(self, old, new):
        o, n = old.split("-"), new.split("-")
        forms = [(old, new)]
        if len(o) == 3 and len(n) == 3:
            forms += [(o[1] + "-" + o[2], n[1] + "-" + n[2]), (o[2], n[2])]
        return forms


# ---------------------------------------------------------------- helpers
def read(p):
    with open(p, "rb") as f:
        return latin(f.read())


def write(p, text, dry):
    if not dry:
        with open(p, "wb") as f:
            f.write(text.encode("latin-1"))


def enabled_addons(path):
    out = {}
    if os.path.exists(path):
        for line in read(path).replace("\r", "").split("\n"):
            m = re.match(r"(.+?): (enabled|disabled)$", line)
            if m:
                out[m.group(1)] = m.group(2) == "enabled"
    return out


def update_md5(folder, slots, dry):
    p = os.path.join(folder, "cache.md5")
    b = bytearray(open(p, "rb").read()) if os.path.exists(p) else bytearray(240)
    if len(b) < 240:
        b += bytearray(240 - len(b))
    now = int(time.time())
    for i, name in slots.items():
        f = os.path.join(folder, name)
        if os.path.exists(f):
            b[i * 24:i * 24 + 16] = hashlib.md5(open(f, "rb").read()).digest()
            b[i * 24 + 16:i * 24 + 20] = struct.pack("<I", now)
    if not dry:
        open(p, "wb").write(bytes(b))


def config_lines(path):
    lines = []
    if os.path.exists(path):
        for l in read(path).replace("\r", "").split("\n"):
            m = re.match(r"SET (\S+) (.*)$", l)
            if m:
                lines.append((m.group(1), m.group(2)))
    return lines


# ---------------------------------------------------------------- main
def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--src", required=True, help="WTF folder of the client to copy from")
    ap.add_argument("--dst", required=True, help="WTF folder of the client to copy to")
    ap.add_argument("--src-account", required=True, help="folder name under <src>/Account")
    ap.add_argument("--dst-account", required=True, help="folder name under <dst>/Account")
    ap.add_argument("--src-realm", required=True)
    ap.add_argument("--dst-realm", required=True)
    ap.add_argument("--char", action="append", required=True, dest="charspecs",
                    help='"Name" or "Name=Target1,Target2" (each part may carry @GUID)')
    ap.add_argument("--skip", action="append", default=[], help="addon to leave out and disable (repeatable)")
    ap.add_argument("--config", action="store_true", help="also copy Config.wtf settings (graphics, sound, UI scale)")
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args()
    a.chars = [Char(s) for s in a.charspecs]
    dry = a.dry_run

    sacc = os.path.join(a.src, "Account", a.src_account)
    dacc = os.path.join(a.dst, "Account", a.dst_account)
    srealm, drealm = os.path.join(sacc, a.src_realm), os.path.join(dacc, a.dst_realm)
    problems = []
    for p in [sacc, dacc, srealm, drealm]:
        if not os.path.isdir(p):
            problems.append("missing folder: " + p)
    for c in a.chars:
        if not os.path.isdir(os.path.join(srealm, c.name)):
            problems.append("source character folder missing: " + c.name)
        for t, _ in c.targets:
            if not os.path.isdir(os.path.join(drealm, t)):
                problems.append("target character folder missing (log in with %s once): %s" % (t, t))
    if problems:
        sys.exit("\n".join(problems))

    if not dry:
        stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
        backup = os.path.normpath(a.dst) + "-backup-" + stamp
        shutil.copytree(a.dst, backup)
        print("backup of the target WTF:", backup)

    conv = Converter(a)
    skip = set(a.skip)
    skip_re = re.compile(r"^(" + "|".join(re.escape(s) for s in skip) + r")(_.*)?$") if skip else None
    skipped = (lambda addon: bool(skip_re and skip_re.match(addon)))

    # addons enabled for any source character
    enabled = set()
    for c in a.chars:
        enabled |= {k for k, v in enabled_addons(os.path.join(srealm, c.name, "AddOns.txt")).items() if v}

    # account SavedVariables
    ssv, dsv = os.path.join(sacc, "SavedVariables"), os.path.join(dacc, "SavedVariables")
    os.makedirs(dsv, exist_ok=True)
    for f in sorted(os.listdir(ssv)):
        if not f.endswith(".lua"):
            continue
        addon = f[:-4]
        if (addon not in enabled and not addon.startswith("Blizzard_")) or skipped(addon):
            continue
        target = os.path.join(dsv, f)
        try:
            text, n = conv.convert(read(os.path.join(ssv, f)), read(target) if os.path.exists(target) else None)
        except Exception as e:  # leave a file it can't read alone
            print("  skipped %s: %s" % (f, e))
            continue
        write(target, text, dry)
        print("  account  %-32s %s" % (f, ("%d character entries copied" % n) if n else ""))

    for f in ACCOUNT_FILES:
        if os.path.exists(os.path.join(sacc, f)):
            if not dry:
                shutil.copyfile(os.path.join(sacc, f), os.path.join(dacc, f))
            print("  account  " + f)
    update_md5(dacc, ACCOUNT_MD5, dry)

    # characters
    for c in a.chars:
        sc = os.path.join(srealm, c.name)
        for tname, _ in c.targets:
            dc = os.path.join(drealm, tname)
            for f in CHAR_FILES:
                if os.path.exists(os.path.join(sc, f)):
                    if not dry:
                        shutil.copyfile(os.path.join(sc, f), os.path.join(dc, f))
            addons = read(os.path.join(sc, "AddOns.txt")) if os.path.exists(os.path.join(sc, "AddOns.txt")) else ""
            if skip:
                addons = re.sub(r"(?m)^(.+?): enabled", lambda m: m.group(1) + (": disabled" if skipped(m.group(1)) else ": enabled"), addons)
            write(os.path.join(dc, "AddOns.txt"), addons, dry)
            scs, dcs = os.path.join(sc, "SavedVariables"), os.path.join(dc, "SavedVariables")
            os.makedirs(dcs, exist_ok=True)
            n = 0
            if os.path.isdir(scs):
                for f in os.listdir(scs):
                    if f.endswith(".lua") and not skipped(f[:-4]):
                        target = os.path.join(dcs, f)
                        try:
                            text, _ = conv.convert(read(os.path.join(scs, f)), read(target) if os.path.exists(target) else None)
                        except Exception as e:
                            print("  skipped %s/%s: %s" % (tname, f, e))
                            continue
                        write(target, text, dry)
                        n += 1
            update_md5(dc, CHAR_MD5, dry)
            print("  character %s -> %s: files + %d SavedVariables" % (c.name, tname, n))

    # Config.wtf: settings sync off (so the copied files win), optionally the source's settings
    dcfg = os.path.join(a.dst, "Config.wtf")
    cfg = dict(config_lines(dcfg))
    if a.config:
        for k, v in config_lines(os.path.join(a.src, "Config.wtf")):
            if not INSTALL_CVARS.match(k):
                cfg[k] = v
    for k in SYNC_CVARS:
        cfg[k] = '"0"'
    write(dcfg, "".join("SET %s %s\n" % kv for kv in cfg.items()), dry)
    print("  Config.wtf: settings sync off" + (", settings copied" if a.config else ""))
    print("dry run - nothing written" if dry else "done")


if __name__ == "__main__":
    main()
