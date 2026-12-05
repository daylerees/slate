"""Wrong passwords before the lock and login screens wait (Settings → Security → Wrong passwords).
bin/slate-faillock, run as root (a stand-in `id` says so) from a scratch copy of
/usr/local/libexec/slate with a scratch /etc: it takes only three numbers in range, changes only
their lines in faillock.conf, keeps the file as it was and puts it back, and won't touch a link.
scripts/faillock.py status reads the numbers as the lock screen does, and says when Slate can't
change them (NixOS, or nothing using pam_faillock)."""
import json
import os

import slate
from slate import Case, run
from stubs import Stubs

HELPER = slate.path("shell", "bin", "slate-faillock")
STATUS = slate.path("shell", "scripts", "faillock.py")

ARCH = """# Configuration for locking the user after multiple failed
# authentication attempts.
#
# The number of failures before the user is locked out.
# deny = 3
#
# The length of the interval during which the consecutive
# authentication failures must happen for the user account
# lock out.
# fail_interval = 900
#
# The access will be re-enabled after n seconds after the lock out.
# unlock_time = 600
silent
"""


class RootHelper(Case):
    scratch = True

    def setUp(self):
        super().setUp()
        self.s = Stubs(self.h)
        self.target = os.path.join(self.h.dir, "libexec", "slate")
        self.etc = os.path.join(self.h.dir, "etc")
        os.makedirs(self.target)
        os.makedirs(os.path.join(self.etc, "security"))
        src = slate.read("shell", "bin", "slate-faillock")
        for real in ("TARGET_DIR=/usr/local/libexec/slate", "CONF=/etc/security/faillock.conf", "/etc/NIXOS"):
            self.assertIn(real, src)
        src = src.replace("/usr/local/libexec/slate", self.target).replace("/etc/", self.etc + "/")
        self.helper = os.path.join(self.target, "slate-faillock")
        with open(self.helper, "w") as f:
            f.write(src)
        os.chmod(self.helper, 0o755)
        self.s.add("id", by_args={"-u": "0\n", "": "root\n"})
        self.conf = os.path.join(self.etc, "security", "faillock.conf")

    def go(self, *args, path=None):
        return run([path or self.helper, *args], env=self.s.env)

    def write(self, text):
        with open(self.conf, "w") as f:
            f.write(text)

    def read(self, path=None):
        with open(path or self.conf) as f:
            return f.read()

    def test_set_changes_only_its_lines(self):
        self.write(ARCH)
        self.assertEqual(self.go("set", "5", "900", "300")[0], 0)
        text = self.read()
        # (each after its commented-out example; every other line kept)
        self.assertIn("# deny = 3\ndeny = 5\n", text)
        self.assertIn("# fail_interval = 900\nfail_interval = 900\n", text)
        self.assertIn("# unlock_time = 600\nunlock_time = 300\n", text)
        self.assertEqual([l for l in text.splitlines() if not l.startswith(("deny", "fail_interval", "unlock_time"))],
                         ARCH.splitlines())
        self.assertEqual(oct(os.stat(self.conf).st_mode & 0o777), "0o644")
        # (again: its own lines changed, none added)
        self.go("set", "10", "900", "0")
        text = self.read()
        self.assertEqual(text.count("\ndeny = "), 1)
        self.assertIn("deny = 10\n", text)
        self.assertIn("unlock_time = 0\n", text)
        self.assertEqual(self.read(self.conf + ".slate-backup"), ARCH, "the first change keeps it as it was")

    def test_restore_puts_it_back(self):
        self.write(ARCH)
        self.go("set", "5", "900", "300")
        self.go("set", "0", "900", "300")
        self.assertEqual(self.go("restore")[0], 0)
        self.assertEqual(self.read(), ARCH)
        self.assertFalse(os.path.exists(self.conf + ".slate-backup"))
        self.assertEqual(self.go("restore")[0], 0, "nothing to put back is fine")

    def test_no_file_to_begin_with(self):
        self.assertEqual(self.go("set", "5", "900", "600")[0], 0)
        self.assertEqual(self.read(), "deny = 5\nfail_interval = 900\nunlock_time = 600\n")
        self.go("restore")
        self.assertFalse(os.path.exists(self.conf), "restore leaves no file, as there was none")

    def test_refuses_anything_else(self):
        self.write(ARCH)
        for args in (["set", "21", "900", "600"], ["set", "5", "59", "600"], ["set", "5", "900", "30"],
                     ["set", "5", "90000", "600"], ["set", "-1", "900", "600"], ["set", "05", "900", "600"],
                     ["set", "5", "900"], ["set", "5", "900", "600", "1"], ["set", "5;reboot", "900", "600"],
                     ["set", "five", "900", "600"], ["set", " 5", "900", "600"], ["restore", "now"], ["reset"], []):
            with self.subTest(args):
                code, out = self.go(*args)
                self.assertEqual(code, 2, out)
        self.assertEqual(self.read(), ARCH)
        self.assertFalse(os.path.exists(self.conf + ".slate-backup"))

    def test_links_are_left_alone(self):
        elsewhere = os.path.join(self.h.dir, "elsewhere")
        with open(elsewhere, "w") as f:
            f.write(ARCH)
        os.symlink(elsewhere, self.conf)
        code, out = self.go("set", "5", "900", "600")
        self.assertEqual(code, 2, out)
        self.assertEqual(self.read(elsewhere), ARCH)
        os.remove(self.conf)
        self.write(ARCH)
        os.symlink(elsewhere, self.conf + ".slate-backup")
        self.assertEqual(self.go("set", "5", "900", "600")[0], 2)
        self.assertEqual(self.go("restore")[0], 2)
        self.assertEqual(self.read(), ARCH)

    def test_not_on_nixos(self):
        open(os.path.join(self.etc, "NIXOS"), "w").close()
        self.write(ARCH)
        self.assertEqual(self.go("set", "5", "900", "600")[0], 3)
        self.assertEqual(self.read(), ARCH)

    def test_runs_only_from_the_root_owned_folder_and_as_root(self):
        code, out = self.go("set", "5", "900", "600", path=HELPER)
        self.assertEqual(code, 1)
        self.assertIn("only runs from /usr/local/libexec/slate", out)
        self.s.add("id", by_args={"-u": "1000\n", "": "me\n"})
        self.assertEqual(self.go("set", "5", "900", "600")[0], 1)
        self.assertFalse(os.path.exists(self.conf))


