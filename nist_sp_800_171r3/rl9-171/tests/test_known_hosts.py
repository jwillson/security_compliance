"""How a host key is recorded and forgotten (lib/known-hosts.sh; DEFECTS 7.53,
7.56).

A key is recorded only when its fingerprint is the one the operator gave
(./nist inventory add --host-key, read at the host's console), and only the
RSA key - the one host key the role keeps. Before 7.56 the tools recorded
whatever answered at the address first, so the first apply could send the
admin password, then the LUKS passphrase and the GRUB password, to whatever
answered there. ssh-keyscan prints a comment line for each key type it asks a
host for, and ssh-keygen -R leaves those lines when it removes the host's
keys: appended as they came, every scan left its comments for good - 2 430 of
the 2 720 lines of one workstation's ~/.ssh/known_hosts (7.53).

These run the real functions with the real ssh-keygen and a stand-in
ssh-keyscan that prints what the real one does.

Run with `./nist make test`.
"""
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LAB = "192.168.171.101"
OTHER = "192.168.171.141"
TYPES = ("rsa", "ecdsa", "ed25519")


def fingerprint(pub: Path) -> str:
    out = subprocess.run(["ssh-keygen", "-lf", str(pub)], capture_output=True, text=True, check=True)
    return out.stdout.split()[1]


def not_it(fp: str) -> str:
    """A fingerprint in the right form that no key here has."""
    return fp[:-1] + ("A" if fp[-1] != "A" else "B")


class ScanStandIn(unittest.TestCase):
    """A host at any address that offers an RSA, an ECDSA and an ed25519 key."""

    @classmethod
    def setUpClass(cls):
        cls.keys = Path(tempfile.mkdtemp(prefix="nist-kh-keys-"))
        for t in TYPES:
            bits = ["-b", "3072"] if t == "rsa" else []
            subprocess.run(["ssh-keygen", "-q", "-t", t, *bits, "-N", "", "-C", "", "-f", str(cls.keys / t)],
                           check=True)
        cls.fp = {t: fingerprint(cls.keys / f"{t}.pub") for t in TYPES}

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.keys, ignore_errors=True)

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="nist-kh-"))
        self.addCleanup(lambda: shutil.rmtree(self.tmp, ignore_errors=True))
        # What ssh-keyscan [-H] [-t TYPES] HOST prints: a comment per key type,
        # then the key. The address is its last argument.
        body = ["#!/bin/sh", "for a; do host=$a; done"]
        for t in TYPES:
            kind, blob = (self.keys / f"{t}.pub").read_text().split()[:2]
            body += ['echo "# $host:22 SSH-2.0-OpenSSH_9.9"', f'echo "$host {kind} {blob}"']
        scan = self.tmp / "bin" / "ssh-keyscan"
        scan.parent.mkdir()
        scan.write_text("\n".join(body) + "\n")
        scan.chmod(0o755)
        self.kh = self.tmp / "known_hosts"
        self.env = dict(os.environ, PATH=f"{scan.parent}:{os.environ['PATH']}")

    def sh(self, script, ok=True, env=None):
        r = subprocess.run(["bash", "-euo", "pipefail", "-c", f". lib/known-hosts.sh; {script}"],
                           cwd=ROOT, env=env or self.env, capture_output=True, text=True, timeout=60)
        if ok:
            self.assertEqual(r.returncode, 0, r.stderr)
        return r

    def record(self, fp, wait=None):
        call = f"nist_wait_record_host_key {LAB} {self.kh} '{fp}' {wait}" if wait else \
               f"nist_record_host_key {LAB} {self.kh} '{fp}'"
        return self.sh(f"rc=0; {call} || rc=$?; exit $rc", ok=False)

    def known(self, host):
        return subprocess.run(["ssh-keygen", "-F", host, "-f", str(self.kh)], capture_output=True).returncode == 0

    def recorded(self):
        if not self.kh.exists():
            return []
        return [line for line in self.kh.read_text().splitlines() if line and not line.startswith("#")]


