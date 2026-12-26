"""Exercise MCP App, file and Flow previews in temporary workspaces, without a runner."""

import hashlib
import importlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile


sys.dont_write_bytecode = True
interface = importlib.import_module("mcp-interface")
MCP = Path(os.environ["TAFFISH_MCP_BIN"]).absolute()
SOURCE = """ARGS
<(--/-n)name>
World

RUN
<shell>
echo "hello ::name::" > greeting.txt
"""
ARGS = ["--name", "Ada Lovelace"]
PLAN = "taffish_plan_invocation"
FLOW = "mcpdemo"


def exchange(workspace, *calls, mode=None):
    env = dict(os.environ, TAFFISH_USER_HOME=str(workspace / "user"),
               TAFFISH_SYSTEM_HOME=str(workspace / "system"), TAFFISH_CONFIG="")
    env.pop("TAFFISH_MCP_RUNNER", None)
    env.pop("TAFFISH_MCP_MODE", None)
    if mode is not None:
        env["TAFFISH_MCP_MODE"] = mode
    requests = [{"jsonrpc": "2.0", "id": 0, "method": "tools/list"}]
    for tool, args in calls:
        requests.append({"jsonrpc": "2.0", "id": len(requests), "method": "tools/call",
                         "params": {"name": tool, "arguments": args}})
    wire = "".join(json.dumps(r) + "\n" for r in requests)
    proc = subprocess.run([MCP], input=wire, text=True, encoding="utf-8", cwd=workspace,
                          env=env, capture_output=True, timeout=60, check=True)
    assert not proc.stderr, proc.stderr
    rows = [json.loads(line) for line in proc.stdout.splitlines()]
    assert [m["id"] for m in rows] == list(range(len(requests))), rows
    names = {tool["name"] for tool in rows[0]["result"]["tools"]}
    return names, [r["result"] for r in rows[1:]]


def accepted(row):
    assert row["isError"] is False, row
    return row["structuredContent"]


def app_plan(row, status, field=None):
    data = accepted(row)
    text = row["content"][0]["text"]
    body = json.loads(text)
    head = text[:512]
    assert json.dumps(body, sort_keys=True) == json.dumps(data, sort_keys=True), head
    assert list(body)[:2] == ["status", "executionEligible"], head
    assert data["status"] == status and data["executionEligible"] is False, data
    assert data["executed"] is False and "planId" not in data and "requestKey" not in data
    # The first actionable reason must fit in a short preview, without clipping the JSON.
    if field:
        first = data["diagnostics"][0]
        assert data["argv"] == [] and first["field"] == field and first["code"] == status, first
        assert f'"field":"{field}"' in head, head
        reason = first["message"]
    else:
        assert data["binding"]["status"] == "ready" and '"restriction":' in head, head
        reason = data["restriction"]
    assert reason and json.dumps(reason, ensure_ascii=False) in head, head
    return data


