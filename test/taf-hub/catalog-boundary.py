"""Cross-module boundaries. All network responses are deterministic fixtures."""
import importlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

sys.dont_write_bytecode = True
install = importlib.import_module("install-interface")
catalog = install.catalog


def origins():
    catalog.prepare("boundaries")
    index, files = catalog.release(1)
    raw = catalog.encode(index) + b" \n"
    local = Path(catalog.offline(catalog.ROOT / "mirror", index, files))
    local.write_bytes(raw)
    catalog.call("update", "--url", str(local))
    home = catalog.USER
    catalog.check_source(home, raw, "local", local)
    before = catalog.active(home, 1, files)
    marker = home / "index/catalog-source.json"
    marker.write_bytes(catalog.encode(dict(schema="taffish.catalog-source/v1", trust="local",
                                           index_sha256=catalog.digest(raw))))
    for url, site in ((catalog.GH_INDEX, "github"), (catalog.GE_INDEX, "gitee")):
        catalog.serve({url: raw})
        catalog.call("update", "--url", url)
        assert catalog.requests() == [url]
        catalog.check_source(home, raw, site)
        assert catalog.active(home, 1, files) == before
    # Same bytes from a custom source never confer official download rights.
    custom = "https://example.invalid/index.json?token=private"
    catalog.serve({custom: raw})
    catalog.warning(catalog.call("update", "--url", custom))
    catalog.check_source(home, raw, "unsupported")
    assert catalog.requests() == [custom]
    catalog.call("update", "--url", str(local))
    catalog.check_source(home, raw, "local", local)
    assert catalog.active(home, 1, files) == before


def roots():
    catalog.prepare("roots")
    home = catalog.USER
    home.mkdir()
    alias = catalog.ROOT / "user home link"
    alias.symlink_to(home, target_is_directory=True)
    index, files = catalog.release(1)
    src = catalog.offline(catalog.ROOT / "mirror", index, files)
    catalog.call("update", "--url", src, TAFFISH_USER_HOME=str(alias))
    catalog.check_source(home, index, "local", src)
    catalog.active(home, 1, files)
    parent = catalog.ROOT / "folder link"
    os_home = catalog.ROOT / "os-home"
    os_home.mkdir()
    parent.symlink_to(os_home, target_is_directory=True)
    physical = os_home / "参数 home"
    options = {"TAFFISH_USER_HOME": str(parent / physical.name)}
    old = catalog.ROOT / "legacy.json"
    old.write_bytes(catalog.encode({"schema_version": "taffish.index/v1", "packages": {}, "commands": {}}))
    catalog.call("update", "--url", str(old), **options)
    catalog.check_source(physical, old.read_bytes(), "local", old)
    assert not list((physical / "index").glob("taf-update-*"))
    sentinel = catalog.ROOT / "keep"
    sentinel.write_bytes(b"keep this data")
    for field in ("current.json", "catalog-source.json"):
        guarded = physical / "index" / field
        original = guarded.read_bytes()
        guarded.unlink()
        guarded.symlink_to(sentinel)
        catalog.call("update", "--url", src, code=1, **options)
        assert guarded.is_symlink() and sentinel.read_bytes() == b"keep this data"
        guarded.unlink()
        guarded.write_bytes(original)
    assert not catalog.requests()


