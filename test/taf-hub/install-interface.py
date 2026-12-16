#!/usr/bin/env python3
"""Install real local Git revisions against an offline, digest-checked catalog."""

import importlib
import json
import os
from pathlib import Path
import sys

sys.dont_write_bytecode = True
from repair import Fixture, fingerprint

catalog = importlib.import_module("interface-catalog")
APP = "contract-demo"
VERSION = "0.1.0-r1"
EXPECTED = {APP: (VERSION, "skip", "already-verified")}


class Installation(Fixture):
    def __init__(self, case, *, bundled=None):
        super().__init__("interface-" + case)
        self.repo = self.root / APP
        self.app = self.install_root(APP, VERSION)
        self.copies = self.app / "interfaces"
        self.cache = self.home / "interface-catalog"
        self.trace = self.logs / "git.trace"
        self.env["GIT_TRACE"] = str(self.trace)
        # Git is file-only in Fixture. Fail even a successful fallback after an
        # attempted network request, including requests that only emit a warning.
        self.trap = self.root / "network-attempts"
        guard = self.root / "offline-bin"
        guard.mkdir()
        self.env["PATH"] = str(guard) + os.pathsep + self.env["PATH"]
        self.env["NETWORK_ATTEMPTS"] = str(self.trap)
        for name in ("curl", "wget", "gh"):
            path = guard / name
            path.write_text('#!/bin/sh\necho "$0 $*" >> "$NETWORK_ATTEMPTS"\nexit 90\n')
            path.chmod(0o755)

        self.cli("new", APP, "--flow", "--version", "0.1.0", "--repo",
                 "https://github.com/taffish/" + APP, cwd=self.root)
        (self.repo / "src/main.taf").write_text(self.source_text(APP, VERSION))
        path = self.repo / "docs/interface.cwl"
        if bundled is None:
            path.unlink()  # A pre-interface release.
        else:
            path.write_bytes(bundled)
        self.git_command("init", "--quiet", cwd=self.repo)
        self.git_command("add", "--all", cwd=self.repo)
        self.git_command("commit", "--quiet", "-m", "App release", cwd=self.repo)
        self.git_command("tag", "v" + VERSION, cwd=self.repo)
        self.commit = self.git_command("rev-parse", "HEAD", cwd=self.repo).stdout.strip()
        self.index, _ = self.release(1)
        del self.index["interface_catalog"]
        self.save()

    def cli(self, *args, **kwargs):
        result = super().cli(*args, **kwargs)
        assert not self.trap.exists(), self.trap.read_text()
        return result

    def release(self, revision, *, fixture=catalog.CWL):
        doc = json.loads(fixture.read_bytes())
        doc["taffish:revision"] = revision
        self.raw = catalog.encode(doc)
        index, assets = catalog.release(revision, source_commit=self.commit, document=doc)
        record = index["packages"][APP]["versions"][VERSION]
        record.update(kind="flow", tag="v" + VERSION, license="Apache-2.0",
                      paths={"main": "src/main.taf", "help": "docs/help.md"})
        record["source"].update(local_path=str(self.repo), repository_url=self.repo.as_uri(),
                                ref="v" + VERSION)
        return index, assets

    def sync(self, revision=1, *, fixture=catalog.CWL):
        self.index, assets = self.release(revision, fixture=fixture)
        folder = self.root / ("offline-" + str(revision))
        self.cli("update", "--url", catalog.offline(folder, self.index, assets))
        catalog.active(self.home, revision, assets)
        folder.rename(folder.with_suffix(".unavailable"))

    def check(self, *, source="catalog", raw=None):
        if raw is None:
            raw = self.raw
        pointer = json.loads((self.copies / "current.json").read_bytes())
        assert pointer["schema"] == "taffish.installed-interface/v1", pointer
        directory = self.copies / "generations" / pointer["generation"]
        assert directory.resolve().parent == (self.copies / "generations").resolve()
        for path in (self.copies, self.copies / "current.json", directory.parent, directory,
                     directory / "interface.cwl", directory / "provenance.json"):
            assert not path.is_symlink(), path
        assert (directory / "interface.cwl").read_bytes() == raw
        provenance = (directory / "provenance.json").read_bytes()
        assert pointer["provenance_sha256"] == catalog.digest(provenance), pointer
        record = json.loads(provenance)
        assert record["source"] == source, record
        assert record["interface_sha256"] == catalog.digest(raw), record
        assert record["interface_bytes"] == len(raw), record
        document = json.loads(raw)
        assert record["description_revision"] == document["taffish:revision"], record
        assert record["profile"] == document["taffish:profile"], record
        assert (record["app"], record["version_id"], record["source_commit"]) == (APP, VERSION, self.commit)
        assert record["static_check"] == "ready", record
        if source == "catalog":
            origin = record["catalog"]
            assert origin["site"] == "local" and origin["approval"] == "approved", origin
            assert origin["generation"] == f"2026-12-10.{record['description_revision']}", origin
            assert origin["member"].endswith("/interface.cwl"), origin
        else:
            assert "catalog" not in record and record["snapshot_path"] == "docs/interface.cwl"
        return directory

    def protected(self):
        # A real rebuild or identical rewrite must be detectable, even when
        # the wrapper still works and all file digests happen to match.
        return {str(path): fingerprint(path) for path in (
            self.app / "source", self.app / "install.json", self.home / "bin",
            self.home / ".repair", self.home / "logs", self.system, self.sentinel)}

    def repair(self, *args):
        return self.cli("install", APP, VERSION, "--repair", *args)

    def batch(self, *, dry):
        result = self.repair_json("--all-installed", *(() if dry else ("--yes",)),
                                  dry=dry, expected=EXPECTED)
        return result["items"][0]["interface"]["status"]


