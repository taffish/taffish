#!/usr/bin/env python3
"""Exercise description-only upgrades on real, isolated local Git installations."""

import importlib
import io
import json
import sys
import zipfile

sys.dont_write_bytecode = True
boundary = importlib.import_module("catalog-boundary")
install = boundary.install
catalog = install.catalog
fingerprint = install.fingerprint
APP, OLD, LATEST = install.APP, install.VERSION, "0.2.0-r1"
EXACT = (APP, OLD)
ALL = ("--all-installed",)


def artifact(version):
    return f"taf-{APP}-v{version}"


class Pair(install.Installation):
    """Two commits of the same App, a shared v2 manifest and one ZIP per release."""

    def __init__(self, case):
        super().__init__("upgrade-" + case)
        boundary.mock_sites(self, "upgrade-" + case)
        self.new_repo = self.root / "second checkout"
        self.git_command("clone", "--quiet", "--no-local", str(self.repo), str(self.new_repo), cwd=self.root)
        project = self.new_repo / "taffish.toml"
        original = project.read_text()
        assert original.count('version = "0.1.0"') == 1, original
        project.write_text(original.replace('version = "0.1.0"', 'version = "0.2.0"'))
        (self.new_repo / "src/main.taf").write_text(self.source_text(APP, LATEST))
        self.git_command("add", "--all", cwd=self.new_repo)
        self.git_command("commit", "--quiet", "-m", "Next App release", cwd=self.new_repo)
        self.git_command("tag", "v" + LATEST, cwd=self.new_repo)
        self.new_commit = self.git_command("rev-parse", "HEAD", cwd=self.new_repo).stdout.strip()
        assert self.new_commit != self.commit
        self.old_fixture = catalog.CWL
        if case == "queries":
            # Rechecking this installed example needs the decimal token for emitted.
            doc = json.loads(catalog.CWL.read_bytes())
            doc["inputs"][0].update(type="double", default=1.0)
            form = doc["taffish:form"]
            form["scenarios"][0]["examples"][0]["values"][0]["value"] = 0.0
            form["rules"][0]["when"] = {"op": "emitted", "ref": {"input": "sample_count"}}
            self.old_fixture = self.root / "decimal.cwl"
            self.old_fixture.write_bytes(catalog.encode(doc))
        self.publish(1, 1, 1)
        self.install(APP, OLD)
        if case == "queries":
            item, = json.loads(self.cli("upgrade", "--json").stdout)["items"]
            assert item["interface"] == dict(status="would-adopt", source="catalog",
                                             revision=1, needs_fetch_p=True), item
            text = self.cli("upgrade", "--dry-run").stdout
            assert "Would save interface (catalog, revision 1)" in text and "ZIP" in text
        self.install(APP, LATEST)
        assert sorted(catalog.requests()) == sorted(self.urls.values())
        for version in (OLD, LATEST):
            active(self, version, 1)
        forbid_build(self)

    def publish(self, generation, old_revision, latest_revision):
        self.index, assets = self.release(old_revision, number=generation, fixture=self.old_fixture)
        doc = json.loads(catalog.CWL.read_bytes())
        doc["taffish:revision"] = latest_revision
        doc["taffish:app"]["version"] = LATEST
        other, more = catalog.release(generation, source_commit=self.new_commit, document=doc)
        row = catalog.version_record(other)
        row.update(kind="flow", license="Apache-2.0")
        row["source"].update(local_path=str(self.new_repo), repository_url=self.new_repo.as_uri(),
                             ref="v" + LATEST)
        package = self.index["packages"][APP]
        package["versions"][LATEST] = row
        package["latest"] = LATEST
        ref = self.index["interface_source"]
        manifest = ref["commit"] + "/catalog.json"
        data = json.loads(assets[manifest])
        data["entries"].extend(json.loads(more.pop(manifest))["entries"])
        assets.update(more)
        assets[manifest] = catalog.encode(data)
        ref["manifest"] = catalog.metadata(assets[manifest], "catalog.json")
        self.routes = catalog.routes(catalog.GH_INDEX, self.index, assets)
        self.urls = {entry["version_id"]: catalog.GH_RAW + ref["commit"] + "/" + entry["archive"]["path"]
                     for entry in data["entries"]}
        catalog.serve(self.routes)
        self.cli("update", "--url", catalog.GH_INDEX)
        assert catalog.requests() == [catalog.GH_INDEX, catalog.manifest_url(catalog.GH_INDEX, self.index)]
        catalog.active(self.home, generation, assets)


