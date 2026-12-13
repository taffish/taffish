"""Read real local installations through the candidate MCP, with no Index or ZIP."""

import importlib
import json
import os
import subprocess
from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "taf-hub"))
fixture = importlib.import_module("install-interface")
APP, VERSION = fixture.APP, fixture.VERSION


def tool_calls(f, name, *calls):
    before = f.state()
    f.env["TAFFISH_MCP_MODE"] = "readonly"
    requests = [{"jsonrpc": "2.0", "method": "initialize", "id": 0, "params": {
        "protocolVersion": "2025-11-25", "capabilities": {},
        "clientInfo": {"name": "interface-check", "version": "1"}}},
        {"jsonrpc": "2.0", "method": "notifications/initialized"}]
    requests.extend({"jsonrpc": "2.0", "id": i, "method": "tools/call",
                     "params": {"name": name, "arguments": args}}
                    for i, args in enumerate(calls, 1))
    result = f.command([os.environ["TAFFISH_MCP_BIN"]], cwd=f.root,
                       request="".join(json.dumps(r) + "\n" for r in requests))
    replies = [json.loads(row) for row in result.stdout.splitlines()]
    assert [r["id"] for r in replies] == list(range(len(calls) + 1)), replies
    assert before == f.state() and not f.trap.exists()
    return [r["result"] for r in replies[1:]]


def query(f, *calls):
    return tool_calls(f, "taffish_get_app_interface", *({"target": APP, **args} for args in calls))


def check_preview(f, view):
    # Use only the pinned identity and selectors returned by the read tool.
    args = {key: view[key] for key in ("appRef", "scope", "interfaceSha256", "entry")}
    args.update(kind="app", scenario=view["scenario"]["key"], values={"sample_count": 0, "quiet": True})
    preview, negative, stale = tool_calls(
        f, "taffish_plan_invocation", args,
        dict(args, values={"sample_count": -1}), dict(args, interfaceSha256="f" * 64))
    assert not preview["isError"], preview
    data = preview["structuredContent"]
    assert data["status"] == "preview_only" and data["executed"] is False, data
    assert data["executionEligible"] is False and "planId" not in data, data
    assert data["interfaceSha256"] == view["interfaceSha256"]
    assert data["argv"] == [view["appRef"], "--count", "0", "--quiet"], data
    assert data["binding"]["effective"] == args["values"]
    assert data["binding"]["results"][0]["kind"] == "stdout"
    invalid = negative["structuredContent"]
    assert invalid["status"] == "invalid" and invalid["argv"] == [], invalid
    assert invalid["diagnostics"][0]["code"] == "rule_failed" and "planId" not in invalid
    assert stale["isError"] and "planId" not in stale["structuredContent"], stale


def check_source(source):
    bundled = fixture.catalog.CWL.read_bytes() if source == "bundled" else None
    f = fixture.Installation("mcp-" + source, bundled=bundled)
    if not bundled:
        f.sync()
    f.install(APP, VERSION)
    generation = f.check(source=source, raw=bundled or f.raw)
    f.index_path.unlink()
    if not bundled:
        f.cache.rename(f.root / "hidden-cache")
    digest = fixture.catalog.digest(bundled or f.raw)
    rows = query(f, {}, {"target": "taf-" + APP, "entry": "main", "scenario": "count"},
                 {"version": VERSION, "entry": "#main", "parameter": "quiet"},
                 {"entry": "main", "limit": 1},
                 {"entry": "main", "offset": 1, "interfaceSha256": digest},
                 {"interfaceSha256": "a" * 64}, {"version": "0.1.0-r2"},
                 {"scenario": "invented"}, {"limit": "2"}, {"scope": "system"})
    for r in rows[:5]:
        assert not r["isError"], r
        data = r["structuredContent"]
        assert data["appRef"] == f"taf-{APP}-v{VERSION}" and data["source"] == source, data
        assert data["interfaceSha256"] == digest and data["commit"] == f.commit
    data = [r["structuredContent"] for r in rows]
    assert data[0]["entries"][0]["id"] == "#main"
    assert data[1]["scenario"]["examples"][0]["values"][0]["value"] == 0
    assert data[1]["rules"][0]["key"] == "nonnegative" and data[1]["results"][0]["kind"] == "stdout"
    assert data[2]["parameter"]["default"] is False
    assert data[3]["nextOffset"] == 1 and data[4]["nextOffset"] is None
    assert data[4]["parameters"][0]["id"] == "quiet"
    assert all(r["isError"] for r in rows[5:]), rows[5:]
    assert data[5]["reason"] == "interface-changed"
    assert data[6]["reason"] == data[9]["reason"] == "not-installed"
    check_preview(f, data[1])
    path = generation / "interface.cwl"
    path.write_bytes(path.read_bytes() + b" ")
    rejected, = query(f, {})
    assert rejected["isError"] and rejected["structuredContent"]["reason"] == "damaged", rejected