def bundled():
    raw = catalog.CWL.read_bytes()  # Deliberately different from the catalog's newer revision.
    f = Installation("bundled", bundled=raw)
    f.sync(2)
    f.install(APP, VERSION)
    f.check(source="bundled", raw=raw)
    assert (f.app / "source/docs/interface.cwl").read_bytes() == raw
    before = f.state()
    f.repair()
    f.unchanged(before)
    # A present template or unsupported profile must never be supplemented.
    for kind in ("template", "unknown"):
        doc = json.loads(raw)
        if kind == "template":
            catalog.make_template(doc)
        else:
            doc["taffish:profile"] = "help-v2"
        source = catalog.encode(doc)
        other = Installation(kind, bundled=source)
        other.sync()
        other.install(APP, VERSION)
        assert not other.copies.exists()
        assert (other.app / "source/docs/interface.cwl").read_bytes() == source
    # A present but invalid document must not be silently replaced from the library.
    bad = Installation("invalid", bundled=b'{"bad":')
    bad.sync()
    bad.install(APP, VERSION)
    assert not bad.copies.exists()
    assert (bad.app / "source/docs/interface.cwl").read_bytes() == b'{"bad":'


def git_origin():
    f = Installation("ignored")
    f.sync()
    path = "docs/interface.cwl"
    (f.repo / ".git/info/exclude").write_text(path + "\n")
    doc = json.loads(f.raw)
    doc["taffish:revision"] = 901
    ignored = catalog.encode(doc)
    (f.repo / path).write_bytes(ignored)
    assert not f.git_command("status", "--porcelain", "--untracked-files=all", cwd=f.repo).stdout
    assert not f.git_command("ls-tree", f.commit, "--", path, cwd=f.repo).stdout
    f.install(APP, VERSION)
    f.check()  # The commit is a legacy release, not the ignored revision 901.
    assert (f.app / "source" / path).read_bytes() == ignored
    f.repo.rename(f.root / "original-unavailable")
    before = f.state()
    f.repair()
    f.unchanged(before)
    f.check()

    # Git status and an ordinary filtered hash agree with the commit, but a
    # checkout conversion changed bytes. An invalid original cannot fall back.
    raw = catalog.CWL.read_bytes()
    f = Installation("checkout-eol", bundled=raw)
    f.sync(2)
    (f.repo / ".git/info/attributes").write_text(path + " text\n")
    (f.repo / path).write_bytes(raw.replace(b"\n", b"\r\n"))
    f.git_command("add", "--", path, cwd=f.repo)
    assert not f.git_command("status", "--porcelain", "--untracked-files=all", cwd=f.repo).stdout
    blob = f.git_command("rev-parse", f.commit + ":" + path, cwd=f.repo).stdout
    assert blob != f.git_command("hash-object", "--no-filters", "--", path, cwd=f.repo).stdout
    f.install(APP, VERSION)
    assert not f.copies.exists()
    assert "[source]" in f.repair("--dry-run").stdout
    assert not f.copies.exists()


