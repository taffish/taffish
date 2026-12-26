#!/usr/bin/env python3
"""Offline CLI/MCP regression for index targets, mixed versions and safe prune."""

import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys


OLD = "2.0.0-a.7.3-r1"
LATEST = "2.0.0-a.7.10-r1"
AHEAD = "2.0.0-a.7.20-r1"
CASE = sys.argv[1]
ROOT = Path(os.environ["TAFFISH_TEST_TMP_ROOT"]) / (globals().get("FIXTURE_PREFIX", "hub-version-") + CASE)
HOME = ROOT / "user-home"
ENV = dict(os.environ, TAFFISH_USER_HOME=str(HOME),
           TAFFISH_SYSTEM_HOME=str(ROOT / "system-home"))
ENV["PATH"] = str(HOME / "bin") + os.pathsep + ENV["PATH"]
TAF = os.environ["TAF_BIN"]
INDEX = HOME / "index/current.json"


def run(*args, ok=True, **kwargs):
    result = subprocess.run([TAF, *args], env=ENV, text=True,
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                            timeout=60, **kwargs)
    assert (result.returncode == 0) == ok, (args, result.returncode, result.stdout, result.stderr)
    return result.stdout


def plan(*args):
    result = json.loads(run(*args, "--json"))
    assert result["schema_version"] == "taffish.package-plan/v1", result
    return result


def item(*args):
    return next(x for x in plan(*args)["items"] if x["package_name"] == "order-demo")


def save(index):
    INDEX.parent.mkdir(parents=True, exist_ok=True)
    INDEX.write_text(json.dumps(index), encoding="utf-8")


def search_metadata():
    packages = {}
    for name in ("atlas", "atlas-pro", "chart", "other"):
        url = "https://example.org/team/" + name
        record = dict(version_id=LATEST, command={"name": "taf-" + name},
                      repository_url=url, source={"html_url": url + "/tree/v" + LATEST})
        if name == "chart":
            record["meta"] = dict(keywords=["atlas", "taf-atlas", "newick", "layout editor"],
                                  summary="Tree drawing", category="graphics")
        packages[name] = dict(name=name, latest=LATEST, versions={
            LATEST: record, OLD: {"version_id": OLD, "meta": {"keywords": ["retired"]}}})
    # Discovery may show the package but never another release's command or metadata.
    for name, latest in (("no-default", None), ("no-record", "9-r1"), ("bad-id", LATEST)):
        packages[name] = dict(latest=latest, command={"name": "taf-" + name}, versions={
            LATEST: dict(version_id=OLD if name == "bad-id" else LATEST,
                         command={"name": "taf-wrong"}, meta={"keywords": ["misleading"]}),
            OLD: dict(version_id=OLD, meta={"keywords": ["retired"]})})
    save(dict(schema_version="taffish.index/v1", packages=packages, commands={}))
    before = INDEX.read_bytes()

    def hits(*terms):
        return json.loads(run("search", *terms, "--json"))

    result = hits("TrEE", "NEWICK")
    assert len(result) == 1 and result[0]["name"] == "chart", result
    assert set(result[0]) == {"name", "kind", "command", "version_id", "repository_url", "container_image"}
    assert hits("tree") == hits("newick") == hits("graphics", LATEST) == result
    assert hits("layout-editor") == hits("LAYOUT_EDITOR", "tree") == result
    assert not hits("layout-editor", "missing") and not hits("no_default")
    assert hits("https://example.org/team/chart/tree/v" + LATEST) == result
    assert "meta.keywords" in run("search", "newick")
    short, = hits("newick", "--compact")
    assert short == dict(name="chart", command="taf-chart", version_id=LATEST,
                         kind=None, summary="Tree drawing", matched_fields=["meta.keywords"])
    assert "Tree drawing" in run("search", "--compact", "newick")
    assert not hits("missing", "--compact")
    assert json.loads(run("info", "--compact", "chart", "atlas", "--json"))[1]["summary"] is None
    for query in ("atlas", "taf-atlas"):
        assert hits(query, "--limit", "1")[0]["name"] == "atlas"
    assert not hits("retired") and not hits("newick", "missing")
    for options in ((), ("--compact",)):
        assert not hits("misleading", *options)
        for name in ("no-default", "no-record", "bad-id"):
            hit, = hits(name, *options)
            assert hit["name"] == name and hit["command"] == "taf-" + name, hit
            assert hit["version_id"] is None, hit
    assert INDEX.read_bytes() == before


