"""Exercise MCP v2 selection and stale evidence with synthetic Apps, offline."""

from contextlib import closing
import importlib
import json
import sys

sys.dont_write_bytecode = True
m = importlib.import_module("mcp-interface")
execution = importlib.import_module("mcp-execution")
boundary = importlib.import_module("catalog-boundary")
catalog = m.fixture.catalog
APP, VERSION = m.APP, m.VERSION
ARTIFACT = f"taf-{APP}-v{VERSION}"
TARGET = dict(target=APP, version=VERSION)
GET = "taffish_get_app_interface"
UPDATE = "taffish_update_index"


def connection(f, mode, *, workspace=None, **options):
    env = {k: v for k, v in f.env.items() if not k.startswith("TAFFISH_MCP_")}
    return closing(execution.Client(workspace or f.root, dict(env, TAFFISH_MCP_MODE=mode, **options)))


def index_pages():
    f = m.fixture.Fixture("mcp-index-pages")
    older, latest = "v1.0-r1", "2.0-r1"
    for name in ("delta", "alpha", "beta"):
        records = {v: dict(name=name, kind="tool", version_id=v,
                           meta={"summary": v}, doc="x" * 5000) for v in (older, latest)}
        if name == "alpha":
            records[older]["meta"]["keywords"] = ["old", "two words"]
            records[latest]["meta"]["keywords"] = []
        if name == "delta":
            records[latest]["meta"]["keywords"] = ["first", "中" * 400]
        f.index["packages"][name] = dict(command={"name": "taf-" + name},
                                         latest=latest, versions=records)
    f.save()
    info, listing = "taffish_get_app_info", "taffish_list_apps"
    with connection(f, "readonly") as c:
        args = dict(target="alpha", version="v" + older)
        full = c.call(info, args)
        assert full["record"]["version_id"] == older and full["package_entry"]["latest"] == latest
        row = c.request("tools/call", dict(name=info, arguments=dict(args, compact=True)))
        brief = row["structuredContent"]
        assert json.loads(row["content"][0]["text"]) == brief
        cli = json.loads(f.cli("info", "alpha", args["version"], "--json", "--compact").stdout)
        assert brief == dict(cli, scope="user", meta={"keywords": ["old", "two words"]})
        assert len(json.dumps(brief)) < 4096
        assert brief["selector"] == args["version"] and brief["version_id"] == older
        assert brief["summary"] == older and brief["latest"] == latest
        current = c.call(info, dict(target="alpha", compact=True))
        assert current["version_id"] == latest and current["meta"] == {"keywords": []}
        for name in ("beta", "delta"):
            assert "meta" not in c.call(info, dict(target=name, compact=True))
        assert c.call(info, dict(target="delta"))["record"]["meta"]["keywords"] == ["first", "中" * 400]
        c.call(info, dict(args, compact="false"), error=True)
        assert c.call(listing, {})["items"] is False  # Legacy empty list.
        assert c.call(listing, {"compact": True})["items"] == []
        complete = c.call(listing, {"mode": "online"})
        assert "offset" not in complete and len(complete["items"]) == 3
        for compact in (True, False):
            opts = dict(mode="index", limit=2, compact=compact, offset=0)
            first = c.call(listing, opts)
            assert first["total"] == 3 and first["nextOffset"] == 2 and first["mode"] == "online"
            last = c.call(listing, dict(opts, offset=first["nextOffset"]))
            assert last["offset"] == 2 and last["nextOffset"] is None
            rows = first["items"] + last["items"]
            assert [r["name"] for r in rows] == ["alpha", "beta", "delta"]
            assert all(r["latest_version_id"] == latest for r in rows)
            assert ("versions" in rows[0]) is not compact
            empty = c.call(listing, dict(opts, offset=4))
            assert empty["items"] == [] and empty["nextOffset"] is None
        for invalid in ({"compact": 1}, {"offset": -1}, {"compact": True, "limit": 0}):
            c.call(listing, invalid, error=True)