def damaged():
    f = Installation("damaged")
    f.sync(2)
    expected = f.raw
    f.install(APP, VERSION)
    old = f.check()
    pointer = json.loads((f.copies / "current.json").read_bytes())
    f.sync(1)
    assert "[downgrade]" in f.repair("--dry-run").stdout
    (old / "provenance.json").write_bytes(b"")
    before = f.state()
    for args in (("--dry-run",), ()):
        assert "[damaged]" in f.repair(*args).stdout
        f.unchanged(before)
    assert (old / "interface.cwl").read_bytes() == expected

    # Replacing the entire broken App must not reset the revision floor.
    f.manifest(APP, VERSION).unlink()
    assert "[damaged]" in f.repair().stdout
    f.verified(APP, VERSION)
    blocked = json.loads((f.copies / "blocked.json").read_bytes())
    assert blocked["provenance_sha256"] == pointer["provenance_sha256"]
    assert not (f.copies / "current.json").exists()
    before = f.state()
    assert "[damaged]" in f.repair().stdout
    f.unchanged(before)
    f.cli("update", "--url", str(f.root / "offline-2.unavailable/index.json"))
    protected = f.protected()
    f.repair()
    f.check(raw=expected)
    assert f.protected() == protected
    # Bad pointer diagnostics must refer to the installed metadata.
    (f.copies / "current.json").write_bytes(b"{")
    before = f.state()
    bad = f.repair("--dry-run").stdout
    assert "interfaces/current.json" in bad and "docs/interface.cwl" not in bad, bad
    f.unchanged(before)


def lost_pointer():
    f = Installation("lost-pointer")
    f.sync(2)
    f.install(APP, VERSION)
    generation = f.check()
    expected = f.raw
    (f.copies / "current.json").unlink()
    f.sync(1)
    before = f.state()
    for args in (("--dry-run",), ()):
        assert "[damaged]" in f.repair(*args).stdout
        f.unchanged(before)
    assert (generation / "interface.cwl").read_bytes() == expected
    f.manifest(APP, VERSION).unlink()
    assert "[damaged]" in f.repair().stdout
    f.verified(APP, VERSION)
    assert not (f.copies / "current.json").exists()
    f.cli("update", "--url", str(f.root / "offline-2.unavailable/index.json"))
    protected = f.protected()
    f.repair()
    f.check(raw=expected)
    assert f.protected() == protected
    # Pre-guard development installations cannot recover authority by
    # scanning loose generations, even when their contents look valid.
    (f.copies / "current.json").unlink()
    (f.copies / "blocked.json").unlink()
    before = f.state()
    assert "[damaged]" in f.repair().stdout
    f.unchanged(before)
    f.manifest(APP, VERSION).unlink()
    assert "[damaged]" in f.repair().stdout
    assert json.loads((f.copies / "blocked.json").read_bytes())["provenance_sha256"] is None
    assert "[damaged]" in f.repair().stdout


    # A directory at the pointer path is damage too. A true App rebuild must
    # preserve this uncertainty even if the malformed pointer cannot be read.
    f = Installation("pointer-directory")
    f.sync(2)
    f.install(APP, VERSION)
    f.sync(1)
    pointer = f.copies / "current.json"
    pointer.unlink()
    pointer.mkdir()
    f.manifest(APP, VERSION).unlink()
    f.repair()
    f.verified(APP, VERSION)
    assert not pointer.exists()
    assert json.loads((f.copies / "blocked.json").read_bytes())["provenance_sha256"] is None
    before = f.state()
    assert "[damaged]" in f.repair().stdout
    f.unchanged(before)