def local_package(name, identities, latest, kind="flow"):
    records = {}
    for identity in identities:
        version, release = identity.rsplit("-r", 1)
        # Distinct source directories even when IDs differ only by case.
        parent = ROOT / "source" / name / f"{len(records)}-{identity}"
        parent.mkdir(parents=True)
        run("new", name, "--" + kind, "--version", version, "--release", release, cwd=parent)
        source = parent / name
        (source / "src/main.taf").write_text(f"<taffish>\necho '{identity}'\n", encoding="utf-8")
        records[identity] = {
            "name": name, "kind": kind, "version": version, "release": int(release),
            "version_id": identity, "tag": "v" + identity, "license": "Apache-2.0",
            "repository_url": "https://github.com/taffish/" + name,
            "command": {"name": "taf-" + name},
            "paths": {"main": "src/main.taf", "help": "docs/help.md"},
            "source": {"local_path": str(source), "ref": "v" + identity},
        }
    return {"latest": latest, "versions": records,
            "repository_url": "https://github.com/taffish/" + name,
            "command": {"name": "taf-" + name}}


def case_fold():
    upper, lower = "1.50B-r1", "1.50b-r1"
    fixture(identities=(upper, lower), latest=upper)
    targets = ["taf-order-demo-v" + v for v in (upper, lower)]
    if (HOME / "INDEX").exists():
        # Preflight runs before either target exists. Neither normal preview
        # nor --force should allow a second target to replace the first.
        refused("install", "--dry-run", *targets)
        refused("install", "--force", *targets)
        install(upper)
        refused("install", "--force", "--dry-run", targets[1])
        refused("install", "--force", targets[1])
        assert versions() == {upper}
    else:
        run("install", "--dry-run", *targets)
        assert not install_state()
        run("install", "--force", *targets)
        assert versions() == {upper, lower}
    run("install", "--force", targets[0])
    assert json.loads(run("which", "order-demo", upper, "--json"))["version_id"] == upper


def dependency_identity():
    upper, lower = "1.50B-r1", "1.50b-r1"
    index, child = fixture(identities=(upper, lower), latest=upper)
    parent = local_package("viewer", ["1-r1"], "1-r1")
    index["packages"]["viewer"] = parent
    index["commands"]["taf-order-demo"] = {"package": "order-demo", "version": upper}
    parent["versions"]["1-r1"]["dependencies"] = {"taf-order-demo": lower}
    # A cold recursive install and a direct target reserve the same paths.
    child["versions"][upper]["dependencies"] = {"taf-order-demo": lower}
    save(index)
    if (HOME / "INDEX").exists():
        refused("install", "--dry-run", "order-demo", upper)
        refused("install", "order-demo", upper)
        del child["versions"][upper]["dependencies"]
        save(index)
        install(upper)
        refused("install", "viewer", "--dry-run")
        refused("install", "viewer")
        refused("install", "viewer", "--force")
        assert versions() == {upper}
    else:
        install(upper)
        assert versions() == {upper, lower}
        run("install", "viewer")
        assert (HOME / "apps/viewer/1-r1/install.json").is_file()


def command_ownership():
    index, _ = fixture(identities=("1-r1",), latest="1-r1")
    alias = HOME / "bin/taf-order-demo"
    exact = HOME / "bin/taf-order-demo-v1-r1"
    other = "order-demo-v1-r1"
    rival = local_package(other, ["2-r1"], "2-r1")
    index["packages"][other] = rival
    rival["versions"]["2-r1"]["dependencies"] = {"order-demo": "1-r1"}
    save(index)
    # The parent alias and the child's exact launcher occupy the same path.
    refused("install", "--dry-run", other)
    refused("install", other)
    source = rival["versions"]["2-r1"]["source"]["local_path"]
    alias.parent.mkdir(parents=True, exist_ok=True)
    alias.write_text("local command")
    refused("install", "order-demo")
    alias.unlink()
    install("1-r1")
    for flags in ((), ("--force",), ("--dry-run",)):
        refused("install", "--from", source, *flags)
    assert subprocess.check_output([str(exact)], env=ENV, text=True).strip() == "1-r1"
    alias.write_text("customized after install")
    refused("uninstall", "order-demo", "--dry-run")
    refused("uninstall", "order-demo")
    refused("install", "order-demo", "--force")
    # A separate system bin has its own owner even with the same version.
    system = ROOT / "sysbin"
    ENV["TAFFISH_SYSTEM_BIN_DIR"] = str(system)
    package = index["packages"]["order-demo"]["versions"]["1-r1"]["source"]["local_path"]
    run("install", "--system", "--from", package)
    custom = system / alias.name
    custom.write_text("admin command")
    run("uninstall", "--system", "order-demo", ok=False)
    assert custom.read_text() == "admin command" and alias.read_text() == "customized after install"


