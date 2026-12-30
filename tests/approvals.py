"""Checks that turning approvals on and off never disturbs the rest of Claude Code's settings.
Runs against made-up settings in a temporary home folder:  python3 tests/approvals.py"""
import glob, json, os, shutil, stat, subprocess, sys, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONTENTS = "Ember.app/Contents"
OTHER = {"matcher": "Bash", "hooks": [{"type": "command", "command": "~/bin/mine.sh"}]}
failed = 0

def check(name, ok):
    global failed
    print(("ok    " if ok else "FAIL  ") + name); failed += not ok

def home(text=None, mode=0o600):
    h = tempfile.mkdtemp(); os.mkdir(h + "/.claude"); f = h + "/.claude/settings.json"
    shutil.copytree(os.path.join(ROOT, CONTENTS), f"{h}/Applications/{CONTENTS}")
    if text is not None:
        with open(f, "w", encoding="utf-8") as out: out.write(text)
        os.chmod(f, mode)
    return h, f

def run(h, what, app=None):
    script = f"{app or h + '/Applications'}/{CONTENTS}/Resources/approvals"
    p = subprocess.run(["/usr/bin/python3", "-I", script, what], env={"HOME": h, "PATH": "/usr/bin:/bin"}, capture_output=True, text=True)
    return p.returncode, p.stdout + p.stderr

def read(f):
    with open(f, encoding="utf-8") as i: return i.read()

both = {"model": "opus", "env": {"NOTE": "café ✓"}, "hooks": {"Stop": [OTHER], "PermissionRequest": [OTHER]}, "z": 1, "a": 2}
for name, text in {
    "two spaces": json.dumps({"z": 1, "a": {"b": []}}, indent=2) + "\n",
    "tabs, no last newline": json.dumps(both, indent="\t", ensure_ascii=False),
    "other hooks beside ours": json.dumps(both, indent=4, ensure_ascii=False) + "\n",
}.items():
    h, f = home(text)
    c, _ = run(h, "on"); d = json.loads(read(f)); ours = d["hooks"]["PermissionRequest"][-1]["hooks"][0]["command"]
    check(f"{name}: on adds the hook", c == 0 and ours.strip("'").endswith("/EmberAsk") and run(h, "status")[1] == "on\n")
    run(h, "on"); check(f"{name}: on twice adds it once", read(f).count("EmberAsk") == 1)
    run(h, "off"); check(f"{name}: off restores the file exactly", read(f) == text)
    check(f"{name}: a copy was saved", any(read(c) == text for c in glob.glob(f + ".before-ember-*")))
    check(f"{name}: still private", stat.S_IMODE(os.stat(f).st_mode) == 0o600)

h, f = home(); check("no settings yet: on makes them", run(h, "on")[0] == 0 and "EmberAsk" in read(f) and stat.S_IMODE(os.stat(f).st_mode) == 0o600)
h, f = home(); run(h, "off"); check("no settings yet: off makes nothing", not os.path.exists(f))
for bad in ['{"a": 1,}', '// note\n{}', '[]', '{"hooks": []}', '{"hooks": {"PermissionRequest": {}}}']:
    h, f = home(bad); c, said = run(h, "on"); check(f"refuses {bad!r} and leaves it alone", c != 0 and read(f) == bad and "Nothing was changed" in said)
h, f = home("{}\n"); c, said = run(h, "on", ROOT)
check("refuses to approve from a copy in a project folder", c != 0 and read(f) == "{}\n" and "Nothing was changed" in said)
h, f = home("{}\n"); real = h + "/dotfiles.json"; os.rename(f, real); os.symlink(real, f); run(h, "on")
check("a linked settings file stays a link", os.path.islink(f) and "EmberAsk" in read(real))
check("its copy stays out of the linked folder", not glob.glob(real + ".before-ember-*") and len(glob.glob(f + ".before-ember-*")) == 1)
shared = {"hooks": {"PermissionRequest": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "~/.claude/hooks/EmberAsk"}, OTHER["hooks"][0]]}]}}
h, f = home(json.dumps(shared, indent=2)); run(h, "off")
check("off keeps a hook that shares our group", json.loads(read(f)) == {"hooks": {"PermissionRequest": [OTHER]}})
sys.exit(1 if failed else 0)
