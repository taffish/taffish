"""Read installed interfaces and version-matched wrapper previews offline."""

import importlib
import json
import os
import shutil
import subprocess
from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "taf-hub"))
fixture = importlib.import_module("install-interface")
APP, VERSION = fixture.APP, fixture.VERSION


def tool_calls(f, name, *calls, mode="readonly"):
    before = f.state()
    f.env["TAFFISH_MCP_MODE"] = mode
    requests = [{"jsonrpc": "2.0", "method": "initialize", "id": 0, "params": {
        "protocolVersion": "2025-11-25", "capabilities": {},
        "clientInfo": {"name": "interface-check", "version": "1"}}},
        {"jsonrpc": "2.0", "method": "notifications/initialized"}]
    requests.extend({"jsonrpc": "2.0", "id": i, "method": "tools/call",
                     "params": {"name": name, "arguments": args}}
                    for i, args in enumerate(calls, 1))
    result = f.command([os.environ["TAFFISH_MCP_BIN"]], cwd=f.root,
                       request="".join(json.dumps(r) + "\n" for r in requests))
    assert not result.stderr, result.stderr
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
    assert data["binding"]["diagnostics"] == [] and data["binding"]["assessment"]["effects"] == []
    invalid = negative["structuredContent"]
    assert invalid["status"] == "invalid" and invalid["argv"] == [], invalid
    note = invalid["diagnostics"][0]
    assert note["code"] == "invalid" and note["rule"] == "nonnegative", note
    assert invalid["assessment"]["invalid"] and "planId" not in invalid
    assert invalid["assessment"]["effects"] == []
    assert stale["isError"] and "planId" not in stale["structuredContent"], stale


