"""Offline versioned-package tests using both generated installers and a disposable signing key."""
import errno
import hashlib
import io
import os
from pathlib import Path
import pty
import re
import random
import select
import shutil
import signal
import subprocess
import tarfile
import tempfile
import time
import unittest

ROOT = Path(__file__).resolve().parents[2]
PROGRAMS = ("taf", "taffish", "taffish-mcp")
PROVIDERS = {
    "github": ("install-taffish.sh", "https://raw.githubusercontent.com/taffish/taffish"),
    "gitee": ("install-taffish.gitee.sh", "https://gitee.com/taffish-org/taffish/raw"),
}
GITHUB_RELEASE = "https://github.com/taffish/taffish/releases/download"
ARCHIVE_SIDECARS = ("ARCHIVE-SHA256SUMS", "ARCHIVE-SHA256SUMS.asc", "TAFFISH-RELEASE-KEY.asc")
RUNTIME_FILES = {"darwin": "SBCL-NOTICES.txt", "linux": "LISPWORKS-RUNTIME.txt"}
LEGACY_TERMS = b"TAFFISH Linux runtime terms\nAgreement ID TAFFISH-LW-RUNTIME-1\nExplicit acceptance required.\n"
INSTALL_NOTICE = "Installing or using TAFFISH means you accept the LispWorks runtime terms"
PART_SIZE = 8 * 1024 * 1024
SKILL = "reproducible-bioinformatics"
REFRESH_HINT = "refresh its Skill list or restart it"
SKILL_FILES = {path: int(mode, 8) for mode, path in (
    line.split() for line in (ROOT / "install/skill-files.txt").read_text().splitlines())}


def digest(data):
    return hashlib.sha256(data).hexdigest()


def scripts(version, platform):
    return {name + "-" + platform + "-" + version:
            ('#!/bin/sh\n'
             '[ -z "${PROGRAM_LOG:-}" ] || printf \'%s\\n\' "$0 $*" >> "$PROGRAM_LOG"\n'
             f'[ "${{1:-}}" != --version ] || echo "{name} {version}"\n').encode()
            for name in PROGRAMS}


def checksums(files):
    return "".join(f"{digest(data)}  {name}\n" for name, data in files.items()).encode()


def archive_bytes(platform, files):
    stream = io.BytesIO()
    mode = "w:xz" if platform.startswith("darwin-") else "w:gz"
    with tarfile.open(fileobj=stream, mode=mode) as archive:
        for path, data in files.items():
            info = tarfile.TarInfo(path)
            info.mode = 0o755 if data.startswith(b"#!") else 0o644
            info.size = len(data)
            archive.addfile(info, io.BytesIO(data))
    return stream.getvalue()


def run_with_terminal(command, env, directory, reply):
    child, terminal = pty.fork()
    if child == 0:
        os.chdir(directory)
        os.execvpe(command[0], command, env)
    output = bytearray()
    answered = False
    deadline = time.monotonic() + 60
    try:
        while time.monotonic() < deadline:
            if not select.select([terminal], [], [], 0.1)[0]:
                continue
            try:
                data = os.read(terminal, 65536)
            except OSError as error:
                if error.errno != errno.EIO:
                    raise
                break  # Linux reports EIO when the PTY's child exits.
            if not data:
                break
            output.extend(data)
            if not answered and b"Type yes to install: " in output:
                os.write(terminal, reply)
                answered = True
        else:
            raise subprocess.TimeoutExpired(command, 60, bytes(output))
        _, status = os.waitpid(child, 0)
        child = 0
        return subprocess.CompletedProcess(command, os.waitstatus_to_exitcode(status),
                                           output.decode().replace("\r\n", "\n"))
    finally:
        os.close(terminal)
        if child:
            try:
                os.kill(child, signal.SIGKILL)
            except ProcessLookupError:
                pass
            os.waitpid(child, 0)