def package_identity():
    fixture(identities=("1-r1",), latest="1-r1")
    install("1-r1")
    (ROOT / "source").rename(ROOT / "first-source")
    for name in ("Order-demo", "sibling"):
        rec = local_package(name, ["1-r1"], "1-r1")["versions"]["1-r1"]
        path = Path(rec["source"]["local_path"])
        # First a shared installation root, then a shared command for another App.
        command = "taf-other" if name == "Order-demo" else "taf-order-demo"
        for file in (path / "taffish.toml", path / "docs/interface.cwl"):
            file.write_text(file.read_text().replace("taf-" + name, command))
        run("check", cwd=path)
        if name == "Order-demo" and not (HOME / "INDEX").exists():
            run("install", "--from", str(path), "--force")
        else:
            refused("install", "--from", str(path), "--force", "--dry-run")
            refused("install", "--from", str(path), "--force")
    assert "1-r1" in alias()


def fixture(kind="flow", identities=(OLD, LATEST, AHEAD), latest=LATEST):
    package = local_package("order-demo", identities, latest, kind)
    index = {"schema_version": "taffish.index/v1", "commands": {},
             "packages": {"order-demo": package}}
    save(index)
    return index, package


def install(identity):
    run("install", "order-demo", identity)


def versions():
    return {x["version_id"] for x in json.loads(run("list", "--json"))["items"]}


def inventory(root=HOME):
    return {str(p.relative_to(root)): (p.stat().st_mode,
            hashlib.sha256(p.read_bytes()).hexdigest())
            for p in root.rglob("*") if p.is_file()}


def alias():
    return subprocess.check_output([str(HOME / "bin/taf-order-demo"), "--version"],
                                   env=ENV, text=True, timeout=15)


def install_state():
    # Include directories, modes and replacement of byte-identical launchers.
    result = {}
    for path in HOME.rglob("*"):
        key = path.relative_to(HOME)
        if key.parts[0] in ("apps", "bin"):
            metadata = path.stat()
            digest = hashlib.sha256(path.read_bytes()).hexdigest() if path.is_file() else None
            result[key] = metadata.st_ino, metadata.st_mode, digest
    return result


def refused(*args):
    before = install_state()
    result = subprocess.run([TAF, *args], env=ENV, text=True, capture_output=True, timeout=60)
    assert result.returncode == 1 and result.stderr, result
    assert before == install_state(), ("rejected targets changed installation", result)
    assert "dry-run:" not in result.stdout, ("partial preview", result)
    return result.stderr


def check_selection(name, expected, *args):
    before = install_state()
    info = json.loads(run("info", *args, "--json"))
    assert info["name"] == name and info["version_id"] == expected, info
    preview = run("install", "--dry-run", *args)
    artifact = f"taf-{name}-v{expected}"
    assert artifact in preview and before == install_state(), preview
    run("install", *args)
    receipt = json.loads((HOME / "apps" / name / expected / "install.json").read_text())
    assert receipt["artifact_name"] == artifact and receipt["version_id"] == expected, receipt
    assert receipt["origin_kind"] == "hub-index" and (HOME / "bin" / artifact).is_file(), receipt


def selector():
    # Synthetic local sources with the same default / upstream / exact split as gget.
    default, chosen, exact = "0.30.9-r1", "0.30.8-r2", "0.30.8-r1"
    package = local_package("gget", [default, chosen, exact], default)
    index = {"schema_version": "taffish.index/v1", "packages": {"gget": package},
             "commands": {"taf-gget": {"package": "gget", "version": exact}}}
    save(index)
    check_selection("gget", default, "gget")
    check_selection("gget", chosen, "gget", "0.30.8")
    check_selection("gget", exact, "gget", exact)
    assert versions() == {default, chosen, exact}
    assert json.loads(run("info", "taf-gget", "--json"))["version_id"] == exact
    assert json.loads(run("info", "taf-gget", "0.30.8", "--json"))["version_id"] == chosen
    refused("install", "--force", "taf-gget-v" + exact, chosen)
    refused("install", "--repair", "--dry-run", "gget", "0.30.8")
    refused("uninstall", "--force", "gget")
    run("uninstall", "taf-gget-v" + chosen)
    assert versions() == {default, exact}