def check_source(source):
    bundled = fixture.catalog.CWL.read_bytes() if source == "bundled" else None
    f = fixture.Installation("mcp-" + source, bundled=bundled)
    if source == "bundled":
        normal = f.env
        f.env = dict(normal, TMPDIR=str(f.root / "no scratch"))
        missing, = query(f, {})
        assert missing["structuredContent"]["reason"] == "not-installed", missing
        # An unsafe root must not turn into an absence or an offer to reinstall.
        apps = f.home / "apps"
        apps.symlink_to(f.sentinel, target_is_directory=True)
        try:
            for row in query(f, {}, {"target": "custom-command"}):
                data = row["structuredContent"]
                assert row["isError"] and data["status"] == "unavailable", row
                assert data["reason"] == "inspection-failed" and "read access" in data["next"]
        finally:
            apps.unlink()
            f.env = normal
    if not bundled:
        f.sync()
    f.install(APP, VERSION)
    generation = f.check(source=source, raw=bundled or f.raw)
    f.index_path.unlink()
    if not bundled:
        f.cache.rename(f.root / "hidden-cache")
    # Missing TMPDIR also fails for privileged test runners. The installation,
    # catalog and network are all out of bounds for scratch storage.
    f.env["TMPDIR"] = str(f.root / "no scratch")
    digest = fixture.catalog.digest(bundled or f.raw)
    rows = query(f, {}, {"target": "taf-" + APP, "entry": "main", "scenario": "count"},
                 {"version": VERSION, "entry": "#main", "parameter": "quiet"},
                 {"entry": "main", "limit": 1},
                 {"entry": "main", "offset": 1, "interfaceSha256": digest},
                 {"interfaceSha256": "a" * 64}, {"version": "0.1.0-r2"},
                 {"scenario": "invented"}, {"limit": "2"}, {"scope": "system"})
    for r in rows[:4]:
        assert not r["isError"], r
        data = r["structuredContent"]
        assert data["appRef"] == f"taf-{APP}-v{VERSION}" and data["source"] == source, data
        assert data["interfaceSha256"] == digest and data["commit"] == f.commit
    data = [r["structuredContent"] for r in rows]
    assert data[0]["entries"][0]["id"] == "#main"
    assert data[1]["scenario"]["examples"][0]["values"][0]["value"] == 0
    assert data[1]["rules"][0]["key"] == "nonnegative" and data[1]["results"][0]["kind"] == "stdout"
    assert data[2]["parameter"]["default"] is False
    assert data[3]["nextOffset"] == 1 and data[3]["nextCursor"]
    assert all(r["isError"] for r in rows[4:]), rows[4:]
    assert "cursor" in rows[4]["content"][0]["text"]
    nav, param, scene, small, large, invalid = query(
        f, {"compact": True},
        dict(version=VERSION, entry="#main", parameter="quiet", compact=True),
        dict(target="taf-" + APP, entry="main", scenario="count", compact=True, pageBytes=16384),
        {"pageBytes": 2047}, {"pageBytes": 16385}, {"compact": 1})
    for page, full in ((nav, data[0]), (param, data[2])):
        summary = page["structuredContent"]
        assert not page["isError"] and summary["compact"] and "omitted" in summary["notice"]
        assert all(summary[k] == full[k] for k in ("appRef", "app", "profile", "revision",
                                                    "scope", "interfaceSha256",
                                                    "provenanceSha256", "commit", "review"))
        assert summary["app"]["version"] == VERSION and summary["app"]["command"] == "taf-" + APP
        assert "rules" not in summary and "entryBasis" not in summary
    assert nav["structuredContent"]["entries"] == data[0]["entries"]
    assert param["structuredContent"]["parameter"] == data[2]["parameter"]
    assert all(scene["structuredContent"][k] == data[1][k] for k in ("scenario", "rules", "results"))
    assert all(r["isError"] for r in (small, large, invalid))
    # Follow the parameter-only notice using the same pinned installation.
    detail = data[2]
    assert detail["profile"] == "help-v1" and "scenario" not in detail and "scenarios" not in detail
    assert "scenario.inputs" not in detail["notice"]
    assert all(k in detail["notice"] for k in ("taffish_get_app_interface", "interfaceSha256",
                                               "entry", "Omit parameter", "scenarios[].key"))
    selection = {key: detail[key] for key in ("scope", "interfaceSha256", "entry")}
    selection["version"] = VERSION
    listing, = query(f, selection)
    scenario = listing["structuredContent"]["scenarios"][0]["key"]
    both, = query(f, dict(selection, scenario=scenario, parameter=detail["parameterId"]))
    combined = both["structuredContent"]
    assert combined["parameter"] == detail["parameter"] and combined["scenario"]["key"] == scenario
    for page in (data[1], combined):
        assert page["profile"] == "help-v1"
        assert all(w in page["notice"] for w in ("scenario.inputs", "inputScope", "closed", "open", "common", "rules"))
    assert data[5]["reason"] == "interface-changed"
    assert data[6]["reason"] == data[9]["reason"] == "not-installed"
    check_preview(f, data[1])
    assert not Path(f.env["TMPDIR"]).exists()
    if os.geteuid() != 0:
        pointer = f.copies / "current.json"
        mode = pointer.stat().st_mode
        before = f.state()
        try:
            pointer.chmod(0)
            # The fixture cannot fingerprint an unreadable file either.
            # Compare the installation before and after restoring its mode.
            if not os.access(pointer, os.R_OK):
                request = {"jsonrpc": "2.0", "id": 1, "method": "tools/call",
                           "params": {"name": "taffish_get_app_interface", "arguments": {"target": APP}}}
                result = f.command([os.environ["TAFFISH_MCP_BIN"]], cwd=f.root,
                                   request=json.dumps(request) + "\n")
                data = json.loads(result.stdout)["result"]["structuredContent"]
                assert (data["status"], data["reason"]) == ("unavailable", "inspection-failed"), data
        finally:
            pointer.chmod(mode)
        assert f.state() == before and not f.trap.exists()
    path = generation / "interface.cwl"
    path.write_bytes(path.read_bytes() + b" ")
    rejected, = query(f, {})
    assert rejected["isError"] and rejected["structuredContent"]["reason"] == "damaged", rejected