def worktree():
    for bundled_doc in (None, catalog.CWL.read_bytes()):
        f = Installation("linked-" + ("bundle" if bundled_doc else "catalog"), bundled=bundled_doc)
        primary = f.repo
        f.repo = f.root / "linked tree"
        f.git_command("worktree", "add", "--quiet", "--detach", str(f.repo), f.commit, cwd=primary)
        assert (f.repo / ".git").is_file()
        f.sync()
        f.install(APP, VERSION)
        source = "bundled" if bundled_doc else "catalog"
        wanted = bundled_doc or f.raw
        receipt = f.metadata(APP, VERSION)
        blob = f.git_command("hash-object", "docs/interface.cwl", cwd=f.repo).stdout.strip() if bundled_doc else None
        assert receipt["linked_worktree_interface_blob"] == blob, receipt
        active = f.check(source=source, raw=wanted)
        f.repo.rename(f.root / "unavailable")
        primary.rename(f.root / "unavailable-primary")
        # The copied .git file no longer resolves. Healthy repair and pair
        # recovery work offline on the installed evidence without following it.
        before = f.state()
        f.repair()
        f.unchanged(before)
        (active / "interface.cwl").unlink()
        protected = f.protected()
        f.repair()
        f.check(source=source, raw=wanted)
        assert f.protected() == protected
        # Older receipts with a gitfile have no such proof. Do not follow it.
        receipt.pop("linked_worktree_interface_blob")
        (f.app / "install.json").write_text(json.dumps(receipt))
        before = f.state()
        assert "[path]" in f.repair("--dry-run").stdout
        f.unchanged(before)


def special_files():
    f = Installation("special-file")
    path = f.repo / "docs/interface.cwl"
    os.mkfifo(path)
    for args in (("build",), ("install", "--from", str(f.repo))):
        out = f.cli(*args, cwd=f.repo, code=1)
        assert "regular file" in (out.stdout + out.stderr), out
        assert not (f.home / "bin" / ("taf-" + APP)).exists()
    path.unlink()
    # Han selects direct children. An external linked subtree is outside
    # that inventory, including any special files elsewhere in the subtree.
    outside = f.root / "external documents"
    outside.mkdir()
    os.mkfifo(outside / "stream")
    (f.repo / "docs/external").symlink_to(outside, target_is_directory=True)
    f.cli("build", cwd=f.repo)
    manifest, = (f.repo / "target").glob(".*/.taf-build.json")
    assert not (manifest.parent / "docs/external").exists()
    f.cli("install", "--from", str(f.repo))
    assert f.metadata(APP, VERSION)["origin_kind"] == "local-project"
    assert (f.app / "source/docs/help.md").is_file()
    assert not (f.app / "source/docs/external").exists()

    # Old cache members must be probed before JSON reading or hashing.
    wrapper = f.repo / "target" / manifest.parent.name[1:]
    for cached in (manifest, wrapper, manifest.parent / "docs/help.md"):
        cached.unlink()
        os.mkfifo(cached, 0o755)
        f.cli("build", cwd=f.repo)
        assert cached.is_file(), cached
        assert json.loads(manifest.read_bytes())["schema"] == "taffish.build/v1"


def fresh():
    f = Installation("catalog")
    f.sync()
    before = f.state()
    f.cli("install", APP, VERSION, "--dry-run")
    f.unchanged(before)
    cache = fingerprint(f.cache)
    f.install(APP, VERSION)
    f.check()
    assert not (f.app / "source/docs/interface.cwl").exists()
    assert not (f.manifest(APP, VERSION).parent / "docs/interface.cwl").exists()
    f.cli("uninstall", APP, VERSION)
    assert not f.app.exists() and fingerprint(f.cache) == cache
    # A local project with the exact same name and commit stays private.
    f.cli("install", "--from", str(f.repo))
    assert f.metadata(APP, VERSION)["origin_kind"] == "local-project"
    assert not f.copies.exists()


def repair():
    f = Installation("repair")
    f.install(APP, VERSION)
    assert not f.copies.exists()
    before = f.protected()
    f.sync()
    assert f.protected() == before and not f.copies.exists()
    f.trace.write_bytes(b"")
    f.repo.rename(f.root / "no-source")
    duplicate = f.cli("install", APP, VERSION, code=1)
    assert "already installed" in duplicate.stderr, duplicate
    assert not f.copies.exists() and f.protected() == before
    preview = f.state()
    f.repair("--dry-run")
    f.unchanged(preview)
    f.repair()
    f.check()
    assert f.protected() == before
    after = f.state()
    f.repair()
    f.unchanged(after)
    assert "git clone" not in f.trace.read_text(), f.trace.read_text()
    f.verified(APP, VERSION)
    old_receipts()