def selector_literals():
    ids = ["18-r2", "18-r10", "1.50B-r1", "v18-r1", "1-r2-r1", "3-rc1-r1"]
    package = local_package("mmseqs2", ids, None)
    # No default and no channel filter. Use the numeric value of a decimal string.
    package["versions"]["18-r10"].update(release="10", prerelease=True)
    index = {"schema_version": "taffish.index/v1", "packages": {"mmseqs2": package},
             "commands": {}}
    save(index)
    for command in ("info", "install"):
        assert "v18-r1 (vv18-r1)" in refused(command, "mmseqs2")
    for missing in ("1.50b", "1-r2"):
        for command in ("info", "install"):
            assert "v18-r1 (vv18-r1)" in refused(command, "mmseqs2", missing)
    check_selection("mmseqs2", "18-r10", "mmseqs2", "18")
    check_selection("mmseqs2", "v18-r1", "mmseqs2", "v18")
    check_selection("mmseqs2", "1.50B-r1", "mmseqs2", "1.50B")
    check_selection("mmseqs2", "1-r2-r1", "taf-mmseqs2-v1-r2-r1")
    del package["versions"]["3-rc1-r1"]["version_id"]
    save(index)
    original = INDEX.read_bytes()
    assert json.loads(run("info", "mmseqs2", "3-rc1", "--json"))["version_id"] == "3-rc1-r1"
    assert "3-rc1-r1" in run("info", "mmseqs2", "3-rc1")
    assert "taf-mmseqs2-v3-rc1-r1" in run("install", "--dry-run", "mmseqs2", "3-rc1")
    assert INDEX.read_bytes() == original
    package["versions"]["18-r10"]["version_id"] = "18-r2"
    save(index)
    refused("info", "mmseqs2", "18")
    refused("install", "mmseqs2", "18", "--force")


def batch_fixture():
    packages = {name: local_package(name, ["0.1.0-r1"], "0.1.0-r1")
                for name in ("gget", "kraken2", "child")}
    packages["gget"]["versions"]["0.1.0-r1"]["dependencies"] = {"child": "0.1.0-r1"}
    index = {"schema_version": "taffish.index/v1", "packages": packages,
             "commands": {"taf-kraken2": {"package": "kraken2", "version": "0.1.0-r1"}}}
    save(index)
    return index


def exact_id_collisions():
    default = "2-r1"
    ids = ["stable-r1", "1-v2-r1", "taf-kit-v1-r1"]
    demo = local_package("demo", [default, "taf-kit-v1-r1-r2"] + ids, default)
    packages = {name: local_package(name, ["1-r1"], "1-r1") for name in ids}
    packages["demo"] = demo
    index = {"schema_version": "taffish.index/v1", "packages": packages, "commands": {}}
    save(index)
    for name in ids:
        check_selection("demo", name, "demo", name)
        assert not (HOME / "apps" / "demo" / default).exists()
        assert not (HOME / "apps" / name).exists()
        run("install", name)
        other = HOME / "apps" / name / "1-r1/install.json"
        original = other.read_bytes()
        assert json.loads(run("which", "demo", name, "--json"))["version_id"] == name
        assert name in run("install", "--repair", "demo", name, "--dry-run")
        run("uninstall", "demo", name)
        assert not (HOME / "apps" / "demo" / name).exists()
        assert other.read_bytes() == original
        del demo["versions"][name]
        save(index)
        refused("install", "--force", "demo", name)
        refused("info", "demo", name)
    # A package whose name resembles an artifact is not a versioned command.
    run("install", "demo")
    refused("uninstall", "demo", "taf-kit-v1-r1")
    before = install_state()
    run("uninstall", "--force", "demo", "taf-kit-v1-r1")
    assert before == install_state()
    run("uninstall", "demo")
    # Explicit artifact names remain a real batch.
    run("uninstall", *(f"taf-{name}-v1-r1" for name in ids))
    assert not versions()


def artifact_or_id():
    value = "taf-kit-v1-r1"
    app = local_package("driver", ["2-r1", value], "2-r1")
    save({"schema_version": "taffish.index/v1", "commands": {},
          "packages": {"driver": app, "kit": local_package("kit", ["1-r1"], "1-r1")}})
    for args in [("info",), ("install", "--force"), ("install", "--repair", "--dry-run")]:
        assert "v" + value in refused(*args, "driver", value)
    row = json.loads(run("info", "driver", "v" + value, "--compact", "--json"))
    assert row["version_id"] == value and row["selector"] == "v" + value
    check_selection("driver", value, "driver", row["selector"])
    run("install", value)
    for args in [("which", "--json"), ("uninstall", "--dry-run"), ("uninstall", "--force")]:
        assert "v" + value in refused(*args, "driver", value)
    assert json.loads(run("which", "driver", "v" + value, "--json"))["version_id"] == value
    # Two versioned commands are unambiguous for both reads and writes.
    artifacts = ["taf-driver-v" + value, value]
    assert len(json.loads(run("which", *artifacts, "--json"))) == 2
    run("uninstall", *artifacts)
    run("install", *artifacts)
    run("uninstall", *artifacts)
    assert not versions()