class PlatformPackages(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory(prefix="taf-qa-", dir="/tmp")
        cls.addClassCleanup(cls.temp.cleanup)
        cls.root = Path(cls.temp.name)
        cls.keys = cls.root / "keys"
        cls.keys.mkdir(mode=0o700)
        cls.gpg = ["gpg", "--homedir", str(cls.keys), "--batch", "--yes",
                   "--pinentry-mode", "loopback", "--passphrase", ""]
        cls.addClassCleanup(subprocess.run, ["gpgconf", "--homedir", str(cls.keys),
                                            "--kill", "gpg-agent"], check=False)
        subprocess.run(cls.gpg + ["--quick-generate-key", "TAFFISH offline test",
                                  "ed25519", "sign", "0"], check=True)
        listing = subprocess.check_output(cls.gpg + ["--with-colons", "--list-keys"], text=True)
        cls.fingerprint = next(line.split(":")[9] for line in listing.splitlines()
                               if line.startswith("fpr:"))
        cls.key = subprocess.check_output(cls.gpg + ["--armor", "--export", cls.fingerprint])
        for installer, _ in PROVIDERS.values():
            source = (ROOT / "install" / installer).read_text()
            source, replacements = re.subn(r"^TAFFISH_RELEASE_KEY_FINGERPRINT=[A-F0-9]{40}$",
                                           "TAFFISH_RELEASE_KEY_FINGERPRINT=" + cls.fingerprint,
                                           source, flags=re.MULTILINE)
            if replacements != 1:
                raise AssertionError("could not pin the fixture key in the test copy")
            (cls.root / installer).write_text(source)
        tools = cls.root / "bin"
        tools.mkdir()
        curl = tools / "curl"
        curl.write_text("""#!/bin/sh
set -eu
url= out=
while [ "$#" -gt 0 ]; do
  case "$1" in
    https://*) url=$1; shift ;;
    -o|-O) out=$2; shift 2 ;;
    *) shift ;;
  esac
done
printf '%s\\n' "$url" >> "$REQUEST_LOG"
case "$url" in
  "$RELEASE_BASE"/*) source_file=$MIRROR/release/${url#"$RELEASE_BASE"/} ;;
  "$EXPECTED_BASE"/*) source_file=$MIRROR/${url#"$EXPECTED_BASE"/} ;;
  *) exit 2 ;;
esac
if [ -f "$source_file.download-status" ]; then
  printf 'partial download' > "$out"
  if [ -f "$source_file.download-stderr" ]; then cat "$source_file.download-stderr" >&2; fi
  exit "$(cat "$source_file.download-status")"
fi
if [ ! -f "$source_file" ]; then
  case "$0" in */wget) exit 8 ;; *) exit 22 ;; esac
fi
case "$source_file" in
  *.part-ab)
    if [ -f "$MIRROR/interrupt-second" ]; then
      printf 'partial transfer' > "$out"
      exit 18
    fi ;;
esac
cp "$source_file" "$out"
""")
        curl.chmod(0o755)
        (tools / "wget").symlink_to(curl)

    def setUp(self):
        self.case = Path(self.temp.name) / self._testMethodName
        self.case.mkdir()
        self.mirror = self.case / "mirror"
        self.release_assets = self.mirror / "release/v0.12.0"
        self.checkout = self.mirror / "v0.12.0"
        self.install_dir = self.checkout / "install"
        self.install_dir.mkdir(parents=True)
        for installer, _ in PROVIDERS.values():
            shutil.copyfile(self.root / installer, self.install_dir / installer)

    def simulate_system_install(self, provider, system):
        # Exercise the no-prefix branch without sudo. Redirect *all* machine-wide
        # paths in a disposable copy before allowing --system. Keep the real
        # owner and permission checks on the test account's directories.
        for directory in (system, system / "etc", system / "Library", system / "Library/Application Support"):
            directory.mkdir()
            directory.chmod(0o755)
        installer = self.install_dir / PROVIDERS[provider][0]
        source = (self.root / installer.name).read_text()
        for old, new in (('"/opt/taffish"', f'"{system}/opt/taffish"'),
                         ('"/usr/local/bin"', f'"{system}/usr/local/bin"'),
                         ("TAFFISH_SKILL_ETC=/etc", f"TAFFISH_SKILL_ETC='{system}/etc'"),
                         ("TAFFISH_SKILL_LIBRARY='/Library/Application Support'",
                          f"TAFFISH_SKILL_LIBRARY='{system}/Library/Application Support'")):
            self.assertEqual(source.count(old), 1, old)
            source = source.replace(old, new)
        source, count = re.subn(r"^taffish_root_user_p\(\) \{[^}]+\}$",
                                "taffish_root_user_p() { return 0; }", source, flags=re.M)
        self.assertEqual(count, 1)
        installer.write_text(source)

    def sign(self, data):
        return subprocess.check_output(self.gpg + ["--armor", "--detach-sign", "--output", "-"],
                                       input=data)

    def release(self, osname, version="0.12.0", fault="", runtime_suffix=b"", binary_suffix=b"", extra_files=None):
        arch = "arm64" if osname == "darwin" else "amd64"
        platform = osname + "-" + arch
        directory = self.mirror / ("v" + version) / "target"
        directory.mkdir(parents=True, exist_ok=True)
        binaries = scripts(version, platform)
        binaries = {name: body + binary_suffix for name, body in binaries.items()}
        inner = checksums(binaries)
        files = {"target/" + n: data for n, data in binaries.items()}
        files["completion/bash/taf"] = b"# completion\n"
        files["vim-highlight/syntax/taf.vim"] = b'" syntax\n'
        if tuple(map(int, version.split(".")[:2])) >= (0, 13):
            for relative in SKILL_FILES:
                member = f"skills/{SKILL}/{relative}"
                files[member] = (ROOT / member).read_bytes()
            if fault == "missing-skill":
                del files[f"skills/{SKILL}/scripts/mcp.sh"]
            elif fault == "empty-skill":
                files[f"skills/{SKILL}/SKILL.md"] = b""
        if fault != "missing-inner":
            files["target/SHA256SUMS"] = inner
        files["target/SHA256SUMS.asc"] = self.sign(inner)
        files["target/TAFFISH-RELEASE-KEY.asc"] = self.key
        if version == "0.11.0":
            for path, data in files.items():
                dest = directory.parent / path
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes(data)
            return ""
        files["LICENSE"] = (ROOT / "LICENSE").read_bytes()
        files["vendor/han/LICENSE"] = (ROOT / "vendor/han/LICENSE").read_bytes()
        runtime_path = "licenses/" + RUNTIME_FILES[osname]
        files[runtime_path] = (ROOT / runtime_path).read_bytes() + runtime_suffix
        if fault == "missing-runtime":
            del files[runtime_path]
        elif fault == "empty-runtime":
            files[runtime_path] = b""
        elif fault == "wrong-runtime":
            other = RUNTIME_FILES["darwin" if osname == "linux" else "linux"]
            files["licenses/" + other] = files.pop(runtime_path)
        elif fault == "missing-license":
            del files["LICENSE"]
        elif fault == "empty-han-license":
            files["vendor/han/LICENSE"] = b""
        elif fault == "foreign-skill":
            files[f"skills/{SKILL}/.taffish-local"] = b"not a package resource"
        directory = directory / ("packages-" + version)
        directory.mkdir(exist_ok=True)
        if fault == "bad-inner-signature":
            files["target/SHA256SUMS.asc"] = self.sign(inner + b"\n")
        if fault == "bad-binary":
            files["target/" + next(iter(binaries))] += b"# damaged\n"
        name = "taffish-" + version + "-" + platform + (".tar.xz" if osname == "darwin" else ".tar.gz")
        files.update(extra_files or {})
        archive = archive_bytes(platform, files)
        outer = checksums({name: archive})
        (directory / name).write_bytes(archive + (b"extra" if fault == "bad-archive" else b""))
        if osname == "darwin":
            self.write_parts(directory / name)
        (directory / "TAFFISH-RELEASE-KEY.asc").write_bytes(self.key)
        manifest = directory / "ARCHIVE-SHA256SUMS"
        manifest.write_bytes(outer)
        (directory / "ARCHIVE-SHA256SUMS.asc").write_bytes(
            self.sign(outer + (b"\n" if fault == "bad-outer-signature" else b"")))
        if fault == "missing-outer":
            manifest.unlink()
        assets = self.mirror / "release" / ("v" + version)
        assets.mkdir(parents=True, exist_ok=True)
        for filename in (name, *ARCHIVE_SIDECARS):
            if (directory / filename).is_file():
                shutil.copyfile(directory / filename, assets / filename)
            else:
                (assets / filename).unlink(missing_ok=True)
        return name

    def write_parts(self, archive):
        for old in archive.parent.glob(archive.name + ".part-*"):
            old.unlink()
        data = archive.read_bytes()
        parts = {}
        for i, start in enumerate(range(0, len(data), PART_SIZE)):
            name = archive.name + f".part-{chr(97 + i // 26)}{chr(97 + i % 26)}"
            parts[name] = data[start:start + PART_SIZE]
            (archive.parent / name).write_bytes(parts[name])
        Path(str(archive) + ".parts").write_bytes(checksums(parts))
        return parts

    def install(self, provider, osname, version, prefix, *extra, success=True, accept=True, terminal=None,
                raw_base=None, env_overrides=None, use_default_version=False, umask=-1):
        installer, base = PROVIDERS[provider]
        base = raw_base or base
        log = self.case / "requests"
        log.write_text("")
        executions = self.case / "program-invocations"
        executions.write_text("")
        base_env = {k: v for k, v in os.environ.items() if not k.startswith("TAFFISH_")}
        env = dict(base_env, HOME=str(self.case),
                   PATH=os.pathsep.join((str(self.case / "bin"), str(self.root / "bin"), os.environ["PATH"])),
                   EXPECTED_BASE=base, RELEASE_BASE=GITHUB_RELEASE, MIRROR=str(self.mirror), REQUEST_LOG=str(log),
                   PROGRAM_LOG=str(executions), RECEIPT_FAIL_ONCE=str(self.case / "receipt-failure"))
        env.update(env_overrides or {})
        destination = ["--prefix", str(prefix)] if prefix is not None else []
        command = ["sh", str(self.install_dir / installer), *destination,
                   "--os", osname, "--arch", "arm64" if osname == "darwin" else "amd64",
                   "--retry", "0", "--config-profile", "none", "--no-doctor", *extra]
        if not use_default_version:
            command.extend(("--version", version))
        if accept and osname == "linux" and version != "0.11.0":
            command.append("--accept-runtime-license")
        if terminal is None:
            result = subprocess.run(command, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                    stdin=subprocess.DEVNULL, start_new_session=True,
                                    cwd=self.case, text=True, timeout=60, umask=umask)
        else:
            result = run_with_terminal(command, env, self.case, terminal)
        self.assertEqual(success, result.returncode == 0, result.stdout)
        requests = log.read_text().splitlines()
        allowed = (base + "/v" + version + "/",)
        if provider == "github" and version != "0.11.0":
            allowed += (GITHUB_RELEASE + "/v" + version + "/",)
        self.assertTrue(all(url.startswith(allowed) for url in requests), requests)
        return result.stdout, requests

    def test_default_provider_download_and_upgrade(self):
        current = re.search(r'^\s*:version "([^"]+)"', (ROOT / "taffish.asd").read_text(), re.M).group(1)
        for provider in PROVIDERS:
            for osname in ("darwin", "linux"):
                with self.subTest(provider=provider, os=osname):
                    prefix = self.case / (provider + "-" + osname)
                    self.release(osname, "0.11.0")
                    self.install(provider, osname, "0.11.0", prefix, "--verify", "gpg")
                    home = prefix / "share/taffish"
                    receipt = home / "install-receipt.toml"
                    self.assertIn('source_kind = "raw"', receipt.read_text())
                    marker = home / "kept.txt"
                    marker.write_text("user data")
                    for version, use_default in (("0.12.0", False), ("0.13.1", False), (current, True)):
                        legacy = osname == "linux" and version == "0.12.0"
                        name = self.release(osname, version, extra_files=(
                            {"licenses/LISPWORKS-RUNTIME.txt": LEGACY_TERMS} if legacy else None))
                        output, requests = self.install(provider, osname, version, prefix, "--verify", "gpg",
                                                        use_default_version=use_default, accept=legacy)
                        self.assertIn("update=ok", output)
                        self.assertEqual(INSTALL_NOTICE in output, osname == "linux" and not legacy)
                        directory_url = PROVIDERS[provider][1] + f"/v{version}/target/packages-{version}/"
                        if provider == "github":
                            directory_url = GITHUB_RELEASE + f"/v{version}/"
                            self.assertIn("platform package source: GitHub Release", output)
                        payloads = (name + ".parts", name + ".part-aa") if (
                            provider == "gitee" and osname == "darwin") else (name,)
                        self.assertCountEqual(requests, [directory_url + asset for asset in
                                                         (*payloads, *ARCHIVE_SIDECARS)])
                        for statement in ('source_kind = "bundle"', 'verification = "gpg"',
                                          'archive_verification = "gpg"', f'version = "{version}"',
                                          f'provider = "{provider}"', f'archive_asset = "{name}"'):
                            self.assertIn(statement, receipt.read_text())
                        self.assertEqual(marker.read_text(), "user data")
                        self.assert_installed_licenses(prefix, osname, "flag" if legacy else "installation",
                                                       LEGACY_TERMS if legacy else None)
                        if version != "0.12.0":
                            self.assert_skill(home, prefix / "bin")
                        else:
                            self.assertFalse((home / "share/skills").exists())
                        self.assertFalse((self.case / ".agents").exists())
                        self.assertFalse((self.case / ".claude").exists())
                        for program in PROGRAMS:
                            exe = prefix / "bin" / program
                            self.assertEqual(subprocess.check_output([exe, "--version"], text=True).split(),
                                             [program, version])

    def assert_skill(self, home, bin_dir, scope="user"):
        folder = home / "share/skills" / SKILL
        self.assertTrue(folder.is_dir() and not folder.is_symlink())
        installed = {p.relative_to(folder).as_posix() for p in folder.rglob("*") if p.is_file()}
        self.assertEqual(installed, set(SKILL_FILES))
        for name, mode in SKILL_FILES.items():
            path = folder / name
            self.assertFalse(path.is_symlink())
            self.assertEqual(path.stat().st_mode & 0o777, mode, path)
            self.assertEqual(path.read_bytes(), (ROOT / "skills" / SKILL / name).read_bytes(), path)
        binding = folder.parent / ".taffish-local"
        self.assertFalse(binding.is_symlink())
        self.assertEqual(binding.read_text().splitlines(), [
            "taffish-skill-v1", scope, str(bin_dir.resolve() / "taffish-mcp"), str(home.resolve())])
        return folder

    def assert_skill_link(self, path, target):
        self.assertTrue(path.is_symlink(), path)
        self.assertTrue(path.samefile(target), path)

    def test_config_upgrade_plan_and_preservation(self):
        self.release("linux")
        self.install("github", "linux", "0.12.0", None)
        config = self.case / ".local/share/taffish/config.toml"
        config.write_text('language = "zh"\n# User settings\n')
        before = config.read_bytes(), config.stat().st_mtime_ns
        args = ("gitee", "linux", "0.13.0", None, "--config-profile", "china")
        self.release("linux", "0.13.0")
        plan, requests = self.install(*args, "--dry-run", "--force-config", "--no-update")
        self.assertFalse(requests)
        self.assertRegex(plan, r"config.*replace")
        self.assertRegex(plan, r"update.*skip")
        self.assertIn("0.12.0", plan)
        calls = self.case / "program-invocations"
        output, _ = self.install(*args)
        self.assertIn("config=skipped update=ok", output)
        self.assertNotIn("config init", calls.read_text())
        self.assertNotIn("[TAF-ERROR]", output)
        self.assertEqual((config.read_bytes(), config.stat().st_mtime_ns), before)
        self.install(*args, "--force-config")
        self.assertRegex(calls.read_text(), r"config init .*--china .*--force")

    def test_terminal_path_setup(self):
        self.release("linux", "0.13.0")
        args = ("github", "linux", "0.13.0", None)
        for shell in ("bash", "zsh"):
            with self.subTest(shell=shell):
                env = {"SHELL": "/bin/" + shell, "CI": "", "ZDOTDIR": str(self.case)}
                rc = self.case / ("." + shell + "rc")
                original = f'touch "$HOME/{shell}-loaded"\n# My settings'
                rc.write_text(original)
                self.install(*args, terminal=b"", env_overrides=env)
                installed = rc.read_bytes()
                self.assertTrue(installed.startswith((original + "\n").encode()))
                if shell == "bash":
                    login = self.case / (".bash_profile" if os.uname().sysname == "Darwin" else ".profile")
                    self.assertIn(".local/share/taffish/bin", login.read_text())
                self.install(*args, terminal=b"", env_overrides=env)
                self.assertEqual(rc.read_bytes(), installed)
                self.assertFalse((self.case / (shell + "-loaded")).exists())
                # Source the fixture twice, like a login shell also loading its rc.
                path = subprocess.check_output(
                    [shutil.which(shell) or "sh", "-c", '. "$1"; . "$1"; printf %s "$PATH"', "check", str(rc)],
                    env={"HOME": str(self.case), "PATH": "/usr/bin:/bin"}, text=True).split(":")
                for directory in (".local/bin", ".local/share/taffish/bin", "/usr/bin", "/bin"):
                    self.assertEqual(path.count(str(self.case / directory)), 1, path)

    def test_path_preference_and_boundaries(self):
        self.release("linux", "0.13.0")
        args = ("gitee", "linux", "0.13.0", None)
        rc = self.case / ".bashrc"
        env = {"SHELL": "/bin/bash", "CI": ""}
        self.install(*args, env_overrides=env)
        self.install(*args, terminal=b"", env_overrides=dict(env, CI="true"))
        self.install(*args, terminal=b"", env_overrides=dict(env, SHELL="/bin/unknown"))
        self.simulate_system_install("github", self.case / "system")
        self.install("github", "linux", "0.13.0", None, "--system", terminal=b"", env_overrides=env)
        self.assertFalse(rc.exists())
        self.assertFalse((self.case / ".profile").exists())
        self.install(*args, "--no-modify-path", terminal=b"", env_overrides=env)
        self.install(*args, "--modify-path", "--dry-run", env_overrides=env)
        self.install(*args, terminal=b"", env_overrides=env)
        self.assertFalse(rc.exists())
        marker = self.case / ".local/share/taffish/.path-disabled"
        self.assertEqual(marker.read_bytes(), b"")
        marker.write_bytes(b"user managed")
        self.install(*args, "--modify-path", env_overrides=env)
        self.assertEqual(marker.read_bytes(), b"user managed")
        self.assertFalse(rc.exists())
        marker.write_bytes(b"")
        self.install(*args, "--modify-path", env_overrides=env)
        self.assertFalse(marker.exists())
        self.assertIn(".local/bin", rc.read_text())
        linked = self.case / ".zshrc"
        dotfile = self.case / "managed-elsewhere"
        dotfile.write_text("# My settings\n")
        linked.symlink_to(dotfile)
        self.install(*args, terminal=b"", env_overrides=dict(env, SHELL="/bin/zsh", ZDOTDIR=str(self.case)))
        self.assertTrue(linked.is_symlink())
        self.assertEqual(dotfile.read_text(), "# My settings\n")

    def test_custom_path_activation(self):
        self.release("linux", "0.13.0")
        prefix = self.case / "local $dir"
        output, _ = self.install("github", "linux", "0.13.0", prefix, terminal=b"",
                                 env_overrides={"SHELL": "/bin/bash", "CI": ""})
        self.assertFalse((self.case / ".bashrc").exists())
        exports = [line.strip() for line in output.splitlines() if line.strip().startswith("export ")]
        script = "\n".join(exports + ['printf "%s\\n" "$TAFFISH_USER_HOME" "$PATH"'])
        home, path = subprocess.check_output(["sh", "-c", script], text=True,
                                             env={"HOME": str(self.case), "PATH": "/bin"}).splitlines()
        self.assertEqual(home, str(prefix / "share/taffish"))
        self.assertIn(str(prefix / "bin"), path.split(":"))
        self.assertIn(str(prefix / "share/taffish/bin"), path.split(":"))

    def test_personal_skill_upgrade_and_reinstall(self):
        self.release("linux")
        self.install("github", "linux", "0.12.0", None, "--local")
        home = self.case / ".local/share/taffish"
        self.assertFalse((home / "share/skills").exists())
        self.assertFalse((self.case / ".agents").exists())
        self.release("linux", "0.13.0")
        self.install("github", "linux", "0.13.0", None, "--verify", "gpg")
        folder = self.assert_skill(home, self.case / ".local/bin")
        links = [self.case / client / "skills" / SKILL for client in (".agents", ".claude")]
        for link in links:
            self.assert_skill_link(link, folder)
        entry = folder / "SKILL.md"
        before = entry.stat().st_mtime_ns
        self.install("gitee", "linux", "0.13.0", None, "--user")
        self.assertEqual(entry.stat().st_mtime_ns, before)
        # Only the outer package changes, even the program versions stay identical.
        updated = entry.read_bytes() + b"\nUpdated help\n"
        self.release("linux", "0.13.0", extra_files={f"skills/{SKILL}/SKILL.md": updated})
        self.install("github", "linux", "0.13.0", None)
        self.assertIn('binary_action = "unchanged"', (home / "install-receipt.toml").read_text())
        for link in links:
            self.assertEqual((link / "SKILL.md").read_bytes(), updated)
        self.release("linux", "0.13.1")
        self.install("gitee", "linux", "0.13.1", None, "--verify", "gpg", accept=False)
        self.assert_skill(home, self.case / ".local/bin")
        for link in links:
            self.assert_skill_link(link, folder)

    def test_skill_opt_out_and_recovery_across_versions(self):
        home = self.case / ".local/share/taffish"
        marker = home / ".skill-disabled"
        self.release("darwin", "0.13.0")
        self.install("github", "darwin", "0.13.0", None, "--no-skill")
        self.release("darwin", "0.14.0")
        args = ("gitee", "darwin", "0.14.0", None)
        self.install(*args)
        self.assertTrue(marker.exists())
        self.assertFalse((home / "share/skills" / SKILL).exists())
        self.install(*args, "--with-skill")
        self.assertFalse(marker.exists())
        folder = self.assert_skill(home, self.case / ".local/bin")
        receipt = home / "install-receipt.toml"
        before = receipt.read_bytes()
        future = "1.0.0-rc.1+build.1"
        self.release("darwin", future, fault="missing-skill")
        self.install("github", "darwin", future, None, "--no-skill", success=False)
        self.assertEqual((self.case / "program-invocations").read_text(), "")
        self.assertEqual(receipt.read_bytes(), before)
        self.assertFalse(marker.exists())
        self.assert_skill(home, self.case / ".local/bin")
        self.release("darwin", future)
        self.install("github", "darwin", future, None)
        self.assertIn(f'version = "{future}"', receipt.read_text())
        self.assert_skill(home, self.case / ".local/bin")
        for client in (".agents", ".claude"):
            self.assert_skill_link(self.case / client / "skills" / SKILL, folder)

    def test_command_identity_rejects_prefixes_and_substitutions(self):
        self.release("darwin", "0.13.0")
        args = ("github", "darwin", "0.13.0", None, "--verify", "sha256")
        folder = self.case / ".local/bin"
        folder.mkdir(parents=True)
        for name, reported in zip(PROGRAMS, ("taffy 9.1.0", "taffish-other 1.2.3", "taffish-mcp unknown")):
            with self.subTest(command=name):
                path = folder / name
                data = f'#!/bin/sh\necho "{reported}"\n'.encode()
                path.write_bytes(data)
                path.chmod(0o755)
                output, _ = self.install(*args, success=False)
                self.assertIn("refusing to replace non-TAFFISH command", output)
                self.assertEqual(path.read_bytes(), data)
                self.assertEqual(list(folder.iterdir()), [path])
                path.unlink()
        self.install(*args)
        receipt = self.case / ".local/share/taffish/install-receipt.toml"
        before = receipt.read_bytes()
        path = folder / "taffish"
        data = b'#!/bin/sh\ntouch "$HOME/unexpected-run"\necho "taffish 0.13.0"\n'
        path.write_bytes(data)
        output, _ = self.install(*args, success=False)
        self.assertIn("refusing to replace non-TAFFISH command", output)
        self.assertFalse((self.case / "unexpected-run").exists())
        self.assertEqual(path.read_bytes(), data)
        self.assertEqual(receipt.read_bytes(), before)
        self.install(*args, "--force")
        self.assertNotEqual(path.read_bytes(), data)
        self.assertFalse((self.case / "unexpected-run").exists())

    def test_reinstall_repairs_executables_and_records_literal_backslash(self):
        self.release("darwin", "0.13.0")
        prefix = self.case / r"安装 用户\bin tree"
        args = ("github", "darwin", "0.13.0", prefix, "--verify", "sha256")
        self.install(*args)
        receipt = prefix / "share/taffish/install-receipt.toml"
        for flags in ((), ("--force",)):
            for name in PROGRAMS:
                (prefix / "bin" / name).chmod(0o644)
            self.install(*args, *flags)
            self.assertIn('binary_action = "installed"', receipt.read_text())
            for name in PROGRAMS:
                path = prefix / "bin" / name
                self.assertEqual(path.stat().st_mode & 0o777, 0o755)
                self.assertEqual(subprocess.check_output([path, "--version"], text=True).split(),
                                 [name, "0.13.0"])
                key = name.replace("-", "_") + "_sha256"
                self.assertIn(f'{key} = "{digest(path.read_bytes())}"', receipt.read_text().splitlines())
        self.install(*args)
        self.assertIn('binary_action = "unchanged"', receipt.read_text())
        for name in PROGRAMS:
            self.assertIn(f"/bin/{name} --version", (self.case / "program-invocations").read_text())

    def test_skill_link_modes_and_custom_paths(self):
        self.release("darwin", "0.13.0")
        for mode, detected in (("all", False), ("none", False),
                               ("detected", False), ("detected", True)):
            with self.subTest(mode=mode, detected=detected):
                user = self.case / f"test {mode} {detected}"
                prefix = user / "目录 with spaces"
                if detected:
                    (user / ".claude").mkdir(parents=True)
                output, _ = self.install("gitee", "darwin", "0.13.0", prefix, "--skill-links", mode,
                                         env_overrides={"HOME": str(user)})
                self.assertEqual(output.count(REFRESH_HINT), int(mode != "none"), output)
                folder = self.assert_skill(prefix / "share/taffish", prefix / "bin")
                for client, present in ((".agents", mode != "none"), (".claude", mode == "all" or detected)):
                    if present:
                        self.assert_skill_link(user / client / "skills" / SKILL, folder)
                    else:
                        self.assertFalse((user / client).exists())
        home, commands = self.case / "other home", self.case / "other bin"
        env = {"TAFFISH_USER_HOME": str(home), "TAFFISH_INSTALL_BIN_DIR": str(commands)}
        output, _ = self.install("github", "darwin", "0.13.0", None, env_overrides=env)
        self.assertNotIn(REFRESH_HINT, output)
        folder = self.assert_skill(home, commands)
        self.assertFalse((self.case / ".agents").exists())
        self.install("github", "darwin", "0.13.0", None, "--with-skill", env_overrides=env)
        self.assert_skill_link(self.case / ".agents/skills" / SKILL, folder)

    def test_skill_opt_out_individual_urls_then_bundle(self):
        binaries = scripts("0.13.0", "darwin-arm64")
        directory = self.mirror / "v0.13.0/target"
        directory.mkdir(parents=True)
        base = PROVIDERS["github"][1] + "/v0.13.0/target/"
        manifest = directory / "SHA256SUMS"
        raw = ["github", "darwin", "0.13.0", None, "--verify", "sha256", "--checksum-file", str(manifest)]
        for program, name in zip(PROGRAMS, binaries):
            (directory / name).write_bytes(binaries[name])
            raw.extend([f"--{program}-url", base + name])
        home = self.case / ".local/share/taffish"
        marker = home / ".skill-disabled"
        _, requests = self.install(*raw, "--no-skill", "--dry-run")
        self.assertFalse(requests)
        self.assertFalse(marker.exists())
        manifest.write_bytes(checksums({name: b"wrong" for name in binaries}))
        output, _ = self.install(*raw, "--no-skill", success=False)
        self.assertIn("SHA256 mismatch", output)
        self.assertFalse(marker.exists())
        manifest.write_bytes(checksums(binaries))
        self.install(*raw)
        self.assertFalse(marker.exists())
        self.install(*raw, "--no-skill")
        self.assertEqual(marker.read_text(), "taffish-skill-v1\n")
        self.release("darwin", "0.13.0")
        bundle = ("gitee", "darwin", "0.13.0", None, "--verify", "sha256")
        self.install(*bundle)
        self.assertFalse((home / "share/skills").exists())
        self.assertFalse((self.case / ".agents").exists())
        self.assertFalse((self.case / ".claude").exists())
        self.install(*bundle, "--with-skill")
        self.assertFalse(marker.exists())
        folder = self.assert_skill(home, self.case / ".local/bin")
        self.assert_skill_link(self.case / ".agents/skills" / SKILL, folder)

    def test_skill_opt_out_offline_and_restore(self):
        name = self.release("linux", "0.13.0")
        archive = self.mirror / "v0.13.0/target/packages-0.13.0" / name
        renamed = archive.with_name("offline package")
        archive.rename(renamed)
        home = self.case / ".local/share/taffish"
        options = ("--local", "--archive", str(renamed), "--verify", "gpg")
        for additional in (("--no-skill",), ()):
            output, requests = self.install("gitee", "linux", "0.13.0", None, *options, *additional)
            self.assertNotIn(REFRESH_HINT, output)
            self.assertEqual(requests, [])
            self.assertTrue((home / "install-receipt.toml").is_file())
            self.assertFalse((home / "share/skills" / SKILL).exists())
            self.assertFalse((self.case / ".agents").exists())
        _, requests = self.install("github", "linux", "0.13.0", None, *options, "--with-skill")
        self.assertEqual(requests, [])
        folder = self.assert_skill(home, self.case / ".local/bin")
        link = self.case / ".agents/skills" / SKILL
        self.assert_skill_link(link, folder)
        output, _ = self.install("github", "linux", "0.13.0", None, *options, "--no-skill")
        self.assertIn("existing Skill links may still be active", output)
        self.assertNotIn(REFRESH_HINT, output)
        self.assert_skill_link(link, folder)

    def test_skill_recovery_requires_only_original_managed_binding(self):
        self.release("darwin", "0.13.0")
        args = ("github", "darwin", "0.13.0", None, "--verify", "sha256")
        self.install(*args)
        home = self.case / ".local/share/taffish"
        root = home / "share/skills"
        folder = root / SKILL
        folder.rename(self.case / "saved skill")
        binding = root / ".taffish-local"
        original = binding.read_bytes()
        record = home / ".skill-install-record"
        previous = record.read_bytes()
        output, _ = self.install(*args)
        self.assertIn("Skill conflict", output)
        self.assertFalse(folder.exists())
        extra = root / "unmanaged"
        extra.write_text("keep")
        output, _ = self.install(*args, "--with-skill", "--force", success=False)
        self.assertIn("Skill conflict", output)
        self.assertEqual(extra.read_text(), "keep")
        extra.unlink()
        binding.write_bytes(original + b"modified\n")
        self.install(*args, "--with-skill", success=False)
        self.assertEqual(binding.read_bytes(), original + b"modified\n")
        binding.write_bytes(original)
        folder.symlink_to(self.case / "dangling")
        self.install(*args, "--with-skill", success=False)
        self.assertTrue(folder.is_symlink())
        folder.unlink()
        self.assertEqual(record.read_bytes(), previous)
        output, requests = self.install(*args, "--with-skill", "--dry-run")
        self.assertFalse(requests)
        self.assertIn("Skill (planned)", output)
        self.assertFalse(folder.exists())
        output, _ = self.install(*args, "--with-skill")
        self.assertIn("Skill links: 2/2", output)
        self.assertEqual(output.count(REFRESH_HINT), 1)
        self.assertEqual(binding.read_bytes(), original)
        self.assert_skill(home, self.case / ".local/bin")
        self.assert_skill_link(self.case / ".agents/skills" / SKILL, folder)

    def test_skill_link_preview_and_downgrade_warnings(self):
        self.release("darwin", "0.13.0")
        args = ("github", "darwin", "0.13.0", None, "--verify", "sha256")
        legacy = self.case / ".agents/skills/taffish"
        legacy.mkdir(parents=True)
        output, _ = self.install(*args)
        self.assertIn("existing legacy Skill", output)
        link = legacy.parent.resolve() / SKILL
        link.unlink()
        output, requests = self.install(*args, "--dry-run")
        self.assertFalse(requests)
        self.assertIn(f"previously removed: {link}", output)
        self.assertNotIn(REFRESH_HINT, output)
        self.assertNotIn(f"Skill link (plan) : {link}", output)
        self.assertFalse(link.is_symlink())
        output, _ = self.install(*args)
        self.assertIn("Skill links: 1/2", output)
        self.assertIn(REFRESH_HINT, output)
        self.assertFalse(link.is_symlink())
        link.mkdir()
        output, _ = self.install(*args, "--dry-run")
        self.assertIn("Skill link conflict", output)
        self.assertFalse(link.is_symlink())
        link.rmdir()
        self.install(*args, "--with-skill")
        self.release("darwin", "0.12.0")
        output, _ = self.install("github", "darwin", "0.12.0", None, "--local")
        self.assertIn("older MCP versions may expose management tools", output)
        self.assertNotIn(REFRESH_HINT, output)
        self.assertTrue(link.is_symlink())
        self.assertTrue(legacy.is_dir())

    def test_skill_user_edits_and_foreign_links_are_preserved(self):
        self.release("linux", "0.13.0")
        common = self.case / ".agents/skills" / SKILL
        common.mkdir(parents=True)
        marker = common / "SKILL.md"
        marker.write_text("manual install")
        claude = self.case / ".claude/skills" / SKILL
        claude.parent.mkdir(parents=True)
        missing = self.case / "user symlink target"
        claude.symlink_to(missing)
        for args, success in ((("--force",), True), (("--with-skill",), False)):
            output, _ = self.install("github", "linux", "0.13.0", None, "--verify", "sha256",
                                     *args, success=success)
            self.assertIn("conflict", output.lower())
            self.assertNotIn(REFRESH_HINT, output)
            self.assertEqual(marker.read_text(), "manual install")
            self.assertFalse(common.is_symlink())
            self.assertEqual(os.readlink(claude), str(missing))
            self.assertTrue((self.case / ".local/bin/taf").is_file())

        # A change in a managed tree must be noticed even if the packaged files
        # and the programs are identical to the previous install.
        prefix = self.case / "custom"
        self.install("github", "linux", "0.13.0", prefix, "--verify", "sha256")
        folder = prefix / "share/taffish/share/skills" / SKILL
        for name in ("SKILL.md", "additional notes"):
            with self.subTest(name=name):
                path = folder / name
                original = path.read_bytes() if path.exists() else None
                path.write_text("user edits")
                output, _ = self.install("github", "linux", "0.13.0", prefix, "--force", "--verify", "sha256")
                self.assertIn("conflict", output.lower())
                self.assertEqual(path.read_text(), "user edits")
                if original is not None:
                    path.write_bytes(original)

    def test_skill_discovery_does_not_follow_redirected_roots(self):
        self.release("linux", "0.13.0")
        other = self.case / "unrelated"
        other.mkdir()
        (self.case / ".agents").symlink_to(other, target_is_directory=True)
        self.install("github", "linux", "0.13.0", None, "--verify", "sha256")
        self.assertEqual(list(other.iterdir()), [])
        self.assertTrue((self.case / ".agents").is_symlink())

    def test_skill_update_rollback_and_removed_link(self):
        self.release("linux", "0.13.0")
        args = ("github", "linux", "0.13.0", None, "--verify", "sha256")
        self.install(*args)
        home = self.case / ".local/share/taffish"
        entry = self.case / ".agents/skills" / SKILL / "SKILL.md"
        removed = self.case / ".claude/skills" / SKILL
        removed.unlink()
        removed.parent.rmdir()
        removed.parent.parent.rmdir()
        record = home / ".skill-install-record"
        previous = record.read_bytes()
        updated = entry.read_bytes() + b"\nReplacement\n"
        self.release("linux", "0.13.0", extra_files={f"skills/{SKILL}/SKILL.md": updated})
        # Interrupt the skill record commit once, after swapping in new bytes.
        tools = self.case / "bin"
        tools.mkdir()
        marker = self.case / "receipt-failure"
        marker.touch()
        shim = tools / "mv"
        shim.write_text('''#!/bin/sh
for destination do :; done
case "$destination" in
    */.skill-install-record)
        if [ -f "$RECEIPT_FAIL_ONCE" ]; then
            rm "$RECEIPT_FAIL_ONCE"
            exit 41
        fi ;;
esac
exec /bin/mv "$@"
''')
        shim.chmod(0o755)
        output, _ = self.install(*args)
        self.assertFalse(marker.exists(), "fault must reach the Skill commit")
        self.assertIn("skill", output.lower())
        self.assertEqual(previous, record.read_bytes())
        self.assert_skill(home, self.case / ".local/bin")
        self.assertFalse(list((home / "share").glob(".skill-tx.*")))
        self.install(*args)
        self.assertEqual(entry.read_bytes(), updated)
        self.assertFalse(removed.is_symlink())
        self.assertFalse(removed.parent.parent.exists())
        self.install(*args, "--with-skill")
        self.assert_skill_link(removed, entry.parent)

    def test_skill_skips_symlinked_mcp_even_if_bytes_match(self):
        self.release("linux", "0.13.0")
        args = ("github", "linux", "0.13.0", None, "--verify", "sha256")
        self.install(*args, "--no-skill")
        mcp = self.case / ".local/bin/taffish-mcp"
        elsewhere = self.case / "another-mcp"
        mcp.rename(elsewhere)
        mcp.symlink_to(elsewhere)
        output, _ = self.install(*args, "--with-skill", success=False)
        self.assertIn(f"refusing to replace non-TAFFISH command: {mcp}", output)
        self.assertFalse((self.case / ".agents").exists())
        self.assertTrue(mcp.is_symlink())
        self.assertTrue((self.case / ".local/share/taffish/.skill-disabled").is_file())

    def test_machine_skill_links_use_only_admin_directories(self):
        for osname in ("linux", "darwin"):
            self.release(osname, "0.13.0")
            for mode in ("all", "detected", "none"):
                with self.subTest(os=osname, mode=mode):
                    system = self.case / f"{osname}-{mode}"
                    etc = system / "etc"
                    library = system / "Library/Application Support"
                    self.simulate_system_install("github", system)
                    options = [] if mode == "all" else ["--skill-links", mode]
                    if mode == "detected":
                        (etc / "codex").mkdir()
                        (etc / "codex").chmod(0o755)
                    # Only the installer child receives the specified umask.
                    mask = {"all": 0o027, "detected": 0o002, "none": 0o077}[mode]
                    if (osname, mode) == ("darwin", "all"):
                        # Existing public roots must not hide private subdirectories.
                        mask = 0o077
                        for relative in ("usr", "usr/local", "usr/local/bin", "opt", "opt/taffish",
                                         "opt/taffish/share"):
                            (system / relative).mkdir()
                            (system / relative).chmod(0o755)
                    output, _ = self.install("github", osname, "0.13.0", None, "--system", "--verify", "sha256",
                                             *options, umask=mask)
                    self.assertEqual(output.count(REFRESH_HINT), int(mode != "none"), output)
                    # The real temporary container above the simulated machine is private.
                    self.assertFalse([line for line in output.splitlines() if str(system) in line
                                      and line.startswith("[TAFFISH-INSTALL-WARN] system ")], output)
                    for directory, _, _ in os.walk(system):
                        self.assertEqual(Path(directory).stat().st_mode & 0o777, 0o755, directory)
                    folder = self.assert_skill(system / "opt/taffish", system / "usr/local/bin", "system")
                    self.assertEqual((folder.parent / ".taffish-local").stat().st_mode & 0o777, 0o644)
                    for path in (etc / "agents", etc / "codex"):
                        if mode != "none":
                            self.assert_skill_link(path / "skills" / SKILL, folder)
                        else:
                            self.assertFalse(path.exists())
                    for client, base, rest, platform in (
                            ("claude-code", etc, ".claude/skills", "linux"),
                            ("opencode", etc, "skills", "linux"),
                            ("ClaudeCode", library, ".claude/skills", "darwin"),
                            ("opencode", library, "skills", "darwin")):
                        if mode == "all" and platform == osname:
                            self.assert_skill_link(base / client / rest / SKILL, folder)
                        else:
                            self.assertFalse((base / client).exists())
                    self.assertFalse((self.case / ".agents").exists())
                    self.assertFalse((self.case / ".claude").exists())

    def test_machine_skill_reactivate_after_permissive_umask(self):
        self.release("linux", "0.13.0")
        system = self.case / "system"
        self.simulate_system_install("github", system)
        args = ("github", "linux", "0.13.0", None, "--system", "--verify", "sha256")
        home = system / "opt/taffish"
        self.install(*args, "--no-skill", umask=0o002)
        self.assertTrue((home / ".skill-disabled").is_file())
        self.assertFalse((home / "share/skills").exists())
        self.assertFalse((system / "etc/agents").exists())
        for path in (system / "usr/local/bin", home, home / "share", home / "apps", home / "index",
                     home / "images", home / "images/sif", home / "share/completions/bash"):
            self.assertEqual(path.stat().st_mode & 0o777, 0o755, path)
        self.install(*args, "--with-skill", umask=0o077)
        self.assertFalse((home / ".skill-disabled").exists())
        folder = self.assert_skill(home, system / "usr/local/bin", "system")
        for client in ("agents", "codex", "claude-code/.claude", "opencode"):
            self.assert_skill_link(system / "etc" / client / "skills" / SKILL, folder)

    def test_machine_skill_preview_by_ordinary_user(self):
        system = self.case / "system"
        self.simulate_system_install("github", system)
        installer = self.install_dir / PROVIDERS["github"][0]
        # Report a non-root caller and root-owned client bases without sudo.
        fake_owner = """taffish_root_user_p() { return 1; }
taffish_current_uid() { echo 12345; }
stat() {
    if [ "$1" = -c ] && [ "$2" = '%u %a' ]; then echo '0 755'
    else command stat "$@"
    fi
}"""
        installer.write_text(installer.read_text().replace("taffish_root_user_p() { return 0; }", fake_owner))
        for osname in RUNTIME_FILES:
            output, requests = self.install("github", osname, "0.13.0", None, "--system", "--dry-run")
            self.assertFalse(requests)
            self.assertNotIn("Skill link conflict", output)
            self.assertEqual(output.count("Skill link (plan)"), 4, output)
            self.assertFalse((system / "opt").exists())
            self.assertFalse((system / "etc/agents").exists())

    def test_machine_skill_preflight_preserves_admin_restrictions(self):
        self.release("linux", "0.13.0")
        system = self.case / "system"
        self.simulate_system_install("github", system)
        prefix = system / "restricted tree"
        home = prefix / "share/taffish"
        modes = {prefix: 0o750, prefix / "bin": 0o775, prefix / "share": 0o711,
                 home: 0o700, home / "apps": 0o750, home / "share": 0o750,
                 home / "share/licenses": 0o750, home / "images": 0o755, home / "images/sif": 0o700}
        for path, mode in modes.items():
            path.mkdir()
            path.chmod(mode)
        args = ("github", "linux", "0.13.0", prefix, "--system", "--no-skill", "--verify", "sha256")
        preview, requests = self.install(*args, "--dry-run")
        self.assertFalse(requests)
        self.assertFalse((home / "index").exists())
        actual, _ = self.install(*args, umask=0o077)
        for path, mode in modes.items():
            self.assertEqual(path.stat().st_mode & 0o777, mode, path)
            for output in (preview, actual):
                warnings = [line for line in output.splitlines() if line.startswith("[TAFFISH-INSTALL-WARN] system ")
                            and line.endswith(f": {path}")]
                self.assertEqual(len(warnings), 0 if mode in (0o711, 0o755) else 1, output)
        self.assertEqual((home / "index/snapshots").stat().st_mode & 0o777, 0o755)
        self.assertTrue((prefix / "bin/taf").is_file())
        licenses = home / "share/licenses"
        licenses.chmod(0o1755)
        output, _ = self.install(*args, success=False)
        self.assertIn(f"unsupported license directory mode 1755: {licenses}", output)
        self.assertEqual(licenses.stat().st_mode & 0o7777, 0o1755)

    def test_machine_skill_avoids_writable_and_redirected_client_directories(self):
        self.release("linux", "0.13.0")
        system = self.case / "system"
        self.simulate_system_install("github", system)
        etc = system / "etc"
        codex = etc / "codex"
        codex.mkdir()
        codex.chmod(0o777)
        foreign = self.case / "another-account"
        foreign.mkdir()
        (etc / "opencode").symlink_to(foreign, target_is_directory=True)
        output, _ = self.install("github", "linux", "0.13.0", None, "--system", "--verify", "sha256")
        self.assertIn("conflict", output.lower())
        self.assertIn(REFRESH_HINT, output)
        self.assertEqual(list(codex.iterdir()), [])
        self.assertEqual(list(foreign.iterdir()), [])
        self.assert_skill_link(etc / "agents/skills" / SKILL, system / "opt/taffish/share/skills" / SKILL)

    def test_skill_preview_and_rejected_inputs(self):
        for args, ok in ((("--dry-run",), True), (("--skill-links", "unknown"), False),
                         (("--with-skill", "--no-skill"), False)):
            output, requests = self.install("github", "linux", "0.13.0", None, *args, success=ok)
            self.assertIn("skill", output.lower())
            self.assertEqual(requests, [])
        self.release("linux", "0.13.0")
        self.install("github", "linux", "0.13.0", None, "--show-runtime-license", accept=False)
        for fault in ("missing-skill", "empty-skill", "foreign-skill"):
            with self.subTest(fault=fault):
                self.release("linux", "0.13.0", fault=fault)
                output, requests = self.install("github", "linux", "0.13.0", None, accept=False, success=False)
                self.assertIn("skill", output.lower())
                # A verified bundle with a bad Skill stops before any candidate can run.
                self.assertIn(INSTALL_NOTICE, output)
                self.assertEqual((self.case / "program-invocations").read_text(), "")
                self.assertTrue(requests and all(r.startswith(GITHUB_RELEASE) for r in requests))
        for path in (".local", ".agents", ".claude"):
            self.assertFalse((self.case / path).exists())
        self.release("linux", "0.13.0")
        self.install("github", "linux", "0.13.0", None, "--verify", "none")
        self.assertTrue((self.case / ".local/bin/taf").exists())
        self.assertFalse((self.case / ".local/share/taffish/share/skills" / SKILL).exists())
        self.assertFalse((self.case / ".agents").exists())

    def test_github_release_availability_falls_back_to_one_raw_set(self):
        version = "0.12.0"
        name = self.release("linux")
        prefix = self.case / "installed"
        raw = PROVIDERS["github"][1] + "/v0.12.0/target/packages-0.12.0/"
        release = GITHUB_RELEASE + "/v0.12.0/"
        for filename, transfer_status in ((name, 22), (name, 18), *( (s, 22) for s in ARCHIVE_SIDECARS)):
            with self.subTest(asset=filename, status=transfer_status):
                marker = self.release_assets / (filename + ".download-status")
                marker.write_text(str(transfer_status))
                output, requests = self.install("github", "linux", version, prefix, "--verify", "gpg")
                marker.unlink()
                first_raw = next(i for i, url in enumerate(requests) if url.startswith(raw))
                self.assertIn(release + filename, requests[:first_raw])
                self.assertCountEqual(requests[first_raw:], [raw + s for s in (name, *ARCHIVE_SIDECARS)])
                self.assertIn("trying same-tag GitHub raw", output)
                self.assertIn("platform package source: GitHub raw", output)
                self.assertIn('verification = "gpg"', (prefix / "share/taffish/install-receipt.toml").read_text())
        # Both candidates lack the required archive. The prior installation must survive.
        receipt = prefix / "share/taffish/install-receipt.toml"
        before = receipt.read_bytes()
        (self.release_assets / name).unlink()
        (self.checkout / "target/packages-0.12.0" / name).unlink()
        _, requests = self.install("github", "linux", version, prefix, success=False)
        self.assertIn(release + name, requests)
        self.assertIn(raw + name, requests)
        self.assertEqual(receipt.read_bytes(), before)

    def test_github_release_integrity_failures_never_fetch_raw(self):
        name = self.release("linux")
        prefix = self.case / "installed"
        self.install("github", "linux", "0.12.0", prefix, "--local")
        protected = [prefix / "share/taffish/install-receipt.toml", *(prefix / "bin" / n for n in PROGRAMS)]
        before = {p: p.read_bytes() for p in protected}
        raw_files = self.checkout / "target/packages-0.12.0"
        good_files = {p.name: p.read_bytes() for p in raw_files.iterdir()}
        for fault, expected in (
                ("bad-archive", "SHA256 mismatch"), ("bad-outer-signature", "signature verification failed"),
                ("bad-binary", "SHA256 mismatch"), ("bad-inner-signature", "signature verification failed"),
                ("bad-key", "fingerprint mismatch"), ("bad-archive-missing-signature", "SHA256 mismatch"),
                ("invalid-manifest-missing-signature", "has no entry")):
            with self.subTest(fault=fault):
                self.release("linux", fault=fault)
                for filename, content in good_files.items():
                    (raw_files / filename).write_bytes(content)
                if fault == "bad-key":
                    shutil.copyfile(ROOT / "test/installer/fixtures/untrusted-public-key.asc",
                                    self.release_assets / ARCHIVE_SIDECARS[2])
                if fault.endswith("-missing-signature"):
                    (self.release_assets / ARCHIVE_SIDECARS[1]).unlink()
                    bad_file = name if fault.startswith("bad-archive") else ARCHIVE_SIDECARS[0]
                    (self.release_assets / bad_file).write_bytes(b"HTTP 200 but not the requested data")
                for mode in ("auto", "gpg"):
                    output, requests = self.install("github", "linux", "0.12.0", prefix,
                                                    "--verify", mode, success=False)
                    self.assertIn(expected, output)
                    self.assertTrue(requests)
                    self.assertTrue(all(r.startswith(GITHUB_RELEASE + "/") for r in requests), requests)
                    self.assertEqual({p: p.read_bytes() for p in protected}, before)

    def test_github_curl_redirect_and_handshake_failures(self):
        name = self.release("linux")
        prefix = self.case / "installed"
        release = GITHUB_RELEASE + "/v0.12.0/"
        raw = PROVIDERS["github"][1] + "/v0.12.0/target/packages-0.12.0/"
        status_file = self.release_assets / (name + ".download-status")
        stderr_file = self.release_assets / (name + ".download-stderr")
        reset = "curl: (35) Recv failure: Connection reset by peer"
        tls_error = "curl: (35) OpenSSL: error:0A000410:SSL routines::sslv3 alert handshake failure"
        for status, diagnostic, fallback in (
                (47, "curl: (47) Maximum (50) redirects followed", True),
                (35, reset, True),
                (35, tls_error, False),
                (35, "", False),
                (35, reset + "\n" + tls_error, False),
                (35, tls_error + "\n" + reset, False),
                (35, "curl: (35) error loading certificate file: /tmp/Connection reset by peer", False),
                (60, "curl: (60) SSL certificate problem: certificate has expired", False)):
            with self.subTest(status=status, diagnostic=diagnostic):
                status_file.write_text(str(status))
                stderr_file.write_text(diagnostic + "\n")
                output, requests = self.install("github", "linux", "0.12.0", prefix,
                                                "--verify", "gpg", success=fallback)
                if diagnostic:
                    self.assertIn(diagnostic.splitlines()[-1], output)
                self.assertCountEqual([url for url in requests if url.startswith(release)],
                                      [release + item for item in (*ARCHIVE_SIDECARS, name)])
                raw_requests = [url for url in requests if url.startswith(raw)]
                if fallback:
                    self.assertCountEqual(raw_requests, [raw + item for item in (*ARCHIVE_SIDECARS, name)])
                    self.assertIn("platform package source: GitHub raw", output)
                    receipt = (prefix / "share/taffish/install-receipt.toml").read_text()
                    self.assertIn('archive_verification = "gpg"', receipt)
                else:
                    self.assertEqual(raw_requests, [])

    def test_github_auto_uses_existing_raw_verification_policy(self):
        name = self.release("linux")
        prefix = self.case / "installed"
        raw_dir = self.checkout / "target/packages-0.12.0"
        (self.release_assets / ARCHIVE_SIDECARS[1]).unlink()
        (raw_dir / ARCHIVE_SIDECARS[1]).unlink()
        raw = PROVIDERS["github"][1] + "/v0.12.0/target/packages-0.12.0/"
        output, requests = self.install("github", "linux", "0.12.0", prefix)
        self.assertIn("platform package source: GitHub raw", output)
        self.assertIn(raw + name, requests)
        receipt = (prefix / "share/taffish/install-receipt.toml").read_text()
        self.assertIn('archive_verification = "sha256"', receipt)
        self.assertIn('verification = "sha256"', receipt)
        self.install("github", "linux", "0.12.0", prefix, "--verify", "gpg", success=False)
        for mode, assets in (("none", [name]), ("sha256", [name, ARCHIVE_SIDECARS[0]])):
            with self.subTest(mode=mode):
                _, requests = self.install("github", "linux", "0.12.0", prefix, "--verify", mode)
                self.assertCountEqual(requests, [GITHUB_RELEASE + "/v0.12.0/" + asset for asset in assets])

    def test_github_custom_raw_sources_and_explicit_key(self):
        self.release("linux")
        prefix = self.case / "installed"
        custom = "https://example.invalid/mirror"
        fork = "https://raw.githubusercontent.com/fork/taffish"
        for base, options, env in ((custom, ["--raw-base-url", custom + "/v0.12.0"], {}),
                                   (custom, [], {"TAFFISH_INSTALL_RAW_BASE_URL": custom + "/v0.12.0"}),
                                   (fork, ["--repo", "fork/taffish"], {})):
            with self.subTest(base=base, options=options, env=env):
                _, requests = self.install("github", "linux", "0.12.0", prefix, *options, raw_base=base,
                                           env_overrides=env)
                self.assertTrue(requests)
                self.assertTrue(all(r.startswith(base + "/v0.12.0/") for r in requests), requests)
        release = GITHUB_RELEASE + "/v0.12.0/"
        for flag, key in (("--release-key-url", release + "absent-explicit-key.asc"),
                          ("--release-key-file", str(self.case / "absent-explicit-key.asc"))):
            with self.subTest(flag=flag):
                _, requests = self.install("github", "linux", "0.12.0", prefix, flag, key, success=False)
                self.assertTrue(all(r.startswith(release) for r in requests), requests)
                self.assertNotIn(release + ARCHIVE_SIDECARS[2], requests)

    def test_download_client_errors_and_auto_without_gpg(self):
        # Give the installer ordinary shell utilities, one controlled downloader and no GPG tools.
        name = self.release("linux")
        for client, unavailable, local_error, tls_error in (("curl", 28, 23, 60), ("wget", 4, 3, 5)):
            with self.subTest(client=client):
                tools = self.case / client
                tools.mkdir()
                for tool in ("awk", "cat", "chmod", "cmp", "cp", "cut", "date", "dirname", "find", "grep",
                             "gzip", "head", "id", "mkdir", "mktemp", "mv", "rm", "rmdir", "sed", "sh",
                             "sha256sum", "shasum", "tar", "tr", "uname", "wc"):
                    path = shutil.which(tool)
                    if path:
                        (tools / tool).symlink_to(path)
                (tools / client).symlink_to(self.root / "bin" / client)
                env = {"PATH": str(tools)}
                prefix = self.case / ("installed-" + client)
                marker = self.release_assets / (name + ".download-status")
                release = GITHUB_RELEASE + "/v0.12.0/"
                raw = PROVIDERS["github"][1] + "/v0.12.0/target/packages-0.12.0/"
                raw_dir = self.checkout / "target/packages-0.12.0"
                for directory in (self.release_assets, raw_dir):
                    for optional_asset in ARCHIVE_SIDECARS[1:]:
                        (directory / (optional_asset + ".download-status")).write_text(str(tls_error))
                output, requests = self.install("github", "linux", "0.12.0", prefix, env_overrides=env)
                self.assertIn("platform package source: GitHub Release", output)
                self.assertEqual(requests, [release + ARCHIVE_SIDECARS[0], release + name])
                receipt = (prefix / "share/taffish/install-receipt.toml").read_text()
                self.assertIn('archive_verification = "sha256"', receipt)
                self.assertIn('verification = "sha256"', receipt)
                marker.write_text(str(unavailable))
                output, requests = self.install("github", "linux", "0.12.0", prefix, env_overrides=env)
                self.assertIn("platform package source: GitHub raw", output)
                self.assertEqual(requests, [release + ARCHIVE_SIDECARS[0], release + name,
                                            raw + ARCHIVE_SIDECARS[0], raw + name])
                for status in (local_error, tls_error):
                    marker.write_text(str(status))
                    _, requests = self.install("github", "linux", "0.12.0", prefix, env_overrides=env, success=False)
                    self.assertTrue(all(url.startswith(GITHUB_RELEASE + "/") for url in requests), requests)
                marker.unlink()
                _, requests = self.install("github", "linux", "0.12.0", prefix, "--verify", "gpg",
                                           env_overrides=env, success=False)
                self.assertEqual(requests, [])
                for flag, key, expected in (
                        ("--release-key-file", str(self.case / "absent-key.asc"), [release + ARCHIVE_SIDECARS[0]]),
                        ("--release-key-url", release + "absent-key.asc",
                         [release + ARCHIVE_SIDECARS[0], release + "absent-key.asc"])):
                    _, requests = self.install("github", "linux", "0.12.0", prefix, flag, key,
                                               env_overrides=env, success=False)
                    self.assertEqual(requests, expected)

    def large_macos_release(self):
        # Incompressible data forces two actual 8 MiB transport chunks.
        return self.release("darwin", extra_files={
            "completion/transport-test-data": random.Random(176).randbytes(PART_SIZE + 4096)})

    def test_gitee_two_parts_restore_the_signed_archive(self):
        name = self.large_macos_release()
        packages = self.checkout / "target/packages-0.12.0"
        archive = packages / name
        expected = digest(archive.read_bytes())
        self.assertGreater(archive.stat().st_size, PART_SIZE)
        self.assertLess(archive.stat().st_size, 2 * PART_SIZE)
        archive.unlink()  # Gitee has only the parts; a fallback cannot hide a defect.
        prefix = self.case / "installed"
        _, requests = self.install("gitee", "darwin", "0.12.0", prefix, "--verify", "gpg")
        self.assertEqual([url.rsplit("/", 1)[-1] for url in requests[:3]],
                         [name + ".parts", name + ".part-aa", name + ".part-ab"])
        self.assertFalse(any(url.endswith("/" + name) for url in requests))
        receipt = (prefix / "share/taffish/install-receipt.toml").read_text()
        self.assertIn(f'archive_sha256 = "{expected}"', receipt)
        self.assertIn('archive_verification = "gpg"', receipt)
        for program in PROGRAMS:
            self.assertEqual(subprocess.check_output([prefix / "bin" / program, "--version"],
                                                     text=True).split(), [program, "0.12.0"])

    def test_gitee_part_faults_preserve_previous_install(self):
        prefix = self.case / "installed"
        self.release("darwin", "0.11.0")
        self.install("gitee", "darwin", "0.11.0", prefix, "--verify", "gpg")
        protected = [prefix / "share/taffish/install-receipt.toml",
                     *(prefix / "bin" / p for p in PROGRAMS)]
        before = {p: p.read_bytes() for p in protected}
        name = self.large_macos_release()
        packages = self.checkout / "target/packages-0.12.0"
        manifest = packages / (name + ".parts")
        first = packages / (name + ".part-aa")
        second = packages / (name + ".part-ab")
        originals = {p: p.read_bytes() for p in (manifest, first, second)}
        rows = originals[manifest].splitlines(keepends=True)
        faults = {
            "missing-list": "download failed:",
            "missing-second": "download failed:",
            "interrupted-second": "download failed:",
            "damaged-second": "SHA256 mismatch for " + second.name,
            "short-first": "incomplete non-final archive part",
            "empty-second": "invalid archive part size",
            "oversized-second": "invalid archive part size",
            "empty-list": "invalid archive part manifest",
            "swapped-list": "invalid archive part manifest",
            "duplicate-list": "invalid archive part manifest",
            "other-version": "invalid archive part manifest",
            "unsafe-path": "invalid archive part manifest",
            "too-many-parts": "invalid archive part manifest",
            "forged-part-and-list": "SHA256 mismatch for " + name + " (",
        }
        for fault, message in faults.items():
            with self.subTest(fault=fault):
                for path, content in originals.items():
                    path.write_bytes(content)
                interruption = self.mirror / "interrupt-second"
                interruption.unlink(missing_ok=True)
                if fault == "missing-list":
                    manifest.unlink()
                elif fault == "missing-second":
                    second.unlink()
                elif fault == "interrupted-second":
                    interruption.touch()
                elif fault == "damaged-second":
                    second.write_bytes(b"damaged")
                elif fault == "short-first":
                    first.write_bytes(b"short")
                elif fault == "empty-second":
                    second.write_bytes(b"")
                elif fault == "oversized-second":
                    second.write_bytes(b"x" * (PART_SIZE + 1))
                elif fault == "empty-list":
                    manifest.write_bytes(b"")
                elif fault == "swapped-list":
                    manifest.write_bytes(rows[1] + rows[0])
                elif fault == "duplicate-list":
                    manifest.write_bytes(rows[0] + rows[0])
                elif fault == "other-version":
                    manifest.write_bytes(originals[manifest].replace(b"0.12.0", b"0.13.0"))
                elif fault == "unsafe-path":
                    manifest.write_bytes(rows[0].replace(name.encode(), b"../../outside"))
                elif fault == "too-many-parts":
                    manifest.write_bytes(checksums({name + f".part-{chr(97+i//26)}{chr(97+i%26)}":
                                                   b"x" for i in range(65)}))
                elif fault == "forged-part-and-list":
                    second.write_bytes(b"replacement")
                    manifest.write_bytes(checksums({first.name: first.read_bytes(), second.name: b"replacement"}))
                output, requests = self.install("gitee", "darwin", "0.12.0", prefix,
                                                 "--verify", "gpg", success=False)
                self.assertIn(message, output)
                self.assertEqual({p: p.read_bytes() for p in protected}, before)
                self.assertEqual((self.case / "program-invocations").read_text(), "")
                self.assertFalse(any(url.endswith("/" + name) for url in requests))
                self.assertFalse(any("../" in url for url in requests))
        for path, content in originals.items():
            path.write_bytes(content)
        (self.mirror / "interrupt-second").unlink(missing_ok=True)
        self.install("gitee", "darwin", "0.12.0", prefix, "--verify", "gpg")
        self.assertIn("0.12.0", subprocess.check_output([prefix / "bin/taf", "--version"], text=True))

    def test_gitee_parts_keep_explicit_verify_none(self):
        self.release("darwin")
        prefix = self.case / "installed"
        _, requests = self.install("gitee", "darwin", "0.12.0", prefix, "--verify", "none")
        receipt = (prefix / "share/taffish/install-receipt.toml").read_text()
        self.assertIn('archive_verification = "none"', receipt)
        self.assertTrue(any(url.endswith(".parts") for url in requests))
        self.assertFalse(any(url.endswith("ARCHIVE-SHA256SUMS") for url in requests))

    def test_gitee_parts_do_not_replace_full_archive_authentication(self):
        prefix = self.case / "installed"
        self.release("darwin", "0.11.0")
        self.install("gitee", "darwin", "0.11.0", prefix, "--verify", "gpg")
        protected = [prefix / "share/taffish/install-receipt.toml",
                     *(prefix / "bin" / p for p in PROGRAMS)]
        before = {p: p.read_bytes() for p in protected}
        for fault in ("bad-archive", "bad-outer-signature", "missing-outer", "bad-inner-signature"):
            with self.subTest(fault=fault):
                self.release("darwin", fault=fault)
                self.install("gitee", "darwin", "0.12.0", prefix, "--verify", "gpg", success=False)
                self.assertEqual({p: p.read_bytes() for p in protected}, before)
                self.assertEqual((self.case / "program-invocations").read_text(), "")

    def test_gitee_explicit_macos_url_keeps_full_archive_path(self):
        name = self.release("darwin")
        packages = self.checkout / "target/packages-0.12.0"
        (packages / (name + ".parts")).unlink()
        url = PROVIDERS["gitee"][1] + "/v0.12.0/target/packages-0.12.0/" + name
        _, requests = self.install("gitee", "darwin", "0.12.0", self.case / "installed",
                                   "--url", url, "--verify", "gpg")
        self.assertIn(url, requests)
        self.assertFalse(any(".part" in request for request in requests))

    def test_sbcl_notice_replaces_ccl_candidate_notice_and_keeps_user_files(self):
        self.release("darwin")
        for provider in PROVIDERS:
            with self.subTest(provider=provider):
                prefix = self.case / provider
                self.install(provider, "darwin", "0.12.0", prefix, "--verify", "gpg")
                licenses = prefix / "share/taffish/share/licenses"
                (licenses / "SBCL-NOTICES.txt").unlink()
                (licenses / "CCL-NOTICES.txt").write_bytes((ROOT / "licenses/CCL-NOTICES.txt").read_bytes())
                marker = licenses / "local-note.txt"
                marker.write_text("user notice")
                self.install(provider, "darwin", "0.12.0", prefix, "--verify", "gpg")
                self.assert_installed_licenses(prefix, "darwin")
                self.assertFalse((licenses / "CCL-NOTICES.txt").exists())
                self.assertEqual(marker.read_text(), "user notice")

    def assert_installed_licenses(self, prefix, osname, acceptance="flag", terms=None):
        home = prefix / "share/taffish"
        licenses = home / "share/licenses"
        expected = {"TAFFISH-LICENSE.txt": ROOT / "LICENSE",
                    "HAN-LICENSE.txt": ROOT / "vendor/han/LICENSE",
                    RUNTIME_FILES[osname]: ROOT / "licenses" / RUNTIME_FILES[osname]}
        for name, source in expected.items():
            path = licenses / name
            self.assertFalse(path.is_symlink())
            self.assertEqual(path.read_bytes(), terms if terms is not None and name == RUNTIME_FILES[osname]
                             else source.read_bytes())
            self.assertEqual(path.stat().st_mode & 0o777, 0o644)
        receipt = (home / "install-receipt.toml").read_text()
        if osname == "linux":
            self.assertIn('runtime_license_file = "share/licenses/LISPWORKS-RUNTIME.txt"', receipt)
            self.assertIn(f'runtime_license_acceptance = "{acceptance}"', receipt)
            self.assertIn('runtime_license_sha256 = "' +
                          digest((licenses / RUNTIME_FILES[osname]).read_bytes()) + '"', receipt)
        else:
            self.assertNotIn("runtime_license_acceptance", receipt)

    def test_show_runtime_license_verifies_without_installing_or_running(self):
        prefix = self.case / "untouched"
        for provider in PROVIDERS:
            for osname in RUNTIME_FILES:
                with self.subTest(provider=provider, os=osname):
                    self.release(osname)
                    output, _ = self.install(provider, osname, "0.12.0", prefix,
                                             "--verify", "gpg", "--show-runtime-license", accept=False)
                    text = (ROOT / "licenses" / RUNTIME_FILES[osname]).read_text()
                    self.assertIn(text, output)
                    self.assertNotIn(INSTALL_NOTICE, output)
                    self.assertFalse(prefix.exists())
                    self.assertEqual((self.case / "program-invocations").read_text(), "")
                    self.release(osname, fault="bad-inner-signature")
                    output, _ = self.install(provider, osname, "0.12.0", prefix,
                                             "--verify", "gpg", "--show-runtime-license",
                                             accept=False, success=False)
                    self.assertNotIn(text, output)
                    self.assertFalse(prefix.exists())
                    self.assertEqual((self.case / "program-invocations").read_text(), "")
        self.release("linux")
        output, _ = self.install("github", "linux", "0.12.0", prefix, "--local", "--system",
                                 "--show-runtime-license", accept=False)
        self.assertIn((ROOT / "licenses/LISPWORKS-RUNTIME.txt").read_text(), output)
        self.assertFalse(prefix.exists())
        self.assertEqual((self.case / "program-invocations").read_text(), "")

    def test_linux_notice_without_confirmation(self):
        name = self.release("linux", "0.13.0")
        archive = self.mirror / "release/v0.13.0" / name
        for provider in PROVIDERS:
            prefix = self.case / provider
            for flag, terminal in ((False, None), (False, b"no\n"), (True, None)):
                with self.subTest(provider=provider, flag=flag, terminal=terminal):
                    output, _ = self.install(provider, "linux", "0.13.0", prefix, "--local", "--archive", str(archive),
                                             "--verify", "gpg", accept=flag, terminal=terminal)
                    self.assertEqual(output.count(INSTALL_NOTICE), 1)
                    self.assertLess(output.index(INSTALL_NOTICE), output.index("installed binaries:"))
                    self.assertIn("--show-runtime-license", output)
                    self.assertNotIn("Type yes to install", output)
                    self.assert_installed_licenses(prefix, "linux", "flag" if flag else "installation")

    def test_legacy_linux_requires_explicit_acceptance_before_installing_or_running(self):
        self.release("linux", extra_files={"licenses/LISPWORKS-RUNTIME.txt": LEGACY_TERMS})
        for provider in PROVIDERS:
            with self.subTest(provider=provider):
                prefix = self.case / provider
                output, _ = self.install(provider, "linux", "0.12.0", prefix,
                                         "--local", accept=False, success=False)
                self.assertIn("--accept-runtime-license", output)
                self.assertFalse(prefix.exists())
                self.assertEqual((self.case / "program-invocations").read_text(), "")
                self.install(provider, "linux", "0.12.0", prefix, "--local")
                self.assert_installed_licenses(prefix, "linux", terms=LEGACY_TERMS)
                home = prefix / "share/taffish"
                marker = home / "kept.txt"
                marker.write_text("kept user data")
                receipt = home / "install-receipt.toml"
                previous = receipt.read_bytes()
                self.install(provider, "linux", "0.12.0", prefix,
                             "--local", accept=False, success=False)
                self.assertEqual(receipt.read_bytes(), previous)
                self.assertEqual(marker.read_text(), "kept user data")
                self.assertEqual((self.case / "program-invocations").read_text(), "")
                self.install(provider, "linux", "0.12.0", prefix, "--local")
                self.assert_installed_licenses(prefix, "linux", terms=LEGACY_TERMS)
                self.assertIn('binary_action = "unchanged"', receipt.read_text())

    def test_linux_unknown_terms_do_not_imply_acceptance(self):
        self.release("linux", "0.13.0", extra_files={"licenses/LISPWORKS-RUNTIME.txt": b"Other terms\n"})
        prefix = self.case / "unknown"
        output, _ = self.install("github", "linux", "0.13.0", prefix, accept=False, success=False)
        self.assertNotIn(INSTALL_NOTICE, output)
        self.assertIn("--accept-runtime-license", output)
        self.assertFalse(prefix.exists())

    def test_incomplete_license_materials_fail_before_install(self):
        for osname in RUNTIME_FILES:
            for fault in ("missing-runtime", "empty-runtime", "wrong-runtime",
                          "missing-license", "empty-han-license"):
                with self.subTest(os=osname, fault=fault):
                    self.release(osname, fault=fault)
                    prefix = self.case / (osname + "-" + fault)
                    self.install("github", osname, "0.12.0", prefix, "--local", success=False)
                    self.assertFalse(prefix.exists())
                    self.assertEqual((self.case / "program-invocations").read_text(), "")

    def test_legacy_terminal_acceptance_requires_yes(self):
        self.release("linux", extra_files={"licenses/LISPWORKS-RUNTIME.txt": LEGACY_TERMS})
        for label, reply, accepted in (("no", b"no\n", False), ("short-y", b"y\n", False),
                                       ("eof", b"\x04", False), ("yes", b"yes\n", True)):
            with self.subTest(reply=label):
                prefix = self.case / label
                output, _ = self.install("github", "linux", "0.12.0", prefix, "--local",
                                         accept=False, terminal=reply, success=accepted)
                self.assertIn(LEGACY_TERMS.decode(), output)
                if accepted:
                    self.assert_installed_licenses(prefix, "linux", "terminal", LEGACY_TERMS)
                else:
                    self.assertFalse(prefix.exists())
                    self.assertEqual((self.case / "program-invocations").read_text(), "")

    def test_license_destination_symlinks_preserve_previous_install(self):
        self.release("linux")
        prefix = self.case / "installed"
        self.install("github", "linux", "0.12.0", prefix, "--local")
        home = prefix / "share/taffish"
        licenses = home / "share/licenses"
        receipt = home / "install-receipt.toml"
        before = receipt.read_bytes()
        outside = self.case / "outside"
        licenses.rename(outside)
        licenses.symlink_to(outside, target_is_directory=True)
        self.install("github", "linux", "0.12.0", prefix, "--local", success=False)
        self.assertEqual(receipt.read_bytes(), before)
        self.assertTrue(licenses.is_symlink())
        licenses.unlink()
        outside.rename(licenses)
        runtime = licenses / RUNTIME_FILES["linux"]
        contents = runtime.read_bytes()
        runtime.rename(outside)
        runtime.symlink_to(outside)
        self.install("github", "linux", "0.12.0", prefix, "--local", success=False)
        self.assertEqual(receipt.read_bytes(), before)
        self.assertEqual(outside.read_bytes(), contents)
        self.assertTrue(runtime.is_symlink())

    def test_receipt_failure_rolls_back_licenses_and_binaries(self):
        tools = self.case / "bin"
        tools.mkdir()
        mv = tools / "mv"
        mv.write_text('''#!/bin/sh
case "$1:$2" in
    */.install-receipt.*:*/install-receipt.toml)
        if [ -f "$RECEIPT_FAIL_ONCE" ]; then
            rm "$RECEIPT_FAIL_ONCE"
            exit 41
        fi
        ;;
esac
exec /bin/mv "$@"
''')
        mv.chmod(0o755)
        for changed in (False, True):
            with self.subTest(changed_binaries=changed):
                self.release("linux")
                prefix = self.case / ("changed" if changed else "same")
                self.install("github", "linux", "0.12.0", prefix, "--local")
                home = prefix / "share/taffish"
                licenses = home / "share/licenses"
                marker = licenses / "local-note.txt"
                marker.write_text("keep user file")
                protected = [home / "install-receipt.toml", *licenses.iterdir(),
                             *(prefix / "bin" / name for name in PROGRAMS)]
                before = {path: path.read_bytes() for path in protected}
                self.release("linux", runtime_suffix=b"\nTest-only updated terms\n",
                             binary_suffix=b"# updated fixture\n" if changed else b"")
                failure = self.case / "receipt-failure"
                failure.touch()
                self.install("github", "linux", "0.12.0", prefix, "--local", success=False)
                self.assertFalse(failure.exists(), "fault must reach receipt commit")
                self.assertEqual({path: path.read_bytes() for path in protected}, before)
                self.assertFalse(list((home / "share").glob(".licenses-install.*")))
                self.install("github", "linux", "0.12.0", prefix, "--local")
                self.assertEqual(marker.read_text(), "keep user file")
                runtime = licenses / RUNTIME_FILES["linux"]
                self.assertTrue(runtime.read_bytes().endswith(b"\nTest-only updated terms\n"))
                receipt = (home / "install-receipt.toml").read_text()
                self.assertIn(f'runtime_license_sha256 = "{digest(runtime.read_bytes())}"', receipt)

    def test_dry_run_selects_platform_without_download(self):
        prefix = self.case / "untouched"
        for tag in ("0.12.0", "0.12.9", "0.13.0", "v0.13.1", "0.14.0", "1.0.0"):
            version = tag.lstrip("v")
            for provider in PROVIDERS:
                output, requests = self.install(provider, "darwin", tag, prefix, "--dry-run")
                self.assertEqual("Skill (planned)" in output, version not in ("0.12.0", "0.12.9"), tag)
                self.assertIn(f"/target/packages-{version}/taffish-{version}-darwin-arm64.tar.xz", output)
                release_url = f"{GITHUB_RELEASE}/v{version}/taffish-{version}-darwin-arm64.tar.xz"
                if provider == "github":
                    self.assertIn(release_url, output)
                    self.assertIn("raw fallback", output)
                else:
                    self.assertNotIn(GITHUB_RELEASE, output)
                self.assertFalse(requests)
        self.assertFalse(prefix.exists())

    def test_named_local_archive_and_explicit_url(self):
        name = self.release("linux")
        local = self.checkout / "target" / "packages-0.12.0" / name
        url = PROVIDERS["github"][1] + "/v0.12.0/target/packages-0.12.0/" + name
        for flag, location in (("--archive", str(local)), ("--url", url)):
            prefix = self.case / flag[2:]
            _, requests = self.install("github", "linux", "0.12.0", prefix, flag, location)
            if flag == "--archive":
                self.assertFalse(requests)
            else:
                self.assertCountEqual(requests, [url, *(url.rsplit("/", 1)[0] + "/" + s for s in ARCHIVE_SIDECARS)])
            receipt = (prefix / "share/taffish/install-receipt.toml").read_text()
            self.assertIn('verification = "gpg"', receipt)
            self.assertIn(f'archive_sha256 = "{digest(local.read_bytes())}"', receipt)
        (local.parent / "ARCHIVE-SHA256SUMS").unlink()
        untouched = self.case / "absent"
        for flag, location in (("--archive", str(local)), ("--url", url)):
            output, _ = self.install("github", "linux", "0.12.0", untouched, flag, location,
                                     success=False)
            self.assertIn("archive checksum manifest is unavailable", output)
            self.assertFalse(untouched.exists())

    def test_local_discovery_and_install_scope(self):
        name = self.release("darwin")
        packages = self.checkout / "target" / "packages-0.12.0"
        for scope in ("--user", "--system"):
            output, requests = self.install("github", "darwin", "0.12.0", self.case / "dry",
                                            "--local", scope, "--dry-run")
            self.assertRegex(output, rf"scope\s*:\s*{scope[2:]}\b")
            self.assertIn(name, output)
            self.assertFalse(requests)
        self.assertFalse((self.case / "dry").exists())

        for provider in PROVIDERS:
            if provider == "gitee":
                # A portable kit beside the script takes priority over the checkout.
                for asset in packages.iterdir():
                    shutil.copy2(asset, self.install_dir / asset.name)
                (packages / name).write_bytes(b"damaged fallback")
            prefix = self.case / provider
            output, requests = self.install(provider, "darwin", "0.12.0", prefix, "--local", "--verify", "gpg")
            self.assertFalse(requests)
            self.assertIn("update=skipped", output)
            receipt = (prefix / "share/taffish/install-receipt.toml").read_text()
            self.assertIn('archive_verification = "gpg"', receipt)
            self.assertIn('verification = "gpg"', receipt)
            self.assertIn(f'archive_asset = "{name}"', receipt)

    def test_local_renamed_archive_keeps_both_verification_layers(self):
        name = self.release("linux")
        packages = self.checkout / "target" / "packages-0.12.0"
        relocated = self.case / "offline files"
        shutil.copytree(packages, relocated)
        renamed = relocated / "renamed payload"
        (relocated / name).rename(renamed)
        prefix = self.case / "installed"
        options = ("--local", "--archive", str(renamed), "--verify", "gpg")
        output, requests = self.install("gitee", "linux", "0.12.0", prefix, *options)
        self.assertFalse(requests)
        self.assertIn("update=skipped", output)
        receipt = prefix / "share/taffish/install-receipt.toml"
        self.assertIn('archive_verification = "gpg"', receipt.read_text())
        self.assertIn('verification = "gpg"', receipt.read_text())
        self.assertIn(f'archive_asset = "{name}"', receipt.read_text())
        self.assertIn(f'archive_sha256 = "{digest(renamed.read_bytes())}"', receipt.read_text())

        original_receipt = receipt.read_bytes()
        for fault in ("bad-archive", "bad-outer-signature", "bad-inner-signature", "missing-outer"):
            with self.subTest(fault=fault):
                self.release("linux", fault=fault)
                shutil.rmtree(relocated)
                shutil.copytree(packages, relocated)
                (relocated / name).rename(renamed)
                # A valid package in the normal location must not mask a bad explicit file.
                self.release("linux")
                _, requests = self.install("gitee", "linux", "0.12.0", prefix, *options, success=False)
                self.assertFalse(requests)
                self.assertEqual(receipt.read_bytes(), original_receipt)

    def test_local_missing_archive_and_remote_overrides(self):
        prefix = self.case / "untouched"
        output, requests = self.install("github", "linux", "0.12.0", prefix, "--local", success=False)
        self.assertIn("taffish-0.12.0-linux-amd64.tar.gz", output)
        self.assertIn("--archive", output)
        self.assertFalse(requests)
        self.release("linux")
        for remote_option in ("--url", "--raw-base-url", "--taf-url", "--share-url", "--release-key-url",
                              "--signature-url", "--checksum-url"):
            with self.subTest(remote_option=remote_option):
                _, requests = self.install("github", "linux", "0.12.0", prefix,
                                           "--local", remote_option, "https://example.invalid/file", success=False)
                self.assertFalse(requests)
        _, requests = self.install("github", "linux", "0.11.0", prefix, "--local", success=False)
        self.assertFalse(requests)
        self.assertFalse(prefix.exists())

    def test_integrity_failures_preserve_install(self):
        prefix = self.case / "previous-install"
        self.release("linux", "0.11.0")
        self.install("gitee", "linux", "0.11.0", prefix, "--verify", "gpg")
        protected = [prefix / "share/taffish/install-receipt.toml"] + [prefix / "bin" / n for n in PROGRAMS]
        before = [path.read_bytes() for path in protected]
        faults = {"missing-outer": "archive checksum manifest is unavailable",
                  "bad-archive": "SHA256 mismatch for taffish-0.12.0-linux-amd64.tar.gz",
                  "bad-outer-signature": "checksum manifest signature verification failed",
                  "missing-inner": "requires a checksum manifest",
                  "bad-binary": "SHA256 mismatch for taf-linux-amd64-0.12.0",
                  "bad-inner-signature": "checksum manifest signature verification failed"}
        for fault, expected in faults.items():
            self.release("linux", fault=fault)
            for verify in ("auto", "gpg"):
                with self.subTest(fault=fault, verify=verify):
                    output, _ = self.install("gitee", "linux", "0.12.0", prefix,
                                             "--verify", verify, success=False)
                    self.assertIn(expected, output)
                    self.assertEqual([path.read_bytes() for path in protected], before)


if __name__ == "__main__":
    unittest.main(verbosity=2)