def forbid_build(f):
    # The selected App is already installed. Builds and image operations
    # would be side effects even if a later failure rolled the files back.
    guard = f.root / "offline-bin"
    for name in ("taffish", "docker", "podman", "apptainer", "singularity"):
        program = guard / name
        program.write_text('#!/bin/sh\necho "$0 $*" >> "$NETWORK_ATTEMPTS"\nexit 91\n')
        program.chmod(0o755)
    f.env["TAFFISH"] = str(guard / "taffish")
    f.trace.write_bytes(b"")


def active(f, version, revision, *, home=None):
    home = home or f.home
    copies = home / "apps" / APP / version / "interfaces"
    pointer = json.loads((copies / "current.json").read_bytes())
    directory = copies / "generations" / pointer["generation"]
    provenance = (directory / "provenance.json").read_bytes()
    assert catalog.digest(provenance) == pointer["provenance_sha256"]
    info = json.loads(provenance)
    cwl = (directory / "interface.cwl").read_bytes()
    review = (directory / "review.json").read_bytes()
    assert info["description_revision"] == json.loads(cwl)["taffish:revision"] == revision
    assert info["app"] == APP and info["version_id"] == version and info["source"] == "catalog"
    assert info["source_commit"] == f.record(APP, version)["source"]["commit"]
    assert info["interface_sha256"] == catalog.digest(cwl)
    assert info["scope"] == ("system" if home == f.system else "user")
    assert info["catalog"]["entry"]["review"]["sha256"] == catalog.digest(review)
    if isinstance(f, Pair):
        with zipfile.ZipFile(io.BytesIO(f.routes[f.urls[version]])) as archive:
            assert archive.read("interface.cwl") == cwl and archive.read("review.json") == review
    return info, pointer["provenance_sha256"]


def protected(f, versions, system):
    # Only the selected interfaces and the download cache and pins may change.
    home, other = (f.system, f.home) if system else (f.home, f.system)
    allowed = ["interface-catalog", "interface-history"]
    allowed.extend(f"apps/{APP}/{v}/interfaces" for v in versions)
    saved = {k: v for k, v in fingerprint(home).items()
             if not any(k == prefix or k.startswith(prefix + "/") for prefix in allowed)}
    return saved, fingerprint(other), fingerprint(f.root / "system-bin"), fingerprint(f.sentinel)


def upgrade(f, target, expected, *, apply=False, system=False, dry_flag=False):
    args = ["upgrade", "--interfaces", *target, "--json"]
    if apply:
        args.append("--yes")
    if dry_flag:
        args.append("--dry-run")
    if system:
        args.append("--system")
    changed = [v for v, status in expected.items() if status == "updated"]
    before = protected(f, changed, system) if apply else f.state()
    code = int("failed" in expected.values())
    result = f.cli(*args, code=code)
    data = json.loads(result.stdout)
    assert data["schema"] == "taffish.interface-upgrade/v1" and data["operation"] == "upgrade-interfaces", data
    assert data["scope"] == ("system" if system else "user") and data["dry_run_p"] is (not apply), data
    assert data["exit_code"] == result.returncode, data
    items = {row["version_id"]: row for row in data["items"]}
    assert len(items) == len(data["items"]) and items.keys() == expected.keys(), data
    counts = dict(total=len(expected), updated=0, current=0, would_update=0, failed=0, skipped=0)
    for version, status in expected.items():
        row = items[version]
        assert row["package_name"] == APP and row["status"] == status, row
        counts[status.replace("-", "_")] += 1
        if status in ("failed", "skipped"):
            assert row["reason"], row
        else:
            assert row["reason"] is None, row
            report = row["interface"]
            assert report["status"] == {"updated": "adopted", "would-update": "would-adopt",
                                        "current": "current"}[status], report
            assert report["source"] == "catalog", report
    assert data["summary"] == counts, data
    if apply:
        assert protected(f, changed, system) == before, args
    else:
        f.unchanged(before)
    trace = f.trace.read_text()
    assert not any(cmd in trace for cmd in ("git clone ", "git fetch ", "git checkout ")), trace
    return items


def selection():
    f = Pair("selection")
    f.publish(2, 2, 1)
    old = fingerprint(f.copies, directory_times=True)
    latest = fingerprint(f.install_root(APP, LATEST), directory_times=True)
    for target, expected in ((EXACT, {OLD: "would-update"}),
                             (ALL, {OLD: "would-update", LATEST: "current"})):
        plan = upgrade(f, target, expected)
        assert plan[OLD]["interface"]["needs_fetch_p"] and plan[OLD]["interface"]["revision"] == 2
    upgrade(f, (artifact(OLD),), {OLD: "would-update"}, dry_flag=True)
    assert catalog.requests() == []
    upgrade(f, (artifact(OLD),), {OLD: "updated"}, apply=True)
    assert catalog.requests() == [f.urls[OLD]] and fingerprint(f.copies, directory_times=True) != old
    active(f, OLD, 2)
    active(f, LATEST, 1)
    upgrade(f, EXACT, {OLD: "current"}, apply=True)
    assert catalog.requests() == [] and fingerprint(f.install_root(APP, LATEST), directory_times=True) == latest