def install_preflight():
    exact_id_collisions()
    artifact_or_id()
    index = batch_fixture()
    # Missing upstream, invalid third item and duplicate aliases must all stop
    # before the first dependency, installation, receipt or launcher is written.
    for flags in (("--dry-run",), (), ("--force",)):
        assert "0.1.0-r1" in refused("install", *flags, "gget", "0.0.9")
        refused("install", *flags, "gget", "kraken2", "missing")
        refused("install", *flags, "gget", "kraken2", "taf-kraken2")
    # Both a package and a command can collide with an upstream spelling.
    versions = index["packages"]["gget"]["versions"]
    for other in ("kraken2", "taf-kraken2"):
        versions[other + "-r1"] = dict(versions["0.1.0-r1"], version=other, version_id=other + "-r1")
        save(index)
        assert "VERSION-ID" in refused("info", "gget", other)
        assert "VERSION-ID" in refused("install", "gget", other, "--force")
        del versions[other + "-r1"]
    save(index)
    result = json.loads(run("info", "gget", "kraken2", "--json"))
    assert [row["name"] for row in result] == ["gget", "kraken2"], result
    run("install", "gget", "kraken2")
    for name in ("gget", "kraken2", "child"):
        assert (HOME / "apps" / name / "0.1.0-r1/install.json").is_file(), name
    refused("install", "--force", "gget", "0.0.9")


def dependency_preflight():
    index = batch_fixture()
    before = install_state()
    run("install", "--dry-run", "gget", "child")
    assert install_state() == before
    # gget installs child as a dependency before its turn as a direct target.
    result = run("install", "gget", "child")
    assert result.count("installed: child 0.1.0-r1") == 1, result
    for name in ("gget", "child"):
        assert (HOME / "apps" / name / "0.1.0-r1/install.json").is_file(), name
    # A prior installation still blocks a new batch before any write.
    refused("install", "kraken2", "child")
    run("uninstall", "gget", "child")
    # A dependency on the same package at a different ID stays pinned.
    child = index["packages"]["child"]
    child["latest"] = "0.1.0-r2"
    child["versions"].update(local_package("child", ["0.1.0-r2"], "0.1.0-r2")["versions"])
    save(index)
    run("install", "gget", "child")
    for release in ("0.1.0-r1", "0.1.0-r2"):
        assert (HOME / "apps/child" / release / "install.json").is_file(), release


def uninstall_preflight():
    batch_fixture()
    run("install", "gget")
    run("install", "kraken2")
    INDEX.unlink()
    for flags in (("--dry-run",), (), ("--force",)):
        assert "VERSION-ID" in refused("uninstall", *flags, "gget", "0.1.0")
        refused("uninstall", *flags, "gget", "kraken2", "taf-kraken2")
    refused("uninstall", "gget", "kraken2", "missing")
    run("uninstall", "gget", "kraken2")
    before = install_state()
    run("uninstall", "--force", "gget", "0.1.0-r1")
    assert install_state() == before
    assert not (HOME / "bin/taf-gget").exists() and not (HOME / "bin/taf-kraken2").exists()
    assert (HOME / "apps/child/0.1.0-r1/install.json").is_file()