class Recording(ScanStandIn):
    def test_the_rsa_key_of_the_fingerprint_given_is_recorded_and_nothing_else(self):
        r = self.record(self.fp["rsa"])
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertTrue(self.known(LAB))
        self.assertEqual([line.split()[1] for line in self.recorded()], ["ssh-rsa"])
        self.assertNotIn("#", self.kh.read_text())
        self.assertEqual(stat.S_IMODE(self.kh.stat().st_mode), 0o600)

    def test_a_fingerprint_no_key_there_has_is_refused(self):
        r = self.record(not_it(self.fp["rsa"]))
        self.assertEqual(r.returncode, 1)
        self.assertEqual(self.recorded(), [])
        # What it does offer, to hold against the console's.
        self.assertIn(self.fp["rsa"], r.stderr)
        self.assertIn("something else answers", r.stderr)

    def test_the_fingerprint_of_a_key_hardening_removes_is_refused(self):
        # A host trusted by its ed25519 or ECDSA key would be refused after its
        # first apply, which removes both (03.05.04).
        for t, name in (("ed25519", "ED25519"), ("ecdsa", "ECDSA")):
            r = self.record(self.fp[t])
            self.assertEqual(r.returncode, 1, t)
            self.assertIn(f"its {name} host key", r.stderr)
            self.assertIn("ssh_host_rsa_key.pub", r.stderr)
            self.assertEqual(self.recorded(), [])

    def test_what_is_not_a_fingerprint_is_refused_before_anything_is_asked(self):
        ran = self.tmp / "scanned"
        (self.tmp / "bin" / "ssh-keyscan").write_text(f"#!/bin/sh\ntouch {ran}\n")
        for bad in ("", "SHA256:short", "MD5:" + "a" * 43, self.fp["rsa"] + "x", self.fp["rsa"][7:]):
            self.assertEqual(self.record(bad).returncode, 1, bad)
        self.assertFalse(ran.exists())

    def test_a_host_that_does_not_answer_is_waited_for_not_refused(self):
        (self.tmp / "bin" / "ssh-keyscan").write_text("#!/bin/sh\nexit 1\n")
        self.assertEqual(self.record(self.fp["rsa"]).returncode, 2)
        r = self.record(self.fp["rsa"], wait=1)
        self.assertEqual(r.returncode, 2)
        self.assertIn("gave no SSH host key", r.stderr)
        self.assertEqual(self.recorded(), [])

    def test_the_wait_ends_at_a_refusal(self):
        # The wrong key answers: waiting would not change it. Waited out, the
        # 60 tries would take five minutes and the call would time out.
        r = self.record(not_it(self.fp["rsa"]), wait=60)
        self.assertEqual(r.returncode, 1)
        self.assertEqual(self.record(self.fp["rsa"], wait=60).returncode, 0)
        self.assertTrue(self.known(LAB))

    def test_the_fingerprint_is_read_at_the_console_s_login_prompt(self):
        log = self.tmp / "console.log"
        first, last = self.fp["rsa"], not_it(self.fp["rsa"])
        log.write_bytes(b"\x1b[0m\x1b[2J booting\r\n"
                        + f"U.S. Government system.\r\nSSH host key (RSA): {first}\r\n\r\nrl9-cui-01 login: ".encode()
                        + b"\x00\xff\r\n"
                        + f"SSH host key (RSA): {last}\r\n\r\nrl9-cui-01 login: ".encode())
        self.assertEqual(self.sh(f"nist_console_fingerprint {log}").stdout.strip(), last)
        log.write_text("rl9-cui-01 login: ")
        self.assertEqual(self.sh(f"nist_console_fingerprint {log}").stdout, "")
        self.assertEqual(self.sh(f"nist_console_fingerprint {self.tmp}/none").stdout, "")

    def test_the_kickstart_shows_the_digest_ssh_keygen_prints(self):
        # install/kickstart's script takes the digest itself (SELinux confines
        # ssh-keygen); it must be the fingerprint ssh-keygen -lf gives.
        ks = (ROOT / "install/kickstart/rl9-cui.ks.j2").read_text()
        script = re.search(r"cat > /usr/libexec/nist-host-key-issue <<'SCRIPT'\n(.*?)\nSCRIPT\n", ks, re.S).group(1)
        pub = self.keys / "rsa.pub"
        script = script.replace("/etc/ssh/ssh_host_rsa_key.pub", str(pub)) \
                       .replace("/etc/issue.d", str(self.tmp / "issue.d"))
        (self.tmp / "issue.sh").write_text(script)
        subprocess.run(["bash", str(self.tmp / "issue.sh")], check=True, timeout=30)
        shown = (self.tmp / "issue.d" / "50-nist-host-key.issue").read_text()
        self.assertEqual(shown, f"SSH host key (RSA): {self.fp['rsa']}\n\n")
        self.assertEqual(self.sh(f"nist_console_fingerprint {self.tmp}/issue.d/50-nist-host-key.issue").stdout.strip(),
                         self.fp["rsa"])