def check_install_evidence():
    f = fixture.Installation("mcp-receipt", bundled=fixture.catalog.CWL.read_bytes())
    alias = "taf-custom"
    for name in ("taffish.toml", "docs/interface.cwl"):
        path = f.repo / name
        path.write_text(path.read_text().replace("taf-" + APP, alias))
    f.cli("install", "--from", str(f.repo))
    f.index_path.unlink()
    f.env["TMPDIR"] = str(f.root / "no scratch")
    receipt = f.app / "install.json"
    original, mode = receipt.read_bytes(), receipt.stat().st_mode
    names = [{"target": APP, "version": VERSION}, {"target": alias},
             {"target": alias + "-v" + VERSION}]

    def lookup(expected, *, readable=True):
        calls = names.copy()
        if readable:
            calls.extend([{"target": "unrelated"}, {"target": APP, "version": "9.9.9-r1"}])
        for tool in ("taffish_get_app_interface", "taffish_locate_app"):
            for i, row in enumerate(tool_calls(f, tool, *calls)):
                reason = expected if i < len(names) else "not-installed"
                data = row["structuredContent"]
                assert row["isError"] == bool(reason), row
                if not reason:
                    assert data.get("appRef", data.get("artifact_name")) == names[2]["target"], row
                elif tool == "taffish_get_app_interface":
                    assert data["reason"] == reason, row
                else:
                    assert data["error"]["kind"] == "business-error", row
                    message = data["error"]["message"]
                    marker = {"not-installed": "not installed", "installation": "invalid installation"}
                    assert marker.get(reason, reason) in message, row

    lookup(None)
    receipt.write_bytes(b"{")
    lookup("installation")
    receipt.unlink()
    lookup("installation")
    receipt.write_bytes(original)
    state = f.state
    before = state()
    try:
        receipt.chmod(0)
        if not os.access(receipt, os.R_OK):
            f.state = lambda: None  # Compare after restoring the read permission.
            lookup("inspection-failed", readable=False)
    finally:
        receipt.chmod(mode)
        f.state = state
    assert before == state()
    lookup(None)


def check_private():
    f = fixture.Installation("mcp-private", bundled=fixture.catalog.CWL.read_bytes())
    f.cli("install", "--from", str(f.repo))
    # A same-name, same-version public entry is not a receipt for a private copy.
    record = f.record(APP, VERSION)
    record["repository_url"] = f.index["packages"][APP]["repository_url"] = "https://example.invalid/other/" + APP
    record["source"] = {"commit": "a" * 40}
    f.save()
    for tool in ("taffish_inspect_app", "taffish_summarize_app_usage"):
        result, = tool_calls(f, tool, {"target": APP})
        assert not result["isError"] and result["structuredContent"]["help"]["text"], result
        trust = result["structuredContent"]["trust"]
        assert trust["source_commit"] is None, trust
        assert trust["origin_kind"] == "local-project" and trust["source_commit_verified"] is False, trust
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
        f.env["TMPDIR"] = str(f.root / "no scratch")
        result, = query(f, {})
        assert result["isError"] and result["structuredContent"]["reason"] == reason, result
        hint = result["structuredContent"]["next"]
        assert "No typed plan" in hint and "taffish_compile_app_invocation" in hint
        assert hint in result["content"][0]["text"]
        assert "repair" not in hint
        if reason == "missing":
            assert all(k in hint for k in ("taffish_check_outdated", "taf upgrade --interfaces",
                                            "scope", "--system", "--dry-run",
                                            "selector", "version_id", "vv1.2.3-r1")), hint
            # Private staging is not a published generation. A lost pointer
            # with real remnants is still damage, even with no temp storage.
            generations = f.copies / "generations"
            (generations / "taf-update-12345678").mkdir(parents=True)
            staged, = query(f, {})
            assert staged["structuredContent"]["reason"] == "missing", staged
            (generations / "orphan").mkdir()
            orphan, = query(f, {})
            assert orphan["structuredContent"]["reason"] == "damaged", orphan
            for name in ("taffish_inspect_app", "taffish_summarize_app_usage"):
                full, zero, bad = tool_calls(f, name, {"target": APP}, {"target": APP, "helpMaxBytes": 0},
                                             {"target": APP, "helpMaxBytes": -1})
                size = len(full["structuredContent"]["help"]["text"].encode())
                assert size > 0
                help_data = zero["structuredContent"]["help"]
                assert (help_data["text"], help_data["bytes"], help_data["truncated_p"]) == ("", size, True)
                assert bad["isError"] and "helpMaxBytes" in bad["structuredContent"]["error"]["message"]