class Status(Case):
    scratch = True

    def setUp(self):
        super().setUp()
        self.root = os.path.join(self.h.dir, "root")
        os.makedirs(os.path.join(self.root, "etc", "security"))
        os.makedirs(os.path.join(self.root, "etc", "pam.d"))
        self.env = dict(self.h.env, SLATE_TEST="1", SLATE_FAILLOCK_ROOT=self.root)

    def put(self, path, text):
        with open(os.path.join(self.root, path.lstrip("/")), "w") as f:
            f.write(text)

    def status(self):
        code, out = run(["python3", STATUS, "status"], env=self.env)
        self.assertEqual(code, 0, out)
        return json.loads(out)

    def test_the_numbers_as_pam_reads_them(self):
        self.put("/etc/pam.d/system-auth", "auth required pam_faillock.so preauth\n")
        st = self.status()
        self.assertEqual((st["deny"], st["interval"], st["unlock"], st["kind"], st["changed"]), (3, 900, 600, "ok", False))
        self.put("/etc/security/faillock.conf", ARCH + "deny = 5\nunlock_time = never\nfail_interval = 0\n# deny = 9\n")
        st = self.status()
        self.assertEqual((st["deny"], st["interval"], st["unlock"]), (5, 900, 0))
        self.put("/etc/security/faillock.conf.slate-backup", ARCH)
        self.assertTrue(self.status()["changed"])

    def test_where_slate_cant_change_them(self):
        self.put("/etc/pam.d/common-auth", "# auth required pam_faillock.so\nauth required pam_unix.so\n")
        self.assertEqual(self.status()["kind"], "none", "only a comment mentions it")
        self.put("/etc/pam.d/system-auth", "auth required pam_faillock.so preauth\n")
        self.put("/etc/NIXOS", "")
        self.assertEqual(self.status()["kind"], "nixos")

    def test_set_takes_only_numbers(self):
        for args in (["set", "5", "900"], ["set", "5", "900", "x"], ["set", "--root", "900", "600"], ["nothing"]):
            with self.subTest(args):
                code, _ = run(["python3", STATUS, *args], env=self.env)
                self.assertEqual(code, 2)