def check_private():
    f = fixture.Installation("mcp-private", bundled=fixture.catalog.CWL.read_bytes())
    f.cli("install", "--from", str(f.repo))
    f.index_path.unlink()
    ok, = query(f, {})
    assert not ok["isError"] and ok["structuredContent"]["commit"] is None, ok
    launcher = Path(f.metadata(APP, VERSION)["launcher_file"])
    launcher.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
    rejected, = query(f, {})
    assert rejected["isError"] and rejected["structuredContent"]["reason"] == "installation", rejected


def check_unavailable():
    for reason in ("missing", "template"):
        f = fixture.Installation("mcp-" + reason)
        if reason == "template":
            # Use an unedited scaffold as a local project. Its description
            # can never authorize a call, even if it names the right App.
            folder = f.root / "scaffold"
            folder.mkdir()
            f.cli("new", APP, "--flow", "--version", "0.1.0", "--repo",
                  "https://github.com/taffish/" + APP, cwd=folder)
            f.cli("install", "--from", str(folder / APP))
        else:
            f.install(APP, VERSION)
        result, = query(f, {})
        assert result["isError"] and result["structuredContent"]["reason"] == reason, result
        hint = result["structuredContent"]["next"]
        assert "No typed plan" in hint and "taffish_compile_app_invocation" in hint
        assert hint in result["content"][0]["text"]
        assert ("repair" in hint) == (reason == "missing")


def check_rejected():
    for issue, field, bad in (("unsupported", "taffish:profile", "help-future"),
                              ("invalid", "taffish:baseLanguage", "xx")):
        doc = json.loads(fixture.catalog.CWL.with_name("interface-v1.cwl").read_bytes())
        doc[field] = bad
        f = fixture.Installation("mcp-" + field.split(":")[1], bundled=fixture.catalog.encode(doc))
        f.install(APP, VERSION)
        rejection, = query(f, {})
        body = rejection["structuredContent"]
        assert rejection["isError"] and body["reason"] == "interface", rejection
        assert body["issue"] == issue and body["location"] == "/" + field, body
        assert "interface.cwl" in body["detail"] and "appRef" not in body


def check_unmapped_risk():
    doc = json.loads(fixture.catalog.CWL.with_name("interface-v1.cwl").read_bytes())
    note = ("Purpose: Save the count in an existing state file.\nValue: One state file.\n"
            "If omitted: Leave state unchanged.\nConditions: The file may be modified.\nExample: count.txt")
    doc["inputs"].append(dict(id="state", type="File?", label="State", doc=note,
                              inputBinding=dict(prefix="--state", position=3)))
    doc["taffish:coverage"]["basis"] = "The optional state file may be updated."
    form = doc["taffish:form"]
    form["scenarios"][0]["inputs"].append({"input": "state"})
    form["effects"] = [dict(key="edit", kind="modify", target={"input": "state"},
                            when={"op": "defined", "ref": {"input": "state"}},
                            doc="The selected state file may change.", evidence=["fixture"])]
    raw = fixture.catalog.encode(doc)
    f = fixture.Installation("mcp-risk", bundled=raw)
    f.install(APP, VERSION)
    view, = query(f, {"entry": "main", "scenario": "count"})
    assert not view["isError"], view
    args = dict(kind="app", appRef=view["structuredContent"]["appRef"],
                interfaceSha256=fixture.catalog.digest(raw), entry="#main", scenario="count")
    missing, omitted = tool_calls(f, "taffish_plan_invocation",
                                  dict(args, values={"state": {"class": "File"}}), dict(args, values={}))
    assert not missing["isError"] and not omitted["isError"], (missing, omitted)
    data = missing["structuredContent"]
    assert data["status"] == "needs_resource" and data["argv"] == [], data
    assert not data["executionEligible"] and not data["executed"] and "planId" not in data
    report = data["assessment"]
    assert not report["authorized"] and not report["predict"] and not report["planReady"]
    assert report["risks"] == ["edit"]
    effect, = report["effects"]
    assert effect["condition"] == "active" and effect["target"] is None, effect
    assert omitted["structuredContent"]["binding"]["assessment"]["effects"] == []