def old_receipts():
    f = Installation("old-receipts")
    index, assets = f.release(1)
    catalog.warning(f.cli("update", "--url", catalog.offline(f.root / "plain", index, {})))
    # The requested release is valid. Only a review for a different
    # version is invalid, so checking the chosen member alone would pass.
    mixed = catalog.release(2, "mixed-review", source_commit=f.commit)
    catalog.seed_receipt(f.cache, *mixed, validator=5)
    before = fingerprint(f.cache, directory_times=True)
    f.install(APP, VERSION)
    assert not f.copies.exists() and fingerprint(f.cache, directory_times=True) == before
    for version in (5, 6, 7):  # latest receipt lacks nested_bindings_checked
        catalog.seed_receipt(f.cache, *mixed, validator=version)
        before = f.state()
        assert f.batch(dry=True) == f.batch(dry=False) == "invalid"
        assert "[review]" in f.repair().stdout
        f.unchanged(before)
    # The old validator could certify even a bad standard digest in a
    # different member. A complete v6 receipt cannot bypass this check.
    wrong = catalog.release(3, "mixed-standard", source_commit=f.commit)
    catalog.seed_receipt(f.cache, *wrong, validator=6)
    before = f.state()
    assert f.batch(dry=True) == f.batch(dry=False) == "invalid"
    assert "[review]" in f.repair().stdout
    f.unchanged(before)
    # Rechecking an intact earlier catalog is read-only, even on adoption.
    catalog.seed_receipt(f.cache, index, assets, 6)
    before = fingerprint(f.cache, directory_times=True)
    assert f.batch(dry=True) == "would-adopt"
    f.repair()
    f.check()
    assert fingerprint(f.cache, directory_times=True) == before


def batch():
    f = Installation("batch")
    f.install(APP, VERSION)
    f.sync()
    before = f.state()
    assert f.batch(dry=True) == "would-adopt"
    f.unchanged(before)
    protected = f.protected()
    assert f.batch(dry=False) == "adopted"
    first = f.check()
    saved = fingerprint(f.copies, directory_times=True)
    f.sync(2)
    assert fingerprint(f.copies, directory_times=True) == saved
    assert f.batch(dry=False) == "adopted"
    assert first != f.check()
    assert f.protected() == protected
    after = f.state()
    assert f.batch(dry=False) == "current"
    f.unchanged(after)
    # A damaged *adopted* file can be restored from trusted bytes without
    # altering the pinned source, wrappers or repair transaction directory.
    damaged = f.check()
    (damaged / "interface.cwl").write_bytes(b"not the adopted bytes")
    f.repair()
    assert damaged != f.check() and f.protected() == protected
    # A valid historical catalog can become current again. It cannot undo
    # the installed upgrade from revision 1 to revision 2.
    f.cli("update", "--url", str(f.root / "offline-1.unavailable/index.json"))
    before = f.state()
    assert "[downgrade]" in f.repair().stdout
    f.unchanged(before)
    f.check()


def guards():
    f = Installation("guards")
    f.sync()
    # Same package and version, but different real commit than the cached anchor.
    f.git_command("commit", "--quiet", "--allow-empty", "-m", "Different commit", cwd=f.repo)
    current = f.git_command("rev-parse", "HEAD", cwd=f.repo).stdout.strip()
    assert current != f.commit
    f.record(APP, VERSION)["source"]["commit"] = current
    # A trusted local Index with a changed commit and an unavailable new
    # catalog lets us exercise exact matching against the retained ZIP.
    f.cli("update", "--url", catalog.offline(f.root / "moved-source", f.index, {}))
    f.install(APP, VERSION)
    assert not f.copies.exists()
    assert "No exact interface in local catalog" in f.repair().stdout
    assert not f.copies.exists()
    assert f.batch(dry=True) in ("unavailable", "invalid")
    f.cli("uninstall", APP, VERSION)
    f.git_command("checkout", "--quiet", "--detach", f.commit, cwd=f.repo)
    # Restore the validated Index together with its origin receipt.
    f.cli("update", "--url", str(f.root / "offline-1.unavailable/index.json"))
    f.record(APP, VERSION)["source"]["commit"] = f.commit
    archive, = (f.cache / "objects").glob("*.zip")
    original = archive.read_bytes()
    archive.write_bytes(original[:-1] + bytes([original[-1] ^ 1]))
    f.install(APP, VERSION)
    assert not f.copies.exists()
    archive.write_bytes(original)
    assert f.batch(dry=True) == "would-adopt"
    f.copies.symlink_to(f.sentinel, target_is_directory=True)
    protected = f.protected()
    f.repair()
    assert f.copies.is_symlink() and f.protected() == protected


