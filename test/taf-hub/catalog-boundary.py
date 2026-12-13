"""Cross-module boundaries. All network responses are deterministic fixtures."""
import importlib
import json
import os
from pathlib import Path
import shutil
import sys

sys.dont_write_bytecode = True
install = importlib.import_module("install-interface")
catalog = install.catalog


def origins():
    f = install.Installation("origins")
    f.sync(99)
    old = (f.cache / "current.json").read_bytes()
    catalog.prepare("public")
    f.env["CATALOG_TEST"] = str(catalog.ROOT)
    offline = f.env["PATH"]
    mock = str(catalog.ROOT / "bin") + os.pathsep + offline
    index, assets = f.release(2)
    catalog.serve({catalog.GH_INDEX: catalog.encode(index)})
    f.env["PATH"] = mock
    catalog.warning(f.cli("update", "--url", catalog.GH_INDEX))
    assert catalog.requests() == [catalog.GH_INDEX, index["interface_catalog"]["manifest_url"]]
    assert (f.cache / "current.json").read_bytes() == old
    f.env["PATH"] = offline
    result = f.cli("install", install.APP, install.VERSION)
    assert "catalog-source" in result.stdout and not f.copies.exists(), result
    before = f.protected()
    f.repair()
    assert not f.copies.exists() and before == f.protected()
    catalog.serve(catalog.routes(catalog.GH_INDEX, index, assets))
    f.env["PATH"] = mock
    f.cli("update", "--url", catalog.GH_INDEX)
    f.env["PATH"] = offline
    assert not f.copies.exists()
    f.repair()
    pointer = json.loads((f.copies / "current.json").read_bytes())
    directory = f.copies / "generations" / pointer["generation"]
    info = json.loads((directory / "provenance.json").read_bytes())
    assert info["catalog"]["site"] == "github" and info["description_revision"] == 2, info
    assert (directory / "interface.cwl").read_bytes() == f.raw and before == f.protected()


def roots():
    f = install.Installation("roots")
    alias = f.root / "user home link"
    alias.symlink_to(f.home, target_is_directory=True)
    f.env["TAFFISH_USER_HOME"] = str(alias)
    f.sync()
    f.install(install.APP, install.VERSION)
    f.check()
    f.sync(2)
    before = f.protected()
    f.repair("--dry-run")
    f.repair()
    f.check()
    assert before == f.protected()
    # Keep the ordinary alias checks in the baseline C locale. This part
    # passes a Unicode environment value, as in the other UTF-8 fixtures.
    locale = os.environ["TAFFISH_TEST_UTF8_LOCALE"]
    f.env.update(LANG=locale, LC_ALL=locale)
    parent = f.root / "folder link"
    parent.symlink_to(f.root / "os-home", target_is_directory=True)
    physical = f.root / "os-home" / "参数 home"
    f.env["TAFFISH_USER_HOME"] = str(parent / physical.name)
    # The home does not exist yet. Keep the legacy Index byte-for-byte.
    old = f.root / "legacy.json"
    plain = dict(f.index)
    del plain["interface_catalog"]
    old.write_bytes(catalog.encode(plain))
    f.cli("update", "--url", str(old))
    assert (physical / "index/current.json").read_bytes() == old.read_bytes()
    assert not list((physical / "index").glob("taf-update-*"))
    # A managed child below an allowed alias still cannot redirect a write.
    guarded = physical / "index/current.json"
    guarded.unlink()
    guarded.symlink_to(f.sentinel / "keep")
    original = (f.sentinel / "keep").read_bytes()
    f.cli("update", "--url", str(old), code=1)
    assert guarded.is_symlink() and (f.sentinel / "keep").read_bytes() == original
    guarded.unlink()
    private = install.Installation("unicode", bundled=catalog.CWL.read_bytes())
    private.env.update(LANG=locale, LC_ALL=locale)
    private.env["TAFFISH_USER_HOME"] = str(physical)
    private.cli("install", "--from", str(private.repo))
    for name in ("taf-contract-demo", "taf-contract-demo-v" + install.VERSION):
        launcher = physical / "bin" / name
        assert os.access(launcher, os.X_OK) and str(physical) in launcher.read_text(encoding="utf-8")
        private.command([launcher, "--help"])
    assert (physical / "apps" / install.APP / install.VERSION / "interfaces/current.json").is_file()


def sizes():
    catalog.prepare("oversize")
    index, files = catalog.release(1)
    catalog.call("update", "--url", catalog.offline(catalog.ROOT / "first", index, files))
    before = catalog.active(catalog.USER, 1, files)
    # A valid older receipt does not attest the new leaf binding checks.
    cache = catalog.USER / "interface-catalog"
    pointer = json.loads(before[0])
    receipt = cache / "snapshots" / pointer["snapshot_id"] / "receipt.json"
    data = json.loads(receipt.read_bytes())
    assert data.pop("nested_bindings_checked") is True
    receipt.write_bytes(catalog.encode(data))
    pointer["receipt_sha256"] = catalog.digest(receipt.read_bytes())
    (cache / "current.json").write_bytes(catalog.encode(pointer))
    catalog.call("update", "--url", str(catalog.ROOT / "first/index.json"))
    refreshed = catalog.active(catalog.USER, 1, files)
    renewed = json.loads(refreshed[0])
    assert renewed["snapshot_id"] != pointer["snapshot_id"] and refreshed[2] == before[2]
    assert json.loads((cache / "snapshots" / renewed["snapshot_id"] / "receipt.json")
                      .read_bytes())["nested_bindings_checked"] is True
    large = catalog.release(2, "oversize")
    rejected = catalog.call("update", "--url", catalog.offline(catalog.ROOT / "large", *large))
    catalog.warning(rejected)
    assert "33554432" in rejected.stderr and "size" in rejected.stderr, rejected
    assert catalog.active(catalog.USER, 1, files) == refreshed


def selected_roots():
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
    catalog.offline(mirror, *catalog.release(2))
    managed = mirror / "interface-catalog"
    saved = catalog.ROOT / "another directory"
    managed.rename(saved)
    managed.symlink_to(saved, target_is_directory=True)
    catalog.warning(catalog.call("update", "--url", source))
    assert catalog.active(catalog.USER, 1, assets) == original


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
     "upgrade-paths": upgrade_paths, "selected-roots": selected_roots}[sys.argv[1]]()
