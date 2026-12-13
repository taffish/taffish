"""Exercise MCP file and Flow previews in temporary workspaces, without a runner."""

import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile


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


with tempfile.TemporaryDirectory(dir=os.environ.get("TAFFISH_TEST_TMP_ROOT")) as temporary:
    exercise(Path(temporary).resolve())