def scope():
    f = Installation("scope")
    f.sync()
    # Only the user home has the matching catalog. Give the system home the
    # same Index, but no snapshot. All paths stay under the temporary root.
    catalog.write(f.system / "index/current.json", f.index_path.read_bytes())
    f.cli("install", "--system", APP, VERSION)
    app = f.system / "apps" / APP / VERSION
    copies = app / "interfaces"
    assert app.is_dir() and not copies.exists()
    paths = (app / "source", app / "install.json", f.root / "system-bin", f.home)
    before = [fingerprint(path) for path in paths]
    index, assets = f.release(1)
    folder = f.root / "system-source"
    f.cli("update", "--system", "--url", catalog.offline(folder, index, assets))
    catalog.active(f.system, 1, assets)
    folder.rename(folder.with_suffix(".unavailable"))
    f.cli("install", "--system", APP, VERSION, "--repair")
    assert [fingerprint(path) for path in paths] == before
    pointer = json.loads((copies / "current.json").read_bytes())
    directory = copies / "generations" / pointer["generation"]
    assert (directory / "interface.cwl").read_bytes() == f.raw
    for path in (copies, directory.parent, directory):
        assert path.stat().st_mode & 0o777 == 0o755, path
    for path in (copies / "current.json", directory / "interface.cwl", directory / "provenance.json"):
        assert path.stat().st_mode & 0o777 == 0o644, path


def linked_bin():
    from repair import ALPHA, OLD, LATEST, write_json

    f = Fixture("linked-user-bin")
    f.add(ALPHA, (OLD, LATEST))
    linked = f.home / "bin"
    directory = f.home / "local commands"
    directory.mkdir()
    linked.symlink_to(directory.name, target_is_directory=True)
    other = directory / "other-tool"
    other.write_bytes(b"local tool")
    f.cli("install", ALPHA, OLD, "--dry-run")
    assert not f.install_root(ALPHA, OLD).exists()
    previous = os.environ.get("TAFFISH_TEST_V012_BIN")
    if previous:
        compiler = f.env["TAFFISH"]
        f.env["TAFFISH"] = str(Path(previous) / "taffish")
        f.command([Path(previous) / "taf", "install", ALPHA, OLD])
        f.env["TAFFISH"] = compiler
    else:
        # 0.12.0 used home/bin in all launcher paths in its receipt.
        f.cli("install", ALPHA, OLD)
        receipt = f.metadata(ALPHA, OLD)
        for key in ("bin_dir", "launcher_file", "command_launcher_file"):
            receipt[key] = receipt[key].replace(str(directory), str(linked))
        write_json(f.metadata_path(ALPHA, OLD), receipt)
    old_receipt = f.metadata_path(ALPHA, OLD).read_bytes()
    assert Path(f.metadata(ALPHA, OLD)["bin_dir"]) == linked
    f.cli("upgrade", ALPHA, "--yes")
    assert Path(f.metadata(ALPHA, LATEST)["bin_dir"]) == directory
    alias = directory / ("taf-" + ALPHA)
    assert LATEST in f.command([alias]).stdout
    f.plan(expected={ALPHA: (LATEST, "skip", "already-verified")})
    launcher = directory / (alias.name + "-v" + LATEST)
    original = launcher.read_bytes()
    launcher.write_bytes(b"locally maintained command")
    f.cli("uninstall", ALPHA, LATEST, "--dry-run", code=1)
    f.cli("uninstall", ALPHA, LATEST, code=1)
    assert launcher.read_bytes() == b"locally maintained command" and f.install_root(ALPHA, LATEST).exists()
    launcher.write_bytes(original)
    f.cli("uninstall", ALPHA, LATEST)
    assert OLD in f.command([alias]).stdout and old_receipt == f.metadata_path(ALPHA, OLD).read_bytes()
    f.cli("uninstall", ALPHA, OLD, "--dry-run")
    f.cli("uninstall", ALPHA, OLD)
    assert linked.is_symlink() and list(directory.iterdir()) == [other] and other.read_bytes() == b"local tool"
    for wrong in (f.root / "elsewhere", f.home / "apps", f.home / "missing"):
        linked.unlink()
        if wrong != f.home / "missing":
            wrong.mkdir(exist_ok=True)
        linked.symlink_to(wrong, target_is_directory=True)
        f.cli("install", ALPHA, OLD, "--dry-run", code=1)
        f.cli("install", ALPHA, OLD, code=1)
        assert not f.install_root(ALPHA, OLD).exists() and not (wrong / alias.name).exists()