class Forgetting(ScanStandIn):
    def test_forgetting_a_host_takes_its_key_and_the_comments_older_scans_left(self):
        # The file as the tools left it before: scans appended whole.
        self.kh.write_text("# a note of the operator's own\n")
        for host in (LAB, OTHER, LAB):
            self.sh(f"ssh-keyscan -H {host} >> {self.kh}")
        self.kh.chmod(0o600)
        self.assertEqual(self.kh.read_text().count(f"# {LAB}:22"), 6)
        self.sh(f"nist_forget_host {LAB} {self.kh}")
        text = self.kh.read_text()
        self.assertFalse(self.known(LAB))
        self.assertNotIn(f"# {LAB}:", text)
        # The other host and the operator's own comment are as they were.
        self.assertTrue(self.known(OTHER))
        self.assertEqual(text.count(f"# {OTHER}:22"), 3)
        self.assertIn("# a note of the operator's own", text)
        self.assertEqual(stat.S_IMODE(self.kh.stat().st_mode), 0o600)
        self.assertEqual(sorted(p.name for p in self.tmp.iterdir()), ["bin", "known_hosts"])

    def test_ssh_keygen_alone_leaves_the_comments(self):
        # Why nist_forget_host exists: what the tools ran before it.
        for _ in range(2):
            self.sh(f"ssh-keyscan -H {LAB} >> {self.kh}")
        subprocess.run(["ssh-keygen", "-R", LAB, "-f", str(self.kh)], capture_output=True, check=True)
        self.assertFalse(self.known(LAB))
        self.assertEqual(self.kh.read_text().count(f"# {LAB}:22"), 6)

    def test_an_address_that_begins_another_is_not_taken_for_it(self):
        self.sh(f"ssh-keyscan -H 192.168.171.10 >> {self.kh}; ssh-keyscan -H {LAB} >> {self.kh}")
        self.sh(f"nist_forget_host 192.168.171.10 {self.kh}")
        self.assertTrue(self.known(LAB))
        self.assertEqual(self.kh.read_text().count(f"# {LAB}:22"), 3)

    def test_forgetting_in_a_file_that_is_not_there_is_nothing(self):
        self.sh(f"nist_forget_host {LAB} {self.tmp}/none")
        self.assertFalse((self.tmp / "none").exists())


def load_inventory_py(home: Path, inventory: Path):
    """tools/inventory.py as a module, its inventory and HOME the test's."""
    import importlib.machinery
    import importlib.util
    from unittest import mock
    loader = importlib.machinery.SourceFileLoader("nist_inventory", str(ROOT / "tools/inventory.py"))
    inv = importlib.util.module_from_spec(importlib.util.spec_from_loader("nist_inventory", loader))
    # Loaded outside the container, inventory.py runs itself again inside it,
    # in place of the process that loaded it - here the test run, which CI's
    # Python 3.9 job starts on the runner itself.
    with mock.patch.dict(os.environ, {"NIST_IN_CONTAINER": "1", "HOME": str(home),
                                      "NIST_INVENTORY": str(inventory)}):
        loader.exec_module(inv)
    return inv


class Inventory(ScanStandIn):
    def setUp(self):
        super().setUp()
        self.home = self.tmp / "home"
        (self.home / ".ssh").mkdir(parents=True)
        self.inventory = self.tmp / "hosts.yml"
        # The operator's key: RSA 3072, which the hardened host's FIPS policy takes.
        self.key = self.home / ".ssh" / "id_rsa"
        subprocess.run(["ssh-keygen", "-q", "-t", "rsa", "-b", "3072", "-N", "", "-f", str(self.key)], check=True)

    def add(self, *extra):
        from unittest import mock
        inv = load_inventory_py(self.home, self.inventory)
        argv = ["inventory.py", "add", "byo-x", "--ip", OTHER, "--user", "byoadmin",
                "--connection", "byo", "--key", str(self.key), *extra]
        with mock.patch.dict(os.environ, {"HOME": str(self.home)}), mock.patch.object(sys, "argv", argv):
            return inv.main()

    def test_the_fingerprint_given_is_kept_with_the_host(self):
        import yaml
        self.assertEqual(self.add("--host-key", self.fp["rsa"]), 0)
        host = yaml.safe_load(self.inventory.read_text())["cui_hosts"]["hosts"]["byo-x"]
        self.assertEqual(host["nist_host_key_fingerprint"], self.fp["rsa"])

    def test_a_host_is_not_added_without_its_fingerprint(self):
        for extra, said in (((), "--host-key is required"),
                            (("--host-key", "SHA256:short"), "is not a fingerprint")):
            with self.assertRaises(SystemExit) as e:
                self.add(*extra)
            self.assertIn(said, str(e.exception.code))
            self.assertIn("ssh-keygen -lf /etc/ssh/ssh_host_rsa_key.pub", str(e.exception.code))
            self.assertFalse(self.inventory.exists())

    def test_the_inventory_forgets_the_comments_with_the_key(self):
        kh = self.home / ".ssh" / "known_hosts"
        self.kh = kh
        for host in (LAB, OTHER):
            self.sh(f"ssh-keyscan -H {host} >> {kh}")
        inv = load_inventory_py(self.home, self.inventory)
        from unittest import mock
        with mock.patch.dict(os.environ, {"HOME": str(self.home)}):
            inv.forget_host_key(LAB, "byo")
        self.assertFalse(self.known(LAB))
        self.assertNotIn(f"# {LAB}:", kh.read_text())
        self.assertTrue(self.known(OTHER))
        self.assertEqual(kh.read_text().count(f"# {OTHER}:22"), 3)