def check_wrapper_versions():
    f = fixture.Installation("mcp-versions")
    name, old, latest = "preview-demo", "1.0.0-r1", "2.0.0-r1"
    alias = "taf-" + name
    artifact = alias + "-v" + old
    f.source_text = lambda app, version: f"<shell>\necho {version} ::*CMD*::\n"
    f.add(name, (old, latest))
    f.index["commands"][alias] = dict(package=name, version=latest)
    f.save()
    f.cli("install", name, old)  # Install only. Never execute the launcher.
    source = f.install_root(name, old) / "source"
    commit = f.record(name, old)["source"]["commit"]
    bare, pinned = dict(target=name), dict(target=name, version=old)
    newer = dict(target=name, version=latest)

    def success(reply):
        assert not reply["isError"], reply
        return reply["structuredContent"]

    resolved, = tool_calls(f, "taffish_resolve_app", bare)
    inspected, = tool_calls(f, "taffish_inspect_app", dict(bare, includeSource=True))
    details = success(inspected)
    for descriptor in (success(resolved), details["resolve"]):
        assert descriptor["index"]["version_id"] == descriptor["install"]["which"]["version_id"] == old
        assert descriptor["index"]["artifact_name"] == artifact
    assert details["source"]["text"].splitlines() == f.source_text(name, old).splitlines()
    assert details["trust"]["source_commit"] == commit
    summary, other = tool_calls(f, "taffish_summarize_app_usage", bare, newer)
    usage = success(summary)
    assert usage["installed_p"] and usage["version_id"] == old and usage["recommended_command"] == artifact
    assert usage["trust"]["source_commit"] == commit and usage["trust"]["source_commit_verified"]
    assert usage["help"]["text"] == details["help"]["text"]
    assert usage["help"]["text"].splitlines() == (source / "docs/help.md").read_text(encoding="utf-8").splitlines()
    assert not success(other)["installed_p"] and success(other)["version_id"] == latest
    assert success(other)["main_analysis"]["status"] == "unavailable"
    assert not success(other)["trust"]["source_commit_verified"]

    def check_old(reply):
        preview = success(reply)
        assert preview["command_name"] == artifact and preview["executed"] is False, preview
        assert Path(preview["path"]).resolve() == source / "src/main.taf", preview
        assert f"echo {old} {artifact}" in preview["shell"], preview

    compile_tool = "taffish_compile_app_invocation"
    by_name, by_alias, absent = tool_calls(f, compile_tool, bare, dict(target=alias), newer)
    check_old(by_name)
    check_old(by_alias)
    assert absent["isError"] and "shell" not in absent["structuredContent"], absent
    assert "args" not in absent["structuredContent"], absent

    # Even an exact version cannot borrow an unrelated commit's trust record.
    f.record(name, old)["source"]["commit"] = "0" * len(commit)
    f.save()
    conflict, = tool_calls(f, compile_tool, pinned)
    assert conflict["isError"] and "conflict" in conflict["structuredContent"]["error"]["message"], conflict
    f.record(name, old)["source"]["commit"] = commit
    f.save()
    f.cli("install", name, latest)
    for tool in ("taffish_resolve_app", "taffish_inspect_app", "taffish_summarize_app_usage", compile_tool):
        result, = tool_calls(f, tool, bare)
        assert result["isError"], (tool, result)
        message = result["structuredContent"]["error"]["message"].lower()
        assert any(word in message for word in ("multiple", "ambiguous", "version")), message
    explicit, exact, current = tool_calls(f, compile_tool, pinned, dict(target=artifact), dict(target=alias))
    check_old(explicit)
    check_old(exact)
    assert success(current)["command_name"] == alias + "-v" + latest, current

    # Here the leading v belongs to the version itself, not to a user-supplied tag.
    name, version = "prefixed-demo", "v1.2.3-r1"
    alias = "taf-" + name
    artifact = alias + "-v" + version
    f.add(name, (version,))
    f.index["commands"][alias] = dict(package=name, version=version)
    f.save()
    f.cli("install", name)
    for row in tool_calls(f, compile_tool, *({"target": target} for target in (name, alias, artifact))):
        preview = success(row)
        assert preview["command_name"] == artifact and preview["executed"] is False
        assert f"echo {version} {artifact}" in preview["shell"]