def check_custom_scope():
    doc = json.loads(fixture.catalog.CWL.with_name("interface-v1.cwl").read_bytes())
    doc["taffish:form"]["scenarios"][0]["inputs"] = [{"input": "sample_count"}]
    f = fixture.Installation("mcp-custom", bundled=fixture.catalog.encode(doc))
    f.install(APP, VERSION)
    entry, = query(f, {"entry": "#main"})
    view = entry["structuredContent"]
    assert "scenarios[].key" in view["notice"]
    args = dict(kind="app", appRef=view["appRef"], interfaceSha256=view["interfaceSha256"],
                entry=view["entry"], scenario=view["scenarios"][0]["key"], values={"quiet": True})
    custom, wrong = tool_calls(f, "taffish_plan_invocation", args, dict(args, inputs=[]))
    result = custom["structuredContent"]
    assert not custom["isError"] and result["status"] == "unsupported", result
    assert result["assessment"]["scope"] == "custom" and "Outside this scenario" in result["notice"]
    assert result["argv"] == [] and not result["executionEligible"] and "planId" not in result
    assert wrong["isError"] and "values" in wrong["structuredContent"]["error"]["message"]


def check_frozen():
    doc = json.loads(fixture.catalog.CWL.with_name("interface-v1.cwl").read_bytes())
    # Only the parameter detail (not its summary) needs multiple fragments.
    note = doc["inputs"][1]["doc"] + ' "π\\中文" ' * 1100
    doc["inputs"][1]["doc"] = note
    raw = fixture.catalog.encode(doc)
    digest = fixture.catalog.digest(raw)
    f = fixture.Installation("mcp-frozen", bundled=raw)
    f.install(APP, VERSION)
    f.check(source="bundled", raw=raw)
    meta, use = query(f, {}, {"entry": "main", "scenario": "count"})
    head = meta["structuredContent"]
    assert head["app"]["appName"] == APP and head["profile"] == "help-v1"
    assert "entries[].id" in head["notice"] and "target" in head["notice"]
    assert head["baseLanguage"] == "en" and head["review"] == "not-attested"
    view = use["structuredContent"]
    assert view["entryInfo"]["dispatch"] == "program" and view["results"][0]["key"] == "text"
    assert view["defaultLexemes"] == {"sample_count": "1"} and view["effects"] == []
    args = dict(kind="app", appRef=view["appRef"], interfaceSha256=digest,
                entry="#main", scenario="count", values={"sample_count": 0, "quiet": True})
    good, bad, partial, spoof = tool_calls(
        f, "taffish_plan_invocation", args, dict(args, values={"sample_count": -1}),
        dict(args, context={"complete": False}), dict(args, context={"lexemes": {}}))
    result = good["structuredContent"]
    assert not good["isError"] and not result["executionEligible"], result
    report = result["binding"]["assessment"]
    assert report["words"] == ["taf-" + APP, "--count", "0", "--quiet"]
    assert report["results"] == ["text"] and report["authorized"] is False
    implicit = dict(args)
    del implicit["entry"]
    selected, = tool_calls(f, "taffish_plan_invocation", implicit)
    assert selected["structuredContent"]["binding"]["assessment"]["words"] == report["words"]
    for row in (bad, partial):
        assert not row["isError"] and not row["structuredContent"]["executionEligible"], row
        assert row["structuredContent"]["argv"] == [] and "planId" not in row["structuredContent"]
    assert bad["structuredContent"]["assessment"]["invalid"]
    assert not partial["structuredContent"]["assessment"]["complete"]
    assert spoof["isError"]
    before = f.state()
    with subprocess.Popen([os.environ["TAFFISH_MCP_BIN"]], cwd=f.root, env=f.env, text=True,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
        def page(n, **kwargs):
            msg = {"jsonrpc": "2.0", "id": n, "method": "tools/call",
                   "params": {"name": "taffish_get_app_interface",
                              "arguments": dict(target=APP, entry="#main", limit=1, **kwargs)}}
            proc.stdin.write(json.dumps(msg) + "\n")
            proc.stdin.flush()
            return json.loads(proc.stdout.readline())["result"]
        first = page(1)["structuredContent"]
        follow = dict(offset=first["nextOffset"], cursor=first["nextCursor"], interfaceSha256=digest)
        other = page(2)["structuredContent"]
        assert first["queryId"] != other["queryId"] and first["nextCursor"] != other["nextCursor"]
        assert page(3, **follow, queryId=other["queryId"])["isError"]
        assert page(4, **follow, query="quiet")["isError"]
        assert page(5, offset=1, interfaceSha256=digest)["isError"]
        mistaken = page(6, parameter="sample_count", queryId=first["queryId"])
        assert mistaken["isError"] and "omit queryId" in mistaken["content"][0]["text"]
        assert "nextCursor" in mistaken["structuredContent"]["error"]["message"]
        assert page(7, **dict(follow, cursor="unissued"))["isError"]
        last = page(8, **follow, queryId=first["queryId"])["structuredContent"]
        assert last["queryId"] == first["queryId"]
        assert last["parameters"][0]["id"] == "quiet" and last["nextCursor"] is None
        # A legacy cursor-only client still follows its original chain.
        legacy = page(9, **dict(follow, cursor=other["nextCursor"]))["structuredContent"]
        assert legacy["queryId"] == other["queryId"] and legacy["parameters"] == last["parameters"]
        parts, continuation = [], {}
        for n in range(10, 30):
            result = page(n, parameter="quiet", **continuation)
            assert not result["isError"] and len(result["content"][0]["text"].encode()) <= 16384
            chunk = result["structuredContent"]
            assert chunk["status"] == "fragment" and chunk["part"] == sum(map(len, parts))
            if not parts:
                frame, chain = chunk["frameSha256"], chunk["queryId"]
            assert (chunk["frameSha256"], chunk["queryId"]) == (frame, chain)
            parts.append(chunk["fragment"])
            if chunk["nextCursor"] is None:
                break
            continuation = dict(queryId=chain, offset=chunk["nextOffset"],
                                cursor=chunk["nextCursor"], interfaceSha256=digest)
        data = "".join(parts).encode()
        assert len(parts) > 1 and len(data) == chunk["frameBytes"] and fixture.catalog.digest(data) == frame
        assert json.loads(data)["parameter"]["doc"] == note
        proc.stdin.close()
        assert proc.wait(timeout=20) == 0
    # An identical first page in another session must not revive a foreign cursor.
    selection = dict(entry="#main", limit=1)
    fresh, stale = query(f, selection, dict(selection, **follow))
    assert fresh["structuredContent"]["queryId"] != first["queryId"] and stale["isError"]
    assert before == f.state() and not f.trap.exists()


if __name__ == "__main__":
    check_custom_scope()
    check_unmapped_risk()
    check_frozen()
    check_rejected()
    check_source("bundled")
    check_source("catalog")
    check_private()
    check_unavailable()
    print("MCP installed interface: bundled, catalog, private, unavailable, tamper and preview checks passed")