def prefixed():
    old, latest, numeric = "v0.1.0-r1", "v0.2.0-r1", "0.2.0-r1"
    index, package = fixture(identities=(old, latest, numeric), latest=latest)
    # An exact index key must also work without the optional, redundant ID.
    del package["versions"][latest]["version_id"]
    package["versions"][latest]["meta"] = {"summary": "Recommended"}
    package["versions"][old]["meta"] = {"description": "Earlier"}
    index["commands"]["taf-order-demo"] = {"package": "order-demo", "version": old}
    save(index)
    def brief(*args):
        return json.loads(run("info", *args, "--compact", "--json"))

    choice = brief("order-demo")
    assert set(choice) == {"name", "command", "kind", "version_id", "selector",
                           "latest", "versions", "summary"}
    assert choice["latest"] == choice["version_id"] == latest
    assert set(choice["versions"]) == {old, numeric, latest}
    assert choice["selector"] == "v" + latest and choice["summary"] == "Recommended"
    # Copy the selector from an upstream lookup when the numeric ID also exists.
    assert brief("order-demo", "v0.2.0") == choice
    assert "taf-order-demo-v" + latest in run("install", "order-demo", choice["selector"], "--dry-run")
    assert brief("order-demo", choice["selector"]) == choice
    assert brief("order-demo", latest)["version_id"] == numeric
    assert brief("taf-order-demo")["version_id"] == old
    assert brief("taf-order-demo-v" + old)["summary"] == "Earlier"
    assert "Recommended" in run("info", "order-demo", "--compact")
    assert "Earlier" in run("info", "taf-order-demo")
    for arg in ("taf-order-demo", "taf-order-demo-v" + latest):
        hit, = json.loads(run("search", "--json", arg))
        assert hit["version_id"] == latest, hit
    assert not json.loads(run("search", "--json", "taf-order-demo-v" + old))
    refused("info", "order-demo", "--compact", "v0.3.0-r9")
    index["commands"].clear()
    save(index)
    assert item("install", "--all")["latest_version_id"] == latest
    run("install", "--all", "--yes")
    assert versions() == {latest}, versions()
    run("uninstall", "order-demo", "v" + latest)
    install("v" + old)
    assert item("upgrade", "--all")["latest_version_id"] == latest
    run("upgrade", "--all", "--yes")
    assert versions() == {old, latest}, versions()
    # An ID beginning with v needs a second v when passed as a selector.
    candidates = refused("which", "order-demo")
    for identity in (old, latest):
        assert f"order-demo v{identity} (taf-order-demo-v{identity})" in candidates, candidates
        selected = json.loads(run("which", "order-demo", "v" + identity, "--json"))
        assert selected["version_id"] == identity, selected
    # Reinstall a Flow with an exact dependency, then with a default one.
    for dep in (latest, "latest"):
        run("uninstall", "order-demo", "v" + old)
        run("uninstall", "order-demo", "v" + latest)
        package["versions"][old]["dependencies"] = {"order-demo": dep}
        save(index)
        install("v" + old)
        assert versions() == {old, latest}, (dep, versions())

    # A hand-authored version can start with a dash. It must not become an option.
    identity = "-2.4-r12"
    package["versions"][identity] = dict(
        name="order-demo", version="-2.4", release=12, version_id=identity,
        command={"name": "taf-order-demo"}, repository_url=package["repository_url"],
        source={"local_path": str(ROOT / "source" / "order-demo"), "ref": "v" + identity})
    package["latest"] = identity
    save(index)
    row = brief("order-demo")
    assert row["version_id"] == identity and row["selector"] == "v" + identity, row
    assert brief("order-demo", row["selector"]) == row
    assert "taf-order-demo-v" + identity in run("install", "order-demo", row["selector"], "--dry-run")
    interface_selectors()


def interface_selectors():
    numeric, lower, upper = "1.2.3-r1", "v1.2.3-r1", "V2.0-r1"
    ids = (numeric, lower, upper)
    package = local_package("demo", ids, numeric)
    save(dict(schema_version="taffish.index/v1", packages={"demo": package}, commands={}))
    system_index = Path(ENV["TAFFISH_SYSTEM_HOME"]) / "index/current.json"
    system_index.parent.mkdir(parents=True, exist_ok=True)
    system_index.write_bytes(INDEX.read_bytes())
    ENV["TAFFISH_SYSTEM_BIN_DIR"] = str(ROOT / "system-bin")
    for scope in ("user", "system"):
        flag = "--" + scope
        run("install", flag, *("taf-demo-v" + v for v in ids))
        before = inventory(ROOT)
        for identity, selector in ((numeric, numeric), (lower, "vv1.2.3-r1"), (upper, upper)):
            artifact = "taf-demo-v" + identity
            info = json.loads(run("info", flag, artifact, "--compact", "--json"))
            assert (info["version_id"], info["selector"]) == (identity, selector), info
            target = ("demo", info["selector"])
            found = json.loads(run("which", flag, *target, "--json"))
            assert (found["scope"], found["version_id"], found["artifact_name"]) == (scope, identity, artifact)
            # A scaffold blocks adoption after selecting the exact installed release.
            for args in (target, (artifact,)):
                data = json.loads(run("upgrade", "--interfaces", flag, *args, "--dry-run", "--json", ok=False))
                assert data["scope"] == scope and data["dry_run_p"] is True and data["exit_code"] == 1, data
                row, = data["items"]
                assert (row["package_name"], row["version_id"], row["reason"]) == ("demo", identity, "template"), row
        assert inventory(ROOT) == before, "interface previews changed files"