def check_wrapper_args():
    f = fixture.Installation("mcp-args")
    required = "positional-demo"
    f.source_text = lambda app, version: "<shell>\necho [::$1::]\n"
    f.add(required, (VERSION,))
    for target in (APP, required):
        f.cli("install", target, VERSION)
        calls = [dict(target=target, **params) for params in ({}, {"args": []}, {"args": [""]}, {"args": ["x"]})]
        replies = tool_calls(f, "taffish_compile_app_invocation", *calls)
        for request, reply in zip(calls, replies):
            words = request.get("args", [])
            body = reply["structuredContent"]
            compiled = target != required or bool(words)
            assert reply["isError"] is False and body["args"] == words, (request, reply)
            assert body["ok"] is compiled and body["compiled"] is compiled, reply
            assert body["executed"] is False and body["app_option_validity"] == "unknown", reply
            if not compiled:
                assert "$1" in body["error"]["message"] and "shell" not in body, reply
            elif target == required:
                assert f"echo [{words[0]}]" in body["shell"], reply


def check_installed_main():
    f = fixture.Installation("mcp-main")
    project = shutil.copytree(f.repo, f.root / "custom-main", ignore=shutil.ignore_patterns(".git"))
    config = project / "taffish.toml"
    config.write_text(config.read_text(encoding="utf-8").replace("src/main.taf", "src/custom.taf"),
                      encoding="utf-8")
    # Keep the default file present so success alone cannot hide a wrong entry.
    main = project / "src/custom.taf"
    main.write_text("<shell>\necho CUSTOM=::*CPUS*::\n", encoding="utf-8")
    record = f.record(APP, VERSION)
    del record["paths"]
    record["source"] = {"local_path": str(project)}
    f.save()
    f.cli("install", APP)
    expected = f.command([os.environ["TAFFISH_BIN"], str(main)], cwd=project).stdout.splitlines()[-1]
    assert expected.startswith("echo CUSTOM=") and int(expected.split("=")[1]) > 0
    request = {"target": APP}
    inspected, = tool_calls(f, "taffish_inspect_app", dict(request, includeSource=True))
    assert not inspected["isError"], inspected
    assert "CUSTOM=" in inspected["structuredContent"]["source"]["text"], inspected["structuredContent"]["source"]
    tool = "taffish_compile_app_invocation"
    compiled, = tool_calls(f, tool, request)
    assert not compiled["isError"], compiled
    preview = compiled["structuredContent"]
    assert expected in preview["shell"].splitlines() and preview["executed"] is False
    assert Path(preview["path"]).name == "custom.taf"
    record["paths"] = {"main": "src/main.taf"}
    f.save()
    conflict, = tool_calls(f, tool, request)
    assert conflict["isError"] and "shell" not in conflict["structuredContent"], conflict

    # The Index cannot justify switching a previously frozen entry point.
    installed = f.install_root(APP, VERSION) / "source/taffish.toml"
    installed.write_text(installed.read_text(encoding="utf-8").replace("src/custom.taf", "src/main.taf"),
                         encoding="utf-8")
    drift, = tool_calls(f, tool, request)
    assert drift["isError"] and "snapshot" in drift["structuredContent"]["error"]["message"], drift