def preview(c, selector):
    args = {k: selector[k] for k in ("appRef", "scope", "interfaceSha256", "provenanceSha256")}
    args.update(kind="app", entry="#main", scenario="count", values={"sample_count": 1})
    plan = c.call(execution.PLAN, args)
    assert plan["status"] == "preview_only" and not plan["executionEligible"] and not plan["executed"]
    assert "planId" not in plan and plan["argv"] == [ARTIFACT, "--count", "1"], plan
    for field in ("interfaceSha256", "provenanceSha256", "source", "revision", "review", "reviewSha256", "scope"):
        assert plan[field] == selector[field], (field, plan, selector)
    return args


def selected(c, f, source, revision):
    before = f.state()
    page = c.call(GET, dict(TARGET, entry="#main", limit=1))
    where = c.call("taffish_locate_app", {"target": ARTIFACT})
    cli = json.loads(f.cli("which", APP, VERSION, "--json").stdout)
    active = cli["interface"]
    assert where["interface"] == active and active["status"] == "ready", where
    assert page["appRef"] == where["artifact_name"] == ARTIFACT
    assert active["provenance_sha256"] == page["provenanceSha256"]
    assert active["sha256"] == page["interfaceSha256"]
    assert active["revision"] == page["revision"] == revision
    assert active["source"] == page["source"] == source
    assert active["review"] == page["review"] == ("verified" if source == "catalog" else "not-attested")
    pointer = json.loads((f.copies / "current.json").read_bytes())
    generation = f.copies / "generations" / pointer["generation"]
    assert page["provenanceSha256"] == catalog.digest((generation / "provenance.json").read_bytes())
    review = generation / "review.json"
    assert page["reviewSha256"] == (catalog.digest(review.read_bytes()) if source == "catalog" else None)
    assert page["nextOffset"] == 1 and page["nextCursor"]
    plan = preview(c, page)
    f.unchanged(before)
    assert catalog.requests() == []
    return page, plan


def reject_stale(c, f, page, plan, reason):
    before = f.state()
    pin = {k: page[k] for k in ("interfaceSha256", "provenanceSha256")}
    stale = c.call(GET, dict(TARGET, **pin), error=True)
    assert stale["reason"] == reason, stale
    # A legacy cursor remains tied to its original evidence even if a client
    # does not send the optional provenance pin.
    c.call(GET, dict(TARGET, entry="#main", limit=1, interfaceSha256=pin["interfaceSha256"],
                     queryId=page["queryId"], offset=page["nextOffset"], cursor=page["nextCursor"]), error=True)
    rejected = c.call(execution.PLAN, plan, error=True)
    assert "planId" not in rejected and not rejected.get("executionEligible"), rejected
    f.unchanged(before)
    assert catalog.requests() == []


def recommendations(c, f):
    before = f.state()
    choice = f.record(APP, VERSION)["interface"]
    assert c.call("taffish_get_app_info", TARGET)["record"]["interface"] == choice
    for name, command in (("taffish_check_outdated", "outdated"), ("taffish_plan_upgrade", "upgrade")):
        data = c.call(name, {})
        software, = data["items"]
        assert software["status"] == "current" and data["dry_run_p"], data
        assert data["interfaces"] == json.loads(f.cli(command, "--json").stdout)["interfaces"]
        row, = data["interfaces"]
        assert row["version_id"] == VERSION and row["status"] == "outdated", row
        assert row["active"]["source"] == "bundled" and row["active"]["revision"] == 1, row
        assert row["recommended"] == dict(source="catalog", revision=2,
                                          sha256=choice["members"]["interface.cwl"]["sha256"])
        assert row["requires_fetch"] is True and row["cached"] is False
    skip, = c.call("taffish_plan_install_all", {})["items"]
    assert skip["interface"] is None, skip
    f.unchanged(before)
    assert catalog.requests() == []