def sizes():
    catalog.prepare("sizes")
    index, files = catalog.release(1)
    source = index["interface_source"]
    manifest = source["commit"] + "/catalog.json"
    # The manifest can exceed the old 64 KiB pointer limit.
    files[manifest] = files[manifest].ljust(70001)
    source["manifest"] = catalog.metadata(files[manifest], "catalog.json")
    folder = catalog.ROOT / "mirror"
    catalog.call("update", "--url", catalog.offline(folder, index, files))
    first = catalog.active(catalog.USER, 1, files)
    # Too large to fetch. No request may be attempted even if the URL is valid.
    bad, _ = catalog.release(2)
    bad["interface_source"]["manifest"]["bytes"] = 16 * 1024 * 1024 + 1
    catalog.serve({catalog.GH_INDEX: catalog.encode(bad)})
    catalog.warning(catalog.call("update"))
    assert catalog.requests() == [catalog.GH_INDEX]
    # Declared length, actual length and digest must agree independently.
    good, assets = catalog.release(3)
    manifest = catalog.manifest_url(catalog.GH_INDEX, good)
    original = catalog.routes(catalog.GH_INDEX, good, assets)[manifest]
    marker = catalog.USER / "interface-catalog/manifests" / (catalog.digest(original) + ".rejected")
    for data in (original + b" ", original[:-1], b"x" * len(original)):
        catalog.serve({catalog.GH_INDEX: catalog.encode(good), manifest: data})
        catalog.warning(catalog.call("update"))
        assert catalog.requests() == [catalog.GH_INDEX, manifest]
        catalog.check_source(catalog.USER, good, "github")
        assert marker.is_file(), "contradictory bytes must block Index-only adoption"
        marker.unlink()
        assert catalog.active(catalog.USER, 1, files) == first
    # No archive may be fetched to diagnose an oversized member.
    large = catalog.release(4, "oversize")
    catalog.serve(catalog.routes(catalog.GH_INDEX, *large))
    catalog.warning(catalog.call("update"))
    assert catalog.requests() == [catalog.GH_INDEX, catalog.manifest_url(catalog.GH_INDEX, large[0])]
    # A publisher may have no catalog entries in this commit.
    empty = catalog.encode(dict(schema_version=2, profile="help-v1", entries=[]))
    index, _ = catalog.release(5)
    index["packages"].clear()
    index["interface_source"]["manifest"] = catalog.metadata(empty, "catalog.json")
    url = catalog.manifest_url(catalog.GH_INDEX, index)
    catalog.serve({catalog.GH_INDEX: catalog.encode(index), url: empty})
    result = catalog.mcp_index("updated")
    assert result["apps"] == result["versions"] == 0 and catalog.requests() == [catalog.GH_INDEX, url]


def selected_roots():
    catalog.prepare("selected-roots")
    tmp = catalog.ROOT / "physical tmp"
    tmp.mkdir()
    link = catalog.ROOT / "selected tmp"
    link.symlink_to(tmp, target_is_directory=True)
    legacy = {"schema_version": "taffish.index/v1", "packages": {}, "commands": {}}
    catalog.serve({catalog.GH_INDEX: catalog.encode(legacy)})
    catalog.call("update", "--url", catalog.GH_INDEX, TMPDIR=str(link))
    assert catalog.requests() == [catalog.GH_INDEX]
    assert not list(tmp.iterdir())
    for bad in ("missing", "regular"):
        link.unlink()
        if bad == "regular":
            (catalog.ROOT / bad).write_text("keep")
        link.symlink_to(catalog.ROOT / bad)
        catalog.call("update", "--url", catalog.GH_INDEX, TMPDIR=str(link), code=1)
        assert not catalog.requests()

    index, assets = catalog.release(1)
    mirror = catalog.ROOT / "physical mirror"
    catalog.offline(mirror, index, assets)
    mirror_link = catalog.ROOT / "selected mirror"
    mirror_link.symlink_to(mirror, target_is_directory=True)
    source = str(mirror_link / "index.json")
    catalog.call("update", "--url", source)
    original = catalog.active(catalog.USER, 1, assets)
    # Trust the selected mirror root only. A catalog child cannot redirect reads.
    doc = json.loads(catalog.CWL.read_bytes())
    doc["taffish:revision"] = 2
    catalog.offline(mirror, *catalog.release(2, document=doc))
    managed = mirror / "interface-catalog"
    saved = catalog.ROOT / "another directory"
    managed.rename(saved)
    managed.symlink_to(saved, target_is_directory=True)
    catalog.warning(catalog.call("update", "--url", source))
    assert catalog.active(catalog.USER, 1, assets) == original