def check_rejected():
    cases = [("unsupported", "taffish:profile", f"help-v1-draft{i}") for i in range(2, 6)]
    cases.extend([("unsupported", "taffish:profile", "help-future"),
                  ("invalid", "taffish:baseLanguage", "xx")])
    for n, (issue, field, bad) in enumerate(cases):
        doc = json.loads(fixture.catalog.CWL.read_bytes())
        doc[field] = bad
        raw = fixture.catalog.encode(doc)
        f = fixture.Installation(f"mcp-rejected-{n}", bundled=raw)
        f.install(APP, VERSION)
        rejection, = query(f, {})
        body = rejection["structuredContent"]
        assert rejection["isError"] and body["reason"] == "interface", rejection
        assert body["issue"] == issue and body["location"] == "/" + field, body
        assert "interface.cwl" in body["detail"] and "appRef" not in body
        if issue == "unsupported":
            assert "Only help-v1" in body["next"], body
        plan, = tool_calls(f, "taffish_plan_invocation",
                           dict(kind="app", appRef=f"taf-{APP}-v{VERSION}",
                                interfaceSha256=fixture.catalog.digest(raw),
                                entry="#main", scenario="count", values={"quiet": True}))
        assert plan["isError"] and "unavailable" in plan["content"][0]["text"], plan
        for reply in (body, plan["structuredContent"]):
            assert not reply.get("executionEligible")
            assert not set(reply).intersection(("planId", "argv", "binding", "entries", "scenario"))


def check_unmapped_risk():
    doc = json.loads(fixture.catalog.CWL.read_bytes())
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
    doc = json.loads(fixture.catalog.CWL.read_bytes())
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

    scenario = doc["taffish:form"]["scenarios"][0]
    scenario["inputScope"] = "open"
    doc["taffish:coverage"]["gaps"] = [dict(key="unknown", area="scope", impact="review",
                                              uses=["count"], doc="Review additional inputs.")]
    other = fixture.Installation("mcp-open", bundled=fixture.catalog.encode(doc))
    other.install(APP, VERSION)
    detail, = query(other, {"scenario": "count"})
    page = detail["structuredContent"]
    assert page["scenario"]["inputScope"] == "open" and "unresolved" in page["notice"]
    uncertain, = tool_calls(other, "taffish_plan_invocation", dict(args, interfaceSha256=page["interfaceSha256"]))
    data = uncertain["structuredContent"]
    assert data["assessment"]["scope"] == "unconfirmed" and data["assessment"]["outside"] == ["quiet"], data
    assert data["argv"] == [] and not data["executionEligible"] and "planId" not in data