def mixed():
    fixture()
    assert item("install", "--all")["latest_version_id"] == LATEST
    install(OLD)
    assert LATEST in run("install", "order-demo", "--dry-run")
    before = inventory()
    for args in (("install", "--all"), ("outdated",), ("upgrade", "--all")):
        result = item(*args)
        assert result["latest_version_id"] == LATEST and result["status"] == "outdated", result
    assert inventory() == before, "planning changed installed files"
    run("install", "--all", "--yes")
    assert versions() == {OLD, LATEST}
    assert "-> taf-order-demo-v" + LATEST in alias()
    assert item("prune")["remove_versions"] == [OLD]
    run("prune", "--yes")
    assert versions() == {LATEST}
    assert subprocess.check_output([str(HOME / ("bin/taf-order-demo-v" + LATEST))],
                                   env=ENV, text=True, timeout=15).strip() == LATEST
    assert item("install", "--all")["action"] == "skip"
    assert item("upgrade")["action"] == "skip"
    assert item("prune")["action"] == "skip"


def authoritative():
    fixture()
    install(AHEAD)
    assert item("upgrade")["status"] == "ahead"
    assert item("prune")["action"] == "skip"
    install(OLD)
    install(LATEST)
    assert item("install", "--all")["status"] == "current"
    result = item("prune")
    assert result["latest_version_id"] == LATEST and result["remove_versions"] == [OLD], result
    run("prune", "--yes")
    assert versions() == {LATEST, AHEAD}
    assert "-> taf-order-demo-v" + AHEAD in alias(), "alias must remain local, not index-selected"
    INDEX.unlink()
    before = inventory()
    assert item("prune")["action"] == "skip"
    # Uninstall rebuilds the alias without consulting the index.
    run("uninstall", "order-demo", AHEAD)
    assert "-> taf-order-demo-v" + LATEST in alias()
    assert before != inventory()


def protections():
    index, package = fixture()
    install(OLD)
    before = inventory()
    run("prune", "--yes")
    assert before == inventory(), "latest absent: removed usable old version"
    install(LATEST)
    for latest in (None, "missing-r1"):
        package["latest"] = latest
        save(index)
        before = inventory()
        run("prune", "--yes")
        assert item("install", "--all")["status"] == "missing_index"
        assert inventory() == before
    package["latest"] = LATEST
    save(index)
    metadata_path = HOME / "apps/order-demo" / OLD / "install.json"
    metadata = json.loads(metadata_path.read_text())
    original = dict(metadata)
    for kind in ("local-project", "unknown", None):
        metadata["origin_kind"] = kind
        metadata_path.write_text(json.dumps(metadata))
        before = inventory()
        run("prune", "--yes")
        assert before == inventory(), ("deleted protected source", kind)
    metadata = dict(original, repository_url="https://example.test/private")
    metadata_path.write_text(json.dumps(metadata))
    before = inventory()
    run("prune", "--yes")
    assert before == inventory()
    metadata_path.write_text(json.dumps(original))
    new_meta = json.loads((HOME / "apps/order-demo" / LATEST / "install.json").read_text())
    Path(new_meta["command_file"]).write_text("broken")
    before = inventory()
    run("prune", "--yes")
    assert before == inventory(), "invalid target allowed prune"
    run("install", "--all", "--yes", "--prune-old", ok=False)
    assert before == inventory()


def failure_scope():
    index, package = fixture()
    install(OLD)
    record = package["versions"][LATEST]
    source = record["source"]["local_path"]
    record["source"]["local_path"] = str(ROOT / "missing-source")
    save(index)
    before = inventory()
    run("upgrade", "--yes", "--prune-old", ok=False)
    assert before == inventory(), "failed upgrade changed old install"
    record["source"]["local_path"] = source
    save(index)
    # Kind filtering must also constrain the prune-old pass.
    install(LATEST)
    before = inventory()
    run("install", "--all", "--tools", "--yes", "--prune-old")
    assert before == inventory(), "tools operation pruned a flow"
    run("upgrade", "--system", "--dry-run", ok=False)
    assert before == inventory(), "system plan changed user home"
    run("install", "--all", "--flows", "--yes", "--prune-old")
    assert versions() == {LATEST}