def installed_roots():
    def check_readers(f, revision):
        view = json.loads(f.cli("which", install.APP, install.VERSION, "--json").stdout)["interface"]
        assert view["status"] == "ready" and view["revision"] == revision, view
        doctor = json.loads(f.cli("doctor", "hub", install.APP, "--json").stdout)
        inspection, = (row["inspection"] for row in doctor["diagnostics"] if row["id"] == "hub_installation")
        assert inspection["interface"] == view
        item, = json.loads(f.cli("outdated", "--json").stdout)["interfaces"]
        assert item["active"] == view and item["status"] == "current" and item["cached"] is True, item

    f = install.Installation("roots")
    alias = f.root / "user home link"
    alias.symlink_to(f.home, target_is_directory=True)
    f.env["TAFFISH_USER_HOME"] = str(alias)
    f.sync()
    f.install(install.APP, install.VERSION)
    f.check()
    check_readers(f, 1)
    f.sync(2)
    before = f.protected()
    f.repair("--dry-run")
    f.repair()
    f.check()
    assert before == f.protected()
    check_readers(f, 2)

    # Only the selected home can be a link. Keep rejecting managed children.
    saved = f.root / "moved interfaces"
    f.copies.rename(saved)
    f.copies.symlink_to(saved, target_is_directory=True)
    view = json.loads(f.cli("which", install.APP, install.VERSION, "--json").stdout)["interface"]
    assert view["status"] == "invalid" and view["reason"] == "path", view
    f.cli("doctor", "hub", install.APP, "--json", code=1)

    locale = os.environ["TAFFISH_TEST_UTF8_LOCALE"]
    physical = f.root / "os-home" / "参数 home"
    private = install.Installation("unicode", bundled=catalog.CWL.read_bytes())
    private.env.update(LANG=locale, LC_ALL=locale)
    private.env["TAFFISH_USER_HOME"] = str(physical)
    private.cli("install", "--from", str(private.repo))
    for name in ("taf-contract-demo", "taf-contract-demo-v" + install.VERSION):
        launcher = physical / "bin" / name
        assert os.access(launcher, os.X_OK) and str(physical) in launcher.read_text(encoding="utf-8")
        private.command([launcher, "--help"])
    assert (physical / "apps" / install.APP / install.VERSION / "interfaces/current.json").is_file()


    f = install.Installation("default-home")
    del f.env["TAFFISH_USER_HOME"]
    default = Path(f.env["HOME"]) / ".local/share/taffish"
    default.parent.mkdir(parents=True)
    default.symlink_to(f.home, target_is_directory=True)
    f.sync()
    f.install(install.APP, install.VERSION)
    f.sync(2)
    before = f.protected()
    f.repair("--dry-run")
    f.repair()
    f.check()
    assert before == f.protected()

def mock_sites(f, name):
    catalog.prepare(name)
    f.env["CATALOG_TEST"] = str(catalog.ROOT)
    f.env["PATH"] = str(catalog.ROOT / "bin") + os.pathsep + f.env["PATH"]


def official_release(f, site, revision, *, number=None, mutation=None, missing=False):
    f.index, f.assets = f.release(revision, number=number, mutation=mutation)
    routes = catalog.routes(site, f.index, f.assets)
    archive, = (url for url in routes if url.endswith(".zip"))
    catalog.serve({site: routes[site]} if missing else routes)
    response = f.cli("update", "--url", site)
    if missing:
        catalog.warning(response)
    else:
        catalog.active(f.home, number or revision, f.assets)
    assert catalog.requests() == [site, catalog.manifest_url(site, f.index)]
    return archive