def partial():
    f = Pair("partial")
    f.publish(2, 2, 2)
    bad = f.urls[OLD]
    catalog.serve({bad: f.routes[bad][::-1]})
    upgrade(f, ALL, {OLD: "would-update", LATEST: "would-update"})
    assert catalog.requests() == []
    upgrade(f, ALL, {OLD: "failed", LATEST: "updated"}, apply=True)
    bad_zip = f.cache / "objects" / (f.record(APP, OLD)["interface"]["sha256"] + ".zip")
    assert sorted(catalog.requests()) == sorted(f.urls.values()) and not bad_zip.exists()
    active(f, LATEST, 2)
    good = fingerprint(f.install_root(APP, LATEST), directory_times=True)
    catalog.serve({bad: f.routes[bad]})
    upgrade(f, ALL, {OLD: "updated", LATEST: "current"}, apply=True)
    assert catalog.requests() == [bad] and fingerprint(f.install_root(APP, LATEST), directory_times=True) == good
    active(f, OLD, 2)
    f.cache.rename(f.root / "cache-removed")
    for apply in (False, True):
        upgrade(f, ALL, {OLD: "current", LATEST: "current"}, apply=apply)
        assert catalog.requests() == [] and not f.cache.exists()


def conflicts():
    f = install.Installation("upgrade-conflicts")
    f.install(APP, OLD)
    f.sync()
    forbid_build(f)
    before = f.state()
    for target in ((), (APP,), (APP, "0.1.0"), ("--all",), (*ALL, *EXACT),
                   (artifact(OLD), OLD, "--yes"), (artifact(OLD), LATEST),
                   (*EXACT, "--force"), (*EXACT, "--prune-old"), (*EXACT, "--all"),
                   (*ALL, "--dry-run", "--yes")):
        result = f.cli("upgrade", "--interfaces", *target, code=1)
        message = (result.stderr + result.stdout).lower()
        if "--dry-run" in target:
            assert "--dry-run" in message and "--yes" in message, result
        elif target[:1] == (artifact(OLD),):
            assert "version" in message, result
        else:
            assert "interface" in message, result
        f.unchanged(before)
    upgrade(f, (APP, LATEST), {LATEST: "failed"}, apply=True)
    assert not f.install_root(APP, LATEST).exists() and not f.archive().exists()
    f.manifest(APP, OLD).unlink()
    for apply in (False, True):
        upgrade(f, EXACT, {OLD: "failed"}, apply=apply)
        assert not f.manifest(APP, OLD).exists() and not f.archive().exists()

    # A real package can share its name with another package's pinned command.
    f = install.Fixture("upgrade-artifact-name")
    name, version = "taf-kit-v1-r1", "3-r1"
    f.add("kit", ("1-r1",))
    f.add(name, (version,))
    f.install(name, version)
    before = f.state()
    # Both spellings must reach the installed template, never kit or latest.
    for target in ((name, version), (f"taf-{name}-v{version}",)):
        result = f.cli("upgrade", "--interfaces", *target, "--json", code=1)
        row, = json.loads(result.stdout)["items"]
        assert (row["package_name"], row["version_id"], row["reason"]) == (name, version, "template"), row
    f.cli("upgrade", "--interfaces", name, "--yes", code=1)
    f.unchanged(before)


def unavailable():
    for private in (False, True):
        f = install.Installation("upgrade-" + ("private" if private else "missing"))
        if private:
            f.sync()
            f.cli("install", "--from", str(f.repo))
            assert f.metadata(APP, OLD)["origin_kind"] == "local-project"
        else:
            f.record(APP, OLD)["interface"] = None
            f.save()
            f.install(APP, OLD)
        forbid_build(f)
        for apply in (False, True):
            upgrade(f, EXACT, {OLD: "failed"}, apply=apply)
            upgrade(f, ALL, {OLD: "skipped"}, apply=apply)
        assert not f.copies.exists() and not list(f.cache.rglob("*.zip"))


def scope():
    f = install.Installation("upgrade-scope")
    f.install(APP, OLD)
    catalog.write(f.system / "index/current.json", f.index_path.read_bytes())
    f.cli("install", "--system", *EXACT)
    f.sync()
    f.cli("update", "--system", "--url", str(f.mirror / "index.json"))
    forbid_build(f)
    upgrade(f, ALL, {OLD: "would-update"}, system=True)
    upgrade(f, ALL, {OLD: "updated"}, system=True, apply=True)
    active(f, OLD, 1, home=f.system)
    assert not f.copies.exists() and not f.archive().exists()
    upgrade(f, EXACT, {OLD: "updated"}, apply=True)
    f.check()