def kind_scope():
    excluded, requested, flag = (("flow", "tool", "--tools") if CASE == "kind-tools"
                                 else ("tool", "flow", "--flows"))
    index, package = fixture(excluded)
    install(OLD)
    package["versions"]["nightly-r1"] = dict(package["versions"][LATEST],
        version="nightly", version_id="nightly-r1", tag="vnightly-r1")
    package["latest"] = "nightly-r1"
    save(index)
    before = inventory()
    for command in ("outdated", "upgrade"):
        for selector in ((flag,), ("--kind", requested)):
            result = plan(command, *selector)
            assert result["items"] == [] and result["summary"]["total"] == 0, result
        for selector in (("--all",), ("--kind", excluded)):
            result = subprocess.run([TAF, command, *selector, "--json"], env=ENV,
                                    capture_output=True, text=True, timeout=60)
            assert result.returncode == 1 and "cannot safely order" in result.stderr, result
    assert plan("upgrade", flag, "--yes", "--prune-old")["items"] == []
    assert plan("install", "--all", flag)["items"] == []

    requests = [{"jsonrpc": "2.0", "id": 0, "method": "initialize",
                 "params": {"protocolVersion": "2024-11-05", "capabilities": {},
                            "clientInfo": {"name": "kind-scope-test", "version": "1"}}},
                {"jsonrpc": "2.0", "method": "notifications/initialized"}]
    cases = [(name, kind) for name in ("taffish_check_outdated", "taffish_plan_upgrade")
             for kind in (requested, excluded, "all")]
    for i, (name, kind) in enumerate(cases, 1):
        requests.append({"jsonrpc": "2.0", "id": i, "method": "tools/call",
                         "params": {"name": name, "arguments": {"kind": kind}}})
    result = subprocess.run([os.environ["TAFFISH_MCP_BIN"]], env=ENV,
                            input="".join(json.dumps(x) + "\n" for x in requests),
                            text=True, capture_output=True, timeout=60)
    assert result.returncode == 0 and not result.stderr, result
    replies = {x["id"]: x for x in map(json.loads, result.stdout.splitlines())}
    for i, (name, kind) in enumerate(cases, 1):
        payload = replies[i]["result"]
        body = payload["structuredContent"]
        if kind == requested:
            assert not payload.get("isError") and body["ok"] is True, payload
            # Preserve the existing MCP plist encoding: an empty NIL is false.
            assert body["items"] is False and body["summary"]["total"] == 0, body
            if name == "taffish_plan_upgrade":
                assert body["dry_run_p"] is True, body
        else:
            assert payload["isError"] is True and body["ok"] is False, payload
            assert body["error"]["kind"] == "business-error", body
    assert inventory() == before, "kind-scoped planning changed installation"

    # Selected kinds must still produce their normal plan once sorting is valid.
    package["latest"] = LATEST
    save(index)
    before = inventory()
    for command in ("outdated", "upgrade"):
        assert item(command, "--kind", excluded)["status"] == "outdated"
        assert item(command, "--all")["latest_version_id"] == LATEST
    assert inventory() == before, "valid plan changed installation"


def mcp():
    fixture()
    install(OLD)
    before = inventory()
    names = ("taffish_check_outdated", "taffish_plan_install_all",
             "taffish_plan_upgrade", "taffish_plan_prune")
    requests = [{"jsonrpc": "2.0", "id": 0, "method": "initialize",
                 "params": {"protocolVersion": "2024-11-05", "capabilities": {},
                            "clientInfo": {"name": "order-test", "version": "1"}}},
                {"jsonrpc": "2.0", "method": "notifications/initialized"}]
    for i, name in enumerate(names, 1):
        requests.append({"jsonrpc": "2.0", "id": i, "method": "tools/call",
                         "params": {"name": name, "arguments": {}}})
    result = subprocess.run([os.environ["TAFFISH_MCP_BIN"]], env=ENV,
                            input="".join(json.dumps(x) + "\n" for x in requests),
                            text=True, capture_output=True, timeout=60)
    assert result.returncode == 0, result.stderr
    replies = {x["id"]: x for x in map(json.loads, result.stdout.splitlines())}
    for i, name in enumerate(names, 1):
        payload = replies[i]["result"]
        assert not payload.get("isError"), payload
        body = payload["structuredContent"]
        assert body["ok"] is True, body
        selected = body["items"][0]
        assert selected["latest_version_id"] == LATEST, body
        if name == "taffish_plan_prune":
            assert selected["action"] == "skip", body
        else:
            assert selected["status"] == "outdated", body
            expected = "upgrade" if name == "taffish_plan_install_all" else "install_latest"
            assert selected["action"] == expected, body
        if name != "taffish_check_outdated":
            assert body["dry_run_p"] is True, body
    assert inventory() == before, "MCP planner modified installation"


CASES = {"search-metadata": search_metadata, "mixed": mixed, "prefixed": prefixed, "authoritative": authoritative, "protections": protections,
         "selector": selector, "selector-literals": selector_literals,
         "install-preflight": install_preflight, "uninstall-preflight": uninstall_preflight,
         "dependency-preflight": dependency_preflight, "case-fold": case_fold,
         "dependency-identity": dependency_identity, "command-ownership": command_ownership,
         "package-identity": package_identity,
         "failure-scope": failure_scope, "mcp": mcp,
         "kind-tools": kind_scope, "kind-flows": kind_scope}
if __name__ == "__main__":
    CASES[CASE]()