@unittest.skipUnless(shutil.which("ansible-inventory"),
                     "needs ansible-inventory, which the control-plane image has (./nist make test)")
class Seeding(ScanStandIn):
    """What apply, verify and the tools that reach hosts run first (lib/ssh-env.sh)."""

    def seed(self, hosts: str):
        home = self.tmp / "home"
        (home / ".ssh").mkdir(parents=True, exist_ok=True)
        inv = self.tmp / "hosts.yml"
        inv.write_text("cui_hosts:\n  hosts:\n" + hosts)
        self.kh = home / ".ssh" / "known_hosts"
        env = dict(self.env, HOME=str(home), NIST_INVENTORY=str(inv), NIST_IN_CONTAINER="1")
        env.pop("NIST_FOR_HOST", None)
        r = subprocess.run(["bash", "-c", ". lib/ssh-env.sh && nist_seed_known_hosts"],
                           cwd=ROOT, env=env, capture_output=True, text=True, timeout=180)
        self.assertEqual(r.returncode, 0, r.stderr)
        return r

    def test_only_the_key_of_the_inventory_s_fingerprint_is_recorded(self):
        r = self.seed(f"    checked:\n      ansible_host: {LAB}\n"
                      f"      nist_host_key_fingerprint: \"{self.fp['rsa']}\"\n"
                      f"    unchecked:\n      ansible_host: {OTHER}\n")
        self.assertTrue(self.known(LAB))
        self.assertEqual([line.split()[1] for line in self.recorded()], ["ssh-rsa"])
        # Neither a key recorded nor a fingerprint: nothing is taken, and why is said.
        self.assertFalse(self.known(OTHER))
        self.assertIn(f"error: unchecked ({OTHER}): no host key is recorded", r.stderr)

    def test_a_wrong_fingerprint_records_nothing(self):
        r = self.seed(f"    moved:\n      ansible_host: {LAB}\n"
                      f"      nist_host_key_fingerprint: \"{not_it(self.fp['rsa'])}\"\n")
        self.assertFalse(self.known(LAB))
        self.assertIn("something else answers", r.stderr)

    def test_a_key_recorded_is_left_alone(self):
        hosts = f"    h:\n      ansible_host: {LAB}\n      nist_host_key_fingerprint: \"{self.fp['rsa']}\"\n"
        self.seed(hosts)
        before = self.kh.read_text()
        # Whatever answers now is not asked: a changed key stays ssh's error.
        (self.tmp / "bin" / "ssh-keyscan").write_text("#!/bin/sh\nexit 1\n")
        r = self.seed(hosts)
        self.assertEqual(self.kh.read_text(), before)
        self.assertNotIn("error", r.stderr)


class NothingTrustsAKeyUnchecked(unittest.TestCase):
    def files(self):
        globs = ("*.sh", "lib/*.sh", "vm/*.sh", "tools/*.sh", "tools/*.py", "install/*.sh",
                 "install/kickstart/*", "roles/**/*.yml", "roles/**/*.j2", "inventory/*.example")
        return [*(p for g in globs for p in ROOT.glob(g)), ROOT / "nist", ROOT / "ansible.cfg"]

    def test_no_tool_turns_host_key_checking_off(self):
        off = re.compile(r"StrictHostKeyChecking[= ]+(no|off|accept-new)\b|UserKnownHostsFile[= ]+/dev/null"
                         r"|host_key_checking\s*=\s*(false|no)\b", re.I)
        found = [f"{p.relative_to(ROOT)}:{n}" for p in self.files()
                 for n, line in enumerate(p.read_text().splitlines(), 1)
                 if off.search(line) and not line.lstrip().startswith("#")]
        self.assertEqual(found, [])

    def test_no_tool_appends_a_scan_as_it_comes(self):
        # Every scan goes through nist_record_host_key: the one place that
        # checks the fingerprint and drops the comments.
        raw = [f"{p.relative_to(ROOT)}:{n}" for p in self.files() if p.name != "known-hosts.sh"
               for n, line in enumerate(p.read_text().splitlines(), 1)
               if re.search(r"^[^#]*\bssh-keyscan\b", line)]
        self.assertEqual(raw, [])


if __name__ == "__main__":
    unittest.main()