def check_app_plans():
    catalog = interface.fixture.catalog
    doc = json.loads(catalog.CWL.read_bytes())
    doc["taffish:coverage"]["basis"] = "A synthetic counter with optional read-only inputs."
    resources = {"source": "File", "folder": "Directory"}
    for i, (field, kind) in enumerate(resources.items(), 3):
        note = (f"Purpose: Count items.\nValue: One {kind}.\nIf omitted: Leave unset.\n"
                f"Conditions: Read only.\nExample: {field}")
        doc["inputs"].append(dict(id=field, type=kind + "?", label=kind, doc=note,
                                  inputBinding=dict(prefix="--" + field, position=i)))
        doc["taffish:form"]["scenarios"][0]["inputs"].append({"input": field})
    f = interface.fixture.Installation("mcp-types", bundled=catalog.encode(doc))
    f.install(interface.APP, interface.VERSION)
    view, = interface.query(f, {"entry": "main", "scenario": "count"})
    page = accepted(view)
    args = {key: page[key] for key in ("appRef", "scope", "interfaceSha256", "entry")}
    args.update(kind="app", scenario=page["scenario"]["key"])
    bare = {field: "private-input/" + field for field in resources}
    unmapped = {field: {"class": kind} for field, kind in resources.items()}
    mapped = {field: dict(value, path=field) for field, value in unmapped.items()}
    requests = [dict(args, values=values) for values in (bare, unmapped, mapped)]
    bad, missing, good = interface.tool_calls(f, PLAN, *requests)
    invalid = app_plan(bad, "invalid", "source")
    assert "private-input" not in json.dumps(bad)
    notes = {d["field"]: d["message"] for d in invalid["diagnostics"] if d["code"] == "invalid"}
    for field, kind in resources.items():
        message = notes[field]
        assert "string" in message.lower(), message
        example, _ = json.JSONDecoder().raw_decode(message, message.index("{"))
        assert example["class"] == kind and isinstance(example["path"], str) and example["path"], message
    app_plan(missing, "needs_resource", "source")
    ready = app_plan(good, "preview_only")
    assert ready["argv"] == [page["appRef"], "--count", "1", "--source", "source", "--folder", "folder"]


def preview(row, kind, args):
    data = accepted(row)
    assert data["status"] == "preview_only" and data["kind"] == kind, data
    assert not data["executionEligible"] and not data["executed"]
    assert "planId" not in data and "requestKey" not in data
    assert data["argv"] == args and data["outputs"] == ["greeting.txt"]
    assert data["source_sha256"] == hashlib.sha256(SOURCE.encode()).hexdigest()
    assert len(data["program_sha256"]) == 64
    return data["program_sha256"]


def make_flow(workspace):
    _, rows = exchange(workspace, ("taffish_create_project", {"name": FLOW, "kind": "flow"}))
    directory = Path(accepted(rows[0])["project_dir"])
    assert directory.resolve() == workspace / FLOW
    main = directory / "src/main.taf"
    main.write_text(SOURCE, encoding="utf-8")  # Host edit, not an MCP file-write tool.
    project = {"startDir": str(directory)}
    _, rows = exchange(workspace, ("taffish_check_project", project),
                       ("taffish_build_project", project), ("taffish_check_project", project))
    for row in (rows[0], rows[2]):
        check = accepted(row)
        assert check["kind"] == "flow" and check["interface_status"] == "template"
        assert Path(check["main_file"]).resolve() == main
    command = accepted(rows[1])["command"]
    assert Path(command["command_file"]).parent == directory / "target"
    assert Path(command["command_file"]).is_file() and Path(command["manifest_file"]).is_file()
    assert main.read_text(encoding="utf-8") == SOURCE
    assert not list(workspace.rglob("greeting.txt"))
    return project


def snapshot(root):
    return {p: (p.lstat().st_mtime_ns, p.read_bytes() if p.is_file() else None)
            for p in root.rglob("*")}