def catalog_checks():
    raw = catalog.CWL.read_bytes()
    f = m.fixture.Installation("mcp-catalog-v2", bundled=raw)
    boundary.mock_sites(f, "mcp-v2")
    f.index, f.assets = f.release(1)
    site = catalog.GH_INDEX
    routes = catalog.routes(site, f.index, f.assets)
    catalog.serve(routes)
    manifest = catalog.manifest_url(site, f.index)
    with connection(f, "classic") as classic, connection(f, "readonly") as reader:
        before = f.state()
        reader.call(UPDATE, dict(url=site, syncInterfaceCatalog=True), error=True)
        classic.call(UPDATE, dict(url=site, syncInterfaceCatalog="yes"), error=True)
        f.unchanged(before)
        assert catalog.requests() == []
        for options in ({}, {"syncInterfaceCatalog": False}):
            result = classic.call(UPDATE, dict(url=site, **options))
            assert "interface_catalog" not in result and not f.cache.exists()
            assert catalog.requests() == [site]
            catalog.check_source(f.home, f.index, "github")
        result = classic.call(UPDATE, dict(url=site, syncInterfaceCatalog=True))["interface_catalog"]
        assert result["status"] == "updated" and result["transferred_bytes"] == len(routes[manifest])
        assert catalog.requests() == [site, manifest] and not f.archive().exists()
        before = f.state()
        for client, name in ((reader, "taffish_plan_install"), (classic, "taffish_install_app"),
                             (reader, "taffish_plan_install_all")):
            bulk = name.endswith("_all")
            data = client.call(name, {} if bulk else TARGET)
            assert data["ok"] and data["dry_run_p"], data
            item, = data["items" if bulk else "results"]
            report = item["interface"]
            assert report["status"] == "would_adopt" and report["source"] == "catalog", item
            assert report["revision"] == 1 and report["needs_fetch_p"] is True
        f.unchanged(before)
        assert catalog.requests() == [] and not f.app.exists()
        bulk = json.loads(f.cli("install", "--all", "--json").stdout)
        assert bulk["items"][0]["interface"] == dict(report, status="would-adopt")
        text = f.cli("install", "--all", "--dry-run").stdout
        assert "Would save interface (catalog, revision 1)" in text and "ZIP" in text
        assert catalog.requests() == [] and not f.app.exists()
        actual = classic.call("taffish_install_app", dict(TARGET, dryRun=False))
        installed, = actual["results"]
        assert actual["ok"] and not actual["dry_run_p"] and installed["installed_p"] is True, actual
        receipt = json.loads((f.app / "install.json").read_bytes())
        assert installed["source_commit_verified_p"] is receipt["source_commit_verified"] is True
        assert installed["actual_source_commit"] == receipt["source_commit_actual"] == f.commit
        assert installed["interface"]["status"] == "adopted"
        assert catalog.requests() == [url for url in routes if url.endswith(".zip")]
        f.check(site="github")
        local = reader.call("taffish_list_apps", {"compact": True})
        item, = local["items"]
        assert local["mode"] == "local" and item["version_id"] == VERSION
        assert item["artifact_name"] == ARTIFACT and "install_root" not in item
        first, original_plan = selected(reader, f, "catalog", 1)
        # Same document, same revision, new provenance. The bundled copy has
        # no public review. An old cursor and pinned plan cannot follow it.
        f.record(APP, VERSION)["interface"] = dict(catalog.metadata(raw, "docs/interface.cwl"),
                                                  source="bundled", revision=1)
        catalog.serve({site: catalog.encode(f.index)})
        classic.call(UPDATE, {"url": site})
        assert catalog.requests() == [site]
        f.cli("upgrade", "--interfaces", APP, VERSION, "--yes")
        f.check(source="bundled", raw=raw)
        second, bundled_plan = selected(reader, f, "bundled", 1)
        assert first["interfaceSha256"] == second["interfaceSha256"] == catalog.digest(raw)
        assert first["provenanceSha256"] != second["provenanceSha256"]
        reject_stale(reader, f, first, original_plan, "provenance-changed")
        url = boundary.official_release(f, site, 2)
        recommendations(reader, f)
        f.cli("upgrade", "--interfaces", APP, VERSION, "--yes")
        assert catalog.requests() == [url]
        generation = f.check(site="github")
        third, plan = selected(reader, f, "catalog", 2)
        assert third["interfaceSha256"] == catalog.digest(f.raw) != second["interfaceSha256"]
        reject_stale(reader, f, second, bundled_plan, "interface-changed")
        # An older recommendation cannot replace the active copy on reinstall.
        catalog.serve(routes)
        classic.call(UPDATE, {"url": site})
        assert catalog.requests() == [site]
        before = f.state()
        retry, = reader.call("taffish_plan_install", dict(TARGET, force=True))["results"]
        assert retry["interface"]["reason"] == "downgrade", retry
        assert catalog.requests() == []
        f.unchanged(before)
        (generation / "review.json").write_bytes(b"{}")
        before = f.state()
        damaged = reader.call(GET, TARGET, error=True)
        assert damaged["reason"] == "damaged", damaged
        reader.call(execution.PLAN, plan, error=True)
        f.unchanged(before)
        assert catalog.requests() == []