def installed_origins():
    f = install.Installation("origins")
    f.sync(99)
    old = {p: p.read_bytes() for p in (f.cache / "manifests").glob("*.json")}
    mock_sites(f, "public")
    args = ("install", install.APP, install.VERSION)
    archive = official_release(f, catalog.GH_INDEX, 2, missing=True)
    assert old and all(path.read_bytes() == raw for path, raw in old.items())
    before = f.state()
    f.cli(*args, "--dry-run")
    f.unchanged(before)
    assert catalog.requests() == []
    f.install(install.APP, install.VERSION)
    assert catalog.requests() == [archive] and not f.copies.exists() and not f.archive().exists()
    protected = f.protected()
    f.repair("--dry-run")
    assert f.batch(dry=True) == "would-adopt"
    assert catalog.requests() == []
    for error in ("limit", "offline"):
        f.env["CATALOG_ERROR"] = error
        f.repair()
        assert catalog.requests() == [archive] * 3
        assert not f.copies.exists() and not f.archive().exists() and protected == f.protected()
    del f.env["CATALOG_ERROR"]
    # With the manifest still missing the pinned Index is sufficient for
    # an exact download, and provenance must distinguish that from verification.
    catalog.serve(catalog.routes(catalog.GH_INDEX, f.index, f.assets))
    f.repair()
    assert catalog.requests() == [archive] and protected == f.protected()
    f.check(site="github", status="declared")
    # A different revision uses the selected site exclusively. Neither
    # site is ever probed by a preview or by a duplicate install.
    for site, label, revision in ((catalog.GE_INDEX, "gitee", 3), (catalog.GH_INDEX, "github", 4)):
        archive = official_release(f, site, revision)
        before = f.state()
        f.cli(*args, "--force", "--dry-run")
        f.repair("--dry-run")
        assert f.batch(dry=True) == "would-adopt"
        f.unchanged(before)
        f.cli(*args, code=1)
        assert catalog.requests() == [] and not f.archive().exists()
        if label == "gitee":
            f.cli(*args, "--force")
        else:
            f.cli("uninstall", install.APP, install.VERSION)
            f.install(install.APP, install.VERSION)
        assert catalog.requests() == [archive]
        assert f.archive().read_bytes() == catalog.routes(site, f.index, f.assets)[archive]
        f.check(site=label)
        catalog.unavailable(archive)
        before = f.state()
        f.repair()
        f.unchanged(before)
        f.cli(*args, "--force")
        f.check(site=label)
        assert catalog.requests() == []
    # The download cache is disposable. Both recreation paths can retain
    # the existing generation, even if the recommended revision goes back.
    expected = f.raw
    f.archive().unlink()
    for older in (False, True):
        if older:
            official_release(f, catalog.GE_INDEX, 1, number=6)
        for rebuild in (False, True):
            if rebuild:
                f.manifest(install.APP, install.VERSION).unlink()
                outcome = f.repair()
            else:
                outcome = f.cli(*args, "--force")
            assert catalog.requests() == [] and not f.archive().exists()
            assert "[not-prepared]" not in outcome.stdout
            assert ("[downgrade]" in outcome.stdout) == older, outcome.stdout
            f.check(site="github", raw=expected)
    # Official mirrors share the revision pin even after the download cache
    # and the installed copy disappear. A new review changes the ZIP alone.
    f.cli("uninstall", install.APP, install.VERSION)
    f.cache.rename(f.root / "cold")
    official_release(f, catalog.GE_INDEX, 4, number=5, mutation="review-content")
    f.install(install.APP, install.VERSION)
    assert catalog.requests() == [] and not f.archive().exists() and not f.copies.exists()


def installed_race():
    paused_repair("index-identity", change_release=True)
    paused_repair("catalog-source", change_release=False)
    paused_repair("manifest", change_release=False)