def check_compiler_argv(workspace):
    source = "<shell>\necho ::$1::\n"
    path = workspace / "positional.taf"
    path.write_text(source, encoding="utf-8")
    for options in ({}, {"args": []}):
        inline, file = dict(options, source=source), dict(options, path=path.name)
        _, rows = exchange(workspace, ("taffish_validate_source", inline),
                           ("taffish_validate_file", file), ("taffish_compile_source", inline),
                           ("taffish_compile_file", file), (PLAN, dict(file, kind="file")),
                           mode="readonly")
        # Validation reports a failed check. Compilation and planning reject the call.
        for row in rows[:2]:
            assert accepted(row)["ok"] is False, row
        for row in rows[2:]:
            assert row["isError"], row
            assert row["structuredContent"]["error"]["kind"] == "business-error", row
        for row in rows:
            data = row["structuredContent"]
            assert "$1" in data["error"]["message"] and "shell" not in data, row

    context = "<shell>\necho cmd=::*CMD*:: argv=::*ARGV*::\n"
    cases = [
        ("source", dict(source=source, args=["file.txt"]), "echo file.txt"),
        ("file", dict(path=path.name, args=[""]), "echo "),
        ("source", dict(source=source, args=["taffish"]), "echo taffish"),
        ("source", dict(source=context), "echo cmd=taffish argv="),
        ("source", dict(source=context, args=["--name", "Ada"]), "echo cmd=taffish argv=--name Ada"),
        ("source", dict(source="<taf-app:shell>\necho original\n", args=[]), "echo original"),
    ]
    calls = [("taffish_compile_" + kind, args) for kind, args, _ in cases]
    _, rows = exchange(workspace, *calls, mode="readonly")
    for row, (_, _, expected) in zip(rows, cases):
        assert expected in accepted(row)["shell"].splitlines(), row

    mixed = {"source": "<shell>\necho ::$1:: ::$2:: ::*CMD*::\n"}
    _, (summary, compiled) = exchange(workspace, ("taffish_summarize_source", mixed),
                                      ("taffish_compile_source", dict(mixed, args=["one", "two"])),
                                      mode="readonly")
    assert {1, 2} <= {arg["name"] for arg in accepted(summary)["args"]}
    assert "echo one two taffish" in accepted(compiled)["shell"].splitlines()


def check_utf8(workspace, project):
    # Count the decoded text, independently of JSON escaping or the host locale.
    folder = Path(project["startDir"])
    (folder / "docs/help.md").write_text("中文", encoding="utf-8")
    (folder / "release.md").write_text("Aé中B", encoding="utf-8")
    text = "echo 中文"
    path = workspace / "unicode.taf"
    path.write_text(text, encoding="utf-8")
    large = workspace / "large.taf"
    large.write_text("#" + "中" * 349525 + "x", encoding="utf-8")
    before = snapshot(workspace)
    _, rows = exchange(workspace,
                       ("taffish_inspect_project", dict(project, helpMaxBytes=2, releaseMaxBytes=5)),
                       ("taffish_summarize_project_usage", dict(project, helpMaxBytes=3)),
                       ("taffish_compile_source", {"source": text}),
                       ("taffish_compile_file", {"path": path.name}),
                       ("taffish_compile_project", dict(project, args=["--name", "中文"])),
                       ("taffish_summarize_file", {"path": large.name}), mode="readonly")
    info, usage, source, file, compiled = map(accepted, rows[:-1])
    assert "This inspection" in info["trust"]["note"]
    for field, prefix, size in ((info["help"], "", 6), (info["release"], "Aé", 7),
                                (usage["help"], "中", 6)):
        assert (field["text"], field["bytes"], field["truncated"]) == (prefix, size, True), field
    for preview in (source, file, compiled):
        assert "中文" in preview["shell"] and preview["bytes"] == len(preview["shell"].encode())
    assert source["summary"]["bytes"] == file["summary"]["bytes"] == len(text.encode())
    assert rows[-1]["isError"] and "1048577 bytes" in rows[-1]["structuredContent"]["error"]["message"]
    inspect = "taffish_inspect_project"
    limits = dict(project, helpMaxBytes=0, releaseMaxBytes=0)
    invalid = [("helpMaxBytes", value) for value in (-1, "0", False, None, 1.5)]
    invalid.append(("releaseMaxBytes", -1))
    _, rows = exchange(workspace, (inspect, limits),
                       (inspect, dict(limits, includeHelp=False, includeRelease=False)),
                       *((inspect, dict(project, includeHelp=False, includeRelease=False, **{key: value}))
                         for key, value in invalid), mode="readonly")
    zero, omitted = map(accepted, rows[:2])
    for name, size in (("help", 6), ("release", 7)):
        field = zero[name]
        assert (field["text"], field["bytes"], field["truncated"]) == ("", size, True), field
        assert omitted[name]["omitted"] and "text" not in omitted[name]
    for (key, value), row in zip(invalid, rows[2:]):
        assert row["isError"], (key, value)
        error = row["structuredContent"]["error"]
        assert error["kind"] == "business-error" and key in error["message"], error
        assert "non-negative integer" in error["message"], error
    assert snapshot(workspace) == before