def frozen_plans():
    # Inspection only. This engine cannot dispatch a container. No approval
    # is created, and all pending records belong to a new private test root.
    f, args = execution.install_tool("example.invalid/echo:" + VERSION, case="mcp-catalog-plans")
    state = f.root / "test-state"
    work = f.root / "workspace"
    state.mkdir(mode=0o700)
    work.mkdir()
    engine = f.root / "docker"
    prefix, _ = execution.STUB.split('elif sys.argv[1] == "run":', 1)
    engine.write_text(prefix + 'else:\n    (root / "unexpected").touch()\n    sys.exit(99)\n')
    engine.chmod(0o700)
    options = dict(TAFFISH_MCP_ENGINE=str(engine), TAFFISH_MCP_IMAGE="a" * 64,
                   TAFFISH_MCP_STATE=str(state), TAFFISH_MCP_RUNNER=str(execution.RUNNER))

    def key(plan):
        assert plan["executionEligible"] and plan["authorizationRequired"] and not plan["executed"], plan
        return {k: plan[k] for k in ("planId", "requestKey")}

    with connection(f, "execute", workspace=work, **options) as c:
        view = c.call(GET, TARGET)
        assert view["source"] == "bundled" and view["review"] == "not-attested"
        pinned = dict(args, provenanceSha256=view["provenanceSha256"])
        pending = c.call(execution.PLAN, pinned)
        original = c.call(execution.PLAN, args)  # Legacy callers still freeze the original evidence.
        receipt = c.call(execution.REVIEW, key(pending))
        assert receipt["executionStatus"] == "awaiting_approval" and receipt["approvalStatus"] == "pending"
        directory = state / pending["planId"]
        saved = (directory / "request.json").read_bytes()
        assert json.loads(saved)["snapshot"]["plan"]["provenance_sha256"] == view["provenanceSha256"]
        raw = (f.root / APP / "docs/interface.cwl").read_bytes()
        record = f.record(APP, VERSION)
        index, assets = catalog.release(1, source_commit=record["source"]["commit"], document=json.loads(raw))
        catalog.version_record(index).update(record)
        f.cli("update", "--url", catalog.offline(f.root / "mirror", index, assets))
        f.cli("upgrade", "--interfaces", APP, VERSION, "--yes")
        new = c.call(GET, TARGET)
        assert new["source"] == "catalog" and new["review"] == "verified", new
        assert new["interfaceSha256"] == view["interfaceSha256"] == catalog.digest(raw)
        assert new["provenanceSha256"] != view["provenanceSha256"]
        c.call(execution.REVIEW, key(original), error=True)
        c.call(execution.REVIEW, key(pending), error=True)
        c.call(execution.START, key(pending), error=True)
        c.call(execution.PLAN, pinned, error=True)
        fresh = c.call(execution.PLAN, dict(args, provenanceSha256=new["provenanceSha256"]))
        assert fresh["planDigest"] != pending["planDigest"] and fresh["authorizationRequired"]
        summary = c.call(execution.SUMMARY, {"planId": fresh["planId"]})
        assert summary["review_sha256"] == new["reviewSha256"]
        assert summary["provenance_sha256"] == new["provenanceSha256"]
        assert fresh["argv"] == pending["argv"] and fresh["program_sha256"] == pending["program_sha256"]
        assert (directory / "request.json").read_bytes() == saved
        assert not (state / original["planId"]).exists() and not (state / fresh["planId"]).exists()
        assert not (directory / "approved").exists() and not (directory / "claimed").exists()
        assert not (f.root / "unexpected").exists()


if __name__ == "__main__":
    index_pages()
    catalog_checks()
    frozen_plans()
    print("MCP catalog selection, sync, evidence and stale queries passed")