def check_frozen():
    doc = json.loads(fixture.catalog.CWL.read_bytes())
    quiet = "q" * 513
    doc["inputs"][1]["id"] = quiet
    doc["taffish:form"]["scenarios"][0]["inputs"][1]["input"] = quiet
    # Only the parameter detail (not its summary) needs multiple fragments.
    note = doc["inputs"][1]["doc"] + ' "π\\中文" ' * 1100
    doc["inputs"][1]["doc"] = note
    raw = fixture.catalog.encode(doc)
    digest = fixture.catalog.digest(raw)
    f = fixture.Installation("mcp-frozen", bundled=raw)
    f.install(APP, VERSION)
    f.check(source="bundled", raw=raw)
    f.env["TMPDIR"] = str(f.root / "no scratch")
    meta, use = query(f, {}, {"entry": "main", "scenario": "count"})
    head = meta["structuredContent"]
    assert head["app"]["appName"] == APP and head["profile"] == "help-v1"
    assert "entries[].id" in head["notice"] and "target" in head["notice"]
    assert head["baseLanguage"] == "en" and head["review"] == "not-attested"
    view = use["structuredContent"]
    assert view["entryInfo"]["dispatch"] == "program" and view["results"][0]["key"] == "text"
    assert view["defaultLexemes"] == {"sample_count": "1"} and view["effects"] == []
    args = dict(kind="app", appRef=view["appRef"], interfaceSha256=digest,
                entry="#main", scenario="count", values={"sample_count": 0, quiet: True})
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
        assert page(70, **follow, compact=True)["isError"]
        assert page(71, **follow, pageBytes=2048)["isError"]
        last = page(8, **follow, queryId=first["queryId"])["structuredContent"]
        assert last["queryId"] == first["queryId"]
        selected_id = last["parameters"][0]["id"]
        assert selected_id == quiet and last["nextCursor"] is None
        # A legacy cursor-only client still follows its original chain.
        legacy = page(9, **dict(follow, cursor=other["nextCursor"]))["structuredContent"]
        assert legacy["queryId"] == other["queryId"] and legacy["parameters"] == last["parameters"]
        parts, continuation = [], {}
        for n in range(10, 30):
            result = page(n, parameter=selected_id, **continuation)
            assert not result["isError"] and len(result["content"][0]["text"].encode()) <= 16384
            chunk = result["structuredContent"]
            assert chunk["status"] == "fragment" and chunk["part"] == sum(map(len, parts))
            assert chunk["provenanceSha256"] == head["provenanceSha256"]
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
        detail = json.loads(data)
        assert detail["parameterId"] == detail["parameter"]["id"] == selected_id
        assert detail["parameter"]["doc"] == note
        # A narrow client must be able to recover even a JSON-escaped definition.
        for compact in (False, True):
            parts, continuation = [], {}
            for n in range(100, 240):
                reply = page(n, parameter=selected_id, compact=compact, pageBytes=2048, **continuation)
                text = reply["content"][0]["text"]
                chunk = reply["structuredContent"]
                assert not reply["isError"] and json.loads(text) == chunk and len(text.encode()) <= 2048
                assert chunk["part"] == sum(map(len, parts)) and chunk["fragment"]
                parts.append(chunk["fragment"])
                if chunk["nextCursor"] is None:
                    break
                continuation = dict(queryId=chunk["queryId"], offset=chunk["nextOffset"],
                                    cursor=chunk["nextCursor"], interfaceSha256=digest)
            assert chunk["nextCursor"] is None and len(parts) > 1
            frame = "".join(parts).encode()
            assert fixture.catalog.digest(frame) == chunk["frameSha256"]
            assert json.loads(frame)["parameter"] == detail["parameter"]
        proc.stdin.close()
        assert proc.wait(timeout=20) == 0
    # An identical first page in another session must not revive a foreign cursor.
    selection = dict(entry="#main", limit=1)
    fresh, stale = query(f, selection, dict(selection, **follow))
    assert fresh["structuredContent"]["queryId"] != first["queryId"] and stale["isError"]
    assert before == f.state() and not f.trap.exists()


if __name__ == "__main__":
    check_wrapper_versions()
    check_wrapper_args()
    check_installed_main()
    check_custom_scope()
    check_unmapped_risk()
    check_frozen()
    check_rejected()
    check_source("bundled")
    check_source("catalog")
    check_install_evidence()
    check_private()
    check_unavailable()
    print("MCP installed interface: bundled, catalog, private, unavailable, tamper and preview checks passed")