def paused_repair(reason, *, change_release):
    # Pause a cold repair after selection. A concurrent update must finish
    # before the transfer resumes, and the stale ZIP must never be published.
    f = install.Installation("race-" + reason)
    f.install(install.APP, install.VERSION)
    protected = f.protected()
    mock_sites(f, "repair-race-" + reason)
    late_manifest = reason == "manifest"
    url = official_release(f, catalog.GH_INDEX, 1, missing=late_manifest)
    old = f.archive()
    proc = subprocess.Popen([f.taf, "install", install.APP, install.VERSION, "--repair"],
                            cwd=f.root, env=dict(f.env, PAUSE_URL=url), text=True,
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    try:
        limit = time.monotonic() + 40
        while not (catalog.ROOT / "waiting").exists():
            assert proc.poll() is None and time.monotonic() < limit, "ZIP request never paused"
            time.sleep(0.03)
        assert catalog.requests() == [url]
        if late_manifest:
            # Same Index and origin. The manifest was unavailable at selection,
            # but a refresh now has positive evidence of a digest conflict.
            routes = catalog.routes(catalog.GH_INDEX, f.index, f.assets)
            manifest = catalog.manifest_url(catalog.GH_INDEX, f.index)
            catalog.serve({**routes, manifest: b"{}"})
            catalog.warning(f.cli("update", "--url", catalog.GH_INDEX))
            assert catalog.requests() == [catalog.GH_INDEX, manifest]
            assert list((f.cache / "manifests").glob("*.rejected"))
        elif change_release:
            latest = official_release(f, catalog.GE_INDEX, 2)
        else:
            # The Index bytes still match. Authorization to fetch from
            # GitHub expires when the selected source becomes Gitee.
            routes = catalog.routes(catalog.GE_INDEX, f.index, f.assets)
            latest, = (key for key in routes if key.endswith(".zip"))
            catalog.serve(routes)
            f.cli("update", "--url", catalog.GE_INDEX)
            assert catalog.requests() == [catalog.GE_INDEX]
            catalog.check_source(f.home, f.index, "gitee")
        assert not f.copies.exists() and not old.exists()
    finally:
        (catalog.ROOT / "release").touch()
        out, err = proc.communicate(timeout=60)
    assert proc.returncode == 0 and f"[{reason}]" in out, (proc.returncode, out, err)
    assert not f.copies.exists() and not old.exists() and catalog.requests() == []
    assert not list((f.home / "interface-history").glob("*.json"))
    assert f.protected() == protected and not f.trap.exists()
    if late_manifest:
        latest = official_release(f, catalog.GH_INDEX, 1)
    f.repair()
    f.check(site="github" if late_manifest else "gitee")
    assert f.protected() == protected and catalog.requests() == [latest]


def upgrade_paths():
    from repair import Fixture, ALPHA, OLD, LATEST, write_json

    for upgrade in (False, True):
        f = Fixture("upgrade-paths-" + str(upgrade))
        f.add(ALPHA, (OLD, LATEST))
        alias = f.root / "home alias"
        alias.symlink_to(f.home, target_is_directory=True)
        f.env["TAFFISH_USER_HOME"] = str(alias)
        entries = f.env["PATH"].split(os.pathsep)
        entries[0] = str(alias / "bin")
        f.env["PATH"] = os.pathsep.join(entries)
        first, second = (OLD, LATEST) if upgrade else (LATEST, OLD)
        old_bin = os.environ.get("TAFFISH_TEST_V012_BIN")
        if old_bin:
            current, compiler = f.taf, f.env["TAFFISH"]
            f.taf = str(Path(old_bin) / "taf")
            f.env["TAFFISH"] = str(Path(old_bin) / "taffish")
            assert "0.12.0" in f.cli("--version").stdout
            f.cli("install", ALPHA, first)
            f.taf, f.env["TAFFISH"] = current, compiler
        else:
            # Recreate the absolute paths written by 0.12.0, including the
            # embedded paths in both launchers. CI need not fetch a prior release.
            f.cli("install", ALPHA, first)
            data = f.metadata(ALPHA, first)
            for field, value in data.items():
                if isinstance(value, str) and value.startswith(str(f.home) + "/"):
                    data[field] = str(alias) + value[len(str(f.home)):]
            write_json(f.metadata_path(ALPHA, first), data)
            for path in (data["launcher_file"], data["command_launcher_file"]):
                wrapper = Path(path)
                wrapper.write_text(wrapper.read_text().replace(str(f.home), str(alias)))
        assert Path(f.metadata(ALPHA, first)["bin_dir"]) == alias / "bin"
        receipt = f.metadata_path(ALPHA, first).read_bytes()
        command = "taf-" + ALPHA

        def check_default(identity):
            path = shutil.which(command, path=f.env["PATH"])
            assert path and Path(path).samefile(f.home / "bin" / command)
            output = f.command([path]).stdout
            assert ALPHA + " " + identity in output, output

        check_default(first)
        if upgrade:
            f.cli("upgrade", ALPHA, "--yes")
        else:
            result = f.cli("install", ALPHA, second)
            assert "export PATH=" not in result.stdout, result
        assert f.metadata_path(ALPHA, first).read_bytes() == receipt
        check_default(LATEST)
        assert (f.home / "bin" / (command + "-v" + second)).is_file()
        f.cli("uninstall", ALPHA, second)
        check_default(first)
        assert f.metadata_path(ALPHA, first).read_bytes() == receipt
        assert not (f.home / "bin" / (command + "-v" + second)).exists()


if __name__ == "__main__":
    {"origins": origins, "roots": roots, "sizes": sizes,
     "installed-origins": installed_origins, "installed-roots": installed_roots, "installed-race": installed_race,
     "upgrade-paths": upgrade_paths, "selected-roots": selected_roots}[sys.argv[1]]()