def check_main_analysis(workspace, project):
    main = Path(project["startDir"]) / "src/main.taf"
    for body, expected in (("echo ok", "complete"), ("echo ::$1::\n#" + "x" * 1048576, "error")):
        main.write_text("<shell>\n" + body + "\n", encoding="utf-8")
        _, (row,) = exchange(workspace, ("taffish_summarize_project_usage", project), mode="readonly")
        usage = accepted(row)
        analysis = usage["main_analysis"]
        assert not usage["args"] and analysis["status"] == expected, analysis
        if expected == "error":
            assert "too large" in analysis["message"] and "incomplete" in row["content"][0]["text"]
            assert usage["help"]["text"]


def exercise(root):
    workspace = root / "workspace"
    workspace.mkdir()
    outside = root / "workspace-sibling" / "outside.taf"
    outside.parent.mkdir()
    outside.write_text(SOURCE, encoding="utf-8")
    source = workspace / "saved draft.taf"
    source.write_text(SOURCE, encoding="utf-8")
    (workspace / "linked.taf").symlink_to(outside)
    project = make_flow(workspace)
    before = snapshot(root)
    _, mistakes = exchange(workspace, (PLAN, {"path": source.name}),
                           (PLAN, {"kind": "file", "path": source.name, "scope": "user"}))
    for row, hint in zip(mistakes, ("Missing kind", "App-only field")):
        assert row["isError"] and hint in row["content"][0]["text"]
        assert hint in row["structuredContent"]["error"]["message"]
        assert "planId" not in row["structuredContent"]
    assert snapshot(root) == before
    file_plan = {"kind": "file", "path": source.name, "outputs": ["greeting.txt"]}
    project_plan = {"kind": "project", **project, "args": ARGS, "outputs": ["greeting.txt"]}
    bad = [{"path": p} for p in ("missing.taf", "../workspace-sibling/outside.taf",
                                str(outside), "linked.taf")]
    bad += [{"shell": "echo injected"}, {"program": "echo injected"}, {"args": [0]},
            {"env": {}}, {"approved": True}, {"startDir": "."}, {"kind": "shell"}]
    _, rows = exchange(workspace, *((PLAN, {**file_plan, **change}) for change in bad),
                       (PLAN, file_plan))
    assert all(r["isError"] for r in rows[:-1]), rows
    default_program = preview(rows[-1], "file", [])
    for mode in (None, "readonly", "execute", "invalid-mode"):
        blocked = [("taffish_run_plan", {"planId": "a" * 64, "requestKey": "a" * 64}),
                   ("taffish_get_run_result", {"runId": "a" * 64})]
        if mode is not None:
            blocked.extend([("taffish_create_project", {"name": "denied", "kind": "flow"}),
                            ("taffish_build_project", project)])
        names, rows = exchange(workspace, (PLAN, {**file_plan, "args": ARGS}),
                               (PLAN, project_plan), *blocked, mode=mode)
        assert PLAN in names and names.isdisjoint(name for name, _ in blocked)
        assert all(r["isError"] for r in rows[2:]), rows
        assert preview(rows[0], "file", ARGS) != default_program
        preview(rows[1], "project", ARGS)
        assert snapshot(root) == before, mode
    check_compiler_argv(workspace)
    check_utf8(workspace, project)
    check_main_analysis(workspace, project)


with tempfile.TemporaryDirectory(dir=os.environ.get("TAFFISH_TEST_TMP_ROOT")) as temporary:
    exercise(Path(temporary).resolve())
check_app_plans()