def rebuild():
    f = Installation("rebuild")
    f.sync()
    f.install(APP, VERSION)
    f.check()
    f.cache.rename(f.root / "catalog-unavailable")
    f.manifest(APP, VERSION).unlink()
    f.trace.write_bytes(b"")
    f.repair()
    assert "git clone" in f.trace.read_text(), "rebuild did not use the fixed source"
    f.verified(APP, VERSION)
    f.check()
    assert not f.cache.exists()
    unsupported_rebuild()


def unsupported_rebuild():
    # Model an intact, previously adopted pair without requiring an obsolete
    # checker to create it. Keep both digests consistent with the old bytes.
    f = Installation("unsupported-rebuild")
    f.sync()
    f.install(APP, VERSION)
    generation = f.check()
    pointer = f.copies / "current.json"
    guard = f.copies / "blocked.json"
    text = json.loads(f.raw)
    text["taffish:profile"] = "help-v2"
    raw = catalog.encode(text)
    (generation / "interface.cwl").write_bytes(raw)
    provenance = generation / "provenance.json"
    record = json.loads(provenance.read_bytes())
    record.update(profile=text["taffish:profile"], interface_bytes=len(raw),
                  interface_sha256=catalog.digest(raw))
    receipt = catalog.encode(record)
    provenance.write_bytes(receipt)
    pin = catalog.digest(receipt)
    for path in (pointer, guard):
        path.write_bytes(catalog.encode(dict(json.loads(path.read_bytes()), provenance_sha256=pin)))
    saved = f.root / "catalog-unavailable"
    f.cache.rename(saved)
    before = f.state()
    for dry in (True, False):
        assert f.batch(dry=dry) == "invalid"
        args = ("--dry-run",) if dry else ()
        answer = f.repair(*args).stdout
        assert "[unsupported]" in answer and "help-v1" in answer, answer
        f.unchanged(before)
    # Both the first and subsequent rebuilds carry the same revision
    # evidence, without a live pointer or any unsupported CWL.
    for _ in range(2):
        f.manifest(APP, VERSION).unlink()
        assert "[unsupported]" in f.repair().stdout
        f.verified(APP, VERSION)
        assert not pointer.exists() and not list(f.copies.rglob("interface.cwl"))
        marker = json.loads(guard.read_bytes())
        assert marker["provenance_sha256"] == pin
        assert marker["unsupported_provenance"].encode() == receipt
    saved.rename(f.cache)
    before = f.state()
    assert "[revision-conflict]" in f.repair().stdout
    f.unchanged(before)
    f.sync(2)
    valid = guard.read_bytes()
    marker["unsupported_provenance"] += " "
    guard.write_bytes(catalog.encode(marker))
    before = f.state()
    assert "[damaged]" in f.repair().stdout
    f.unchanged(before)
    guard.write_bytes(valid)
    f.repair()
    f.check()


if __name__ == "__main__":
    case = sys.argv[1]
    {"linked-bin": linked_bin, "bundled": bundled, "git-origin": git_origin, "damaged": damaged,
     "catalog": fresh, "repair": repair, "batch": batch,
     "guards": guards, "scope": scope, "rebuild": rebuild,
     "lost-pointer": lost_pointer, "worktree": worktree, "special-files": special_files}[case]()
    print("install-interface", case, "passed with local Git and no network")