def queries():
    f = Pair("queries")
    info, digest = active(f, OLD, 1)
    upgrade(f, EXACT, {OLD: "current"})
    f.publish(2, 2, 1)
    old = f.record(APP, OLD)["interface"]
    recommended = old["members"]["interface.cwl"]["sha256"]

    def read(*args, code=0):
        return json.loads(f.cli(*args, "--json", code=code).stdout)

    def which():
        result = read("which", *EXACT)
        assert result["version_id"] == OLD and result["artifact_name"] == artifact(OLD), result
        view = result["interface"]
        assert view["status"] == "ready" and view["source"] == "catalog" and view["revision"] == 1, view
        assert view["sha256"] == info["interface_sha256"] and view["provenance_sha256"] == digest, view
        assert view["review"] == "verified" and view["profile"] == "help-v1", view
        return view

    def inspection(code):
        data = read("doctor", "hub", artifact(OLD), code=code)
        entry, = (row["inspection"] for row in data["diagnostics"] if row["id"] == "hub_installation")
        assert entry["state"] == "verified", entry
        return entry["interface"], data["diagnostics"]

    before = f.state()
    view = which()
    assert read("info", *EXACT)["interface"] == old
    assert inspection(0)[0] == view
    for command in ("outdated", "upgrade"):
        data = read(command)
        software, = data["items"]
        assert software["status"] == "current" and software["installed_version_id"] == LATEST, software
        entries = {row["version_id"]: row for row in data["interfaces"]}
        assert len(data["interfaces"]) == 2 and set(entries) == {OLD, LATEST}, data
        item = entries[OLD]
        assert item["status"] == "outdated" and item["active"] == view, item
        assert item["name"] == APP and item["artifact_name"] == artifact(OLD), item
        assert item["requires_fetch"] is True and item["cached"] is False, item
        assert item["recommended"] == dict(source="catalog", revision=2, sha256=recommended), item
        other = entries[LATEST]
        assert other["status"] == "current" and other["cached"] is True and other["requires_fetch"] is False
    f.unchanged(before)
    assert catalog.requests() == []

    # An Index recommendation is not eligible when local evidence rejects it.
    origin = f.home / "index/catalog-source.json"
    manifest = f.cache / "manifests" / (f.index["interface_source"]["manifest"]["sha256"] + ".json")
    for path, reason in ((origin, "catalog-source"), (manifest, "manifest")):
        saved = path.with_suffix(".saved")
        path.rename(saved)
        if path == manifest:
            manifest.with_suffix(".rejected").write_text("{}")
        before = f.state()
        for command in ("outdated", "upgrade"):
            rows = read(command)["interfaces"]
            assert {r["version_id"] for r in rows} == {OLD, LATEST}
            for row in rows:
                # Losing trust in the recommendation cannot revoke either
                # installed generation, even when its revision is current.
                assert row["status"] == "invalid" and row["reason"] == reason, row
                assert row["requires_fetch"] is False, row
                assert row["active"] == entries[row["version_id"]]["active"], row
        f.unchanged(before)
        assert not catalog.requests()
        if path == manifest:
            manifest.with_suffix(".rejected").unlink()
        saved.rename(path)

    # Cached downloads and Index records can disappear independently of
    # the installed documents. Neither a lookup nor doctor may recreate them.
    f.cache.rename(f.root / "no-cache")
    before = f.state()
    assert which() == view
    upgrade(f, EXACT, {OLD: "would-update"})
    f.unchanged(before)
    backup = f.root / "no-index"
    f.index_path.rename(backup)
    before = f.state()
    assert which() == view
    offline, diagnostics = inspection(0)
    assert offline == view
    index, = (row for row in diagnostics if row["id"] == "index")
    assert index["status"] == "warning" and index["inspection"]["state"] == "unverified", index
    assert any(issue["code"] == "index-missing" for issue in index["inspection"]["issues"]), index
    f.unchanged(before)
    backup.rename(f.index_path)
    assert catalog.requests() == []
    pointer = json.loads((f.copies / "current.json").read_bytes())
    (f.copies / "generations" / pointer["generation"] / "review.json").write_bytes(b"{}")
    before = f.state()
    bad, diagnostics = inspection(1)
    assert bad["status"] == "invalid" and any(d["id"] == "hub_interface" for d in diagnostics)
    f.unchanged(before)
    assert catalog.requests() == [] and not f.cache.exists()


if __name__ == "__main__":
    case = sys.argv[1]
    {"selection": selection, "partial": partial, "conflicts": conflicts,
     "unavailable": unavailable, "scope": scope, "queries": queries}[case]()
    print("upgrade-interfaces", case, "passed")
