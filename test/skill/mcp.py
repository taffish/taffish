"""Check Skill stdio with SERVER, --installed SKILL_DIRECTORY or --paired SERVER."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile


SKILL = Path(__file__).resolve().parents[2] / "skills/reproducible-bioinformatics"
LAUNCHER = SKILL / "scripts/mcp.sh"
META = {"io.modelcontextprotocol/protocolVersion": "2026-07-28",
        "io.modelcontextprotocol/clientCapabilities": {}}
MANAGEMENT = {"taffish_install_app", "taffish_uninstall_app", "taffish_update_index",
              "taffish_create_project", "taffish_build_project"}
RUN = {"taffish_run_plan", "taffish_get_run_result", "taffish_get_plan_summary",
       "taffish_request_run_review", "taffish_start_approved_run"}


def launch(root, env, *args, data=b"", status=0, launcher=LAUNCHER):
    result = subprocess.run([launcher, *args], cwd=root, env=env, input=data,
                            capture_output=True, timeout=45)
    assert result.returncode == status, result
    if status in (64, 126, 127):
        assert result.stderr and not result.stdout, result
    return result


def check_launcher(root):
    # No other tools on PATH. The stand-in returns arbitrary bytes and a nonzero exit.
    folder = root / "bin with spaces"
    folder.mkdir()
    env = dict(HOME=str(root), PATH=str(folder))
    launch(root, env, status=127)
    server = folder / "taffish-mcp"
    server.write_text("""#!/bin/sh
[ "$#" = 0 ] && [ "${TAFFISH_MCP_MODE-unset}" = "${EXPECTED_MODE-unset}" ] &&
    [ -d "./bin with spaces" ] || exit 1
printf 'diagnostic' >&2
/bin/cat
exit 42
""")
    launch(root, dict(env, TAFFISH_MCP_BIN=str(server)), status=126)
    server.chmod(0o755)
    launch(root, env, "approve", status=64)
    launch(root, dict(env, PATH=folder.name), status=127)
    for invalid in ("", str(server.relative_to(root)), str(root / "missing"), str(folder),
                    str(LAUNCHER)):
        launch(root, dict(env, TAFFISH_MCP_BIN=invalid), status=126)
    payload = "中文\n".encode() + b"\x00\xff\r\nno trailing newline"
    # Only the stand-in receives execute. It must see the exact caller value.
    for mode in (None, "", "classic", "readonly", "invalid", "execute"):
        caller = dict(env, PATH=".:missing:" + str(folder))
        if mode is not None:
            caller.update(TAFFISH_MCP_MODE=mode, EXPECTED_MODE=mode)
        result = launch(root, caller, data=payload, status=42)
        assert result.stdout == payload and result.stderr == b"diagnostic"


def check_binding(root):
    home = root / "home with spaces ' 中文"
    server = root / "custom $(touch flag)" / "taffish-mcp"
    server.parent.mkdir()
    server.write_text("""#!/bin/sh
[ -z "${TAFFISH_MCP_MODE+x}" ] || exit 1
printf '%s\\n' "$PWD" "$TAFFISH_USER_HOME" "$TAFFISH_SYSTEM_HOME" "$TAFFISH_SYSTEM_BIN_DIR"
/bin/cat
""")
    server.chmod(0o755)
    target = home / "share/skills" / SKILL.name
    shutil.copytree(SKILL, target)
    link = root / ".agents/skills" / SKILL.name
    link.parent.mkdir(parents=True)
    link.symlink_to(target)
    script = link / "scripts/mcp.sh"
    binding = target.parent / ".taffish-local"
    env = dict(HOME=str(root), PATH=str(root / "bin with spaces"), CDPATH="/")
    data = b'message 1\nmessage 2\n\xff\x00'
    user = f"taffish-skill-v1\nuser\n{server}\n{home}\n"
    system = user.replace("\nuser\n", "\nsystem\n")
    # A decoy next to the link must be ignored. A genuine install with a missing
    # binding must fail even though another executable exists on PATH.
    (link.parent / binding.name).write_text("wrong root\n")
    (home / "install-receipt.toml").write_text('format_version = 1\n')
    launch(root, env, launcher=script, status=126)
    binding.write_text(user)
    result = launch(root, env, launcher=script, data=data)
    assert result.stdout == f"{root}\n{home}\n\n\n".encode() + data, result
    overrides = dict(env, TAFFISH_USER_HOME="user home", TAFFISH_SYSTEM_HOME="system home",
                     TAFFISH_SYSTEM_BIN_DIR="system bin")
    expected = f"{root}\nuser home\nsystem home\nsystem bin\n".encode()
    assert launch(root, overrides, launcher=script).stdout == expected
    binding.write_text(system)
    result = launch(root, dict(env, PATH="", TAFFISH_USER_HOME="alice"),
                    launcher=script, data=data)
    assert result.stdout == f"{root}\nalice\n{home}\n{server.parent}\n".encode() + data, result
    assert launch(root, overrides, launcher=script).stdout == expected
    assert not (root / "flag").exists()
    # Explicit selection bypasses both the bound executable and its home.
    explicit = dict(env, TAFFISH_MCP_BIN=str(server))
    for corrupt in ("", user[:-1], user + "\n", user + "garbage", user.replace("v1", "v2"),
                    user.replace("\nuser\n", "\ninvalid\n"), user.replace(str(home), str(root)),
                    user.replace(str(server), "bin/taffish-mcp"),
                    user.replace(str(server), str(root / "taffish-mcp")),
                    user.replace(str(server), "/bin/echo")):
        binding.write_text(corrupt)
        launch(root, env, launcher=script, status=126)
    assert launch(root, explicit, launcher=script).stdout == f"{root}\n\n\n\n".encode()
    other = root / "record"
    other.write_text(user)
    binding.unlink()
    binding.symlink_to(other)
    launch(root, env, launcher=script, status=126)
    binding.unlink()
    binding.write_text(user)
    launch(root, dict(env, TAFFISH_MCP_BIN=""), launcher=script, status=126)
    server.chmod(0o644)
    launch(root, env, launcher=script, status=126)
    # A standalone, unlinked Skill has no authority to bind from an arbitrary
    # sibling record. It continues to use the original standalone lookup.
    standalone = root / "standalone" / SKILL.name
    shutil.copytree(SKILL, standalone)
    (standalone.parent / binding.name).write_text(user)
    result = launch(root, env, launcher=standalone / "scripts/mcp.sh", data=data, status=42)
    assert result.stdout == data


def query(root, env, skill, *, paired=False):
    # No install, review, launch or approval calls, even with an execution service.
    requests = [
        {"jsonrpc": "2.0", "id": 1, "method": "tools/call",
         "params": {"_meta": META, "name": "taffish_get_version", "arguments": {}}},
        {"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {"_meta": META}},
        {"jsonrpc": "2.0", "id": 3, "method": "tools/call",
         "params": {"_meta": META, "name": "taffish_get_config_paths", "arguments": {}}},
    ]
    guide = (skill / "references/mcp.md").read_text(encoding="utf-8")
    examples = guide.split("```json\n")[1:3]
    assert [json.loads(block.splitlines()[0]) for block in examples] == requests[:2]
    if paired:
        requests.extend([
            {"jsonrpc": "2.0", "id": 4, "method": "tools/call",
             "params": {"_meta": META, "name": "taffish_get_version",
                        "arguments": {"includeIdentity": True}}},
            {"jsonrpc": "2.0", "id": 5, "method": "tools/call",
             "params": {"_meta": META, "name": "taffish_check_execution", "arguments": {}}},
        ])
    result = launch(root, env, launcher=skill / "scripts/mcp.sh",
                    data=("\n".join(map(json.dumps, requests)) + "\n").encode())
    assert not result.stderr, result.stderr
    replies = [json.loads(line) for line in result.stdout.splitlines()]
    assert [r["id"] for r in replies] == [r["id"] for r in requests]
    for r in replies:
        assert "result" in r and not r["result"].get("isError"), r
    return [r["result"] for r in replies]


def check_flow(root, env, skill, listing):
    """Repair the Skill's example through the read-only launcher. Never run its shell."""
    body = (skill / "SKILL.md").read_text(encoding="utf-8")
    schemas = {t["name"]: t["inputSchema"]["properties"] for t in listing["tools"]}
    named = set(re.findall(r"`(taffish_\w+)`", body))
    assert named <= schemas.keys() | MANAGEMENT | RUN, named - schemas.keys()
    source = next(s for s in re.findall(r"```taf\n(.*?)```", body, re.S) if "::$2::" in s)

    def preview(tool, draft, args, **options):
        params = dict(source=draft, args=args, **options)
        assert params.keys() <= schemas[tool].keys(), (tool, params)
        request = {"jsonrpc": "2.0", "id": 1, "method": "tools/call",
                   "params": {"_meta": META, "name": tool, "arguments": params}}
        reply = launch(root, env, launcher=skill / "scripts/mcp.sh",
                       data=(json.dumps(request) + "\n").encode())
        assert not reply.stderr, reply.stderr
        result = json.loads(reply.stdout)["result"]
        return result["isError"], result["structuredContent"]

    values = ["path in", "path out"]
    broken = source.replace("::$2::", "::$2", 1)
    failed, data = preview("taffish_validate_source", broken, values)
    assert not failed and data["ok"] is False and "shell" not in data, data
    error = data["error"]
    lines = broken.splitlines(keepends=True)
    row, col = error["line"] - 1, error["column"] - 1
    assert "::" in error["hint"] and lines[row][col:].startswith("::$2"), error
    lines[row] = lines[row][:col] + lines[row][col:].replace("::$2", "::$2::", 1)
    repaired = "".join(lines)
    assert repaired == source

    tool = "taffish_compile_source"
    failed, data = preview(tool, repaired, values[:1])
    assert failed and data["ok"] is False and "shell" not in data, data
    assert "$2" in data["error"]["message"] and "args" in data["error"]["hint"], data
    failed, data = preview(tool, repaired, values)
    assert not failed and data["ok"] is True, data
    shell = data["shell"]
    assert '< "path in" |' in shell and '> "path out"' in shell, shell
    if {"limit", "offset", "shellSha256"} <= schemas[tool].keys():
        failed, page = preview(tool, repaired, values, limit=7)
        assert not failed and page["ok"] and "shell" not in page, page
        assert page["shellPart"] == shell[:7] and page["nextOffset"] == 7, page
        assert page["shellSha256"] == hashlib.sha256(shell.encode()).hexdigest(), page
    assert not (root / "path out").exists()
    print("PASS Skill Flow diagnostics, repair and preview without execution")


def check_server(root, binary, skill, mode, expected):
    env = dict(HOME=str(root), PATH="/usr/bin:/bin")
    if mode is not None:
        env["TAFFISH_MCP_MODE"] = mode
    if binary:
        env.update(TAFFISH_USER_HOME=str(root / "user"), TAFFISH_SYSTEM_HOME=str(root / "system"),
                   TAFFISH_MCP_BIN=str(binary.resolve()))
    metadata, listing, config = query(root, env, skill)
    version = metadata["structuredContent"]
    assert version["mode"] == expected and version["execution_enabled"] is False, version
    assert "2026-07-28" in version["supported_protocols"]
    names = {t["name"] for t in listing["tools"]}
    assert {"taffish_get_config_paths", "taffish_get_app_interface", "taffish_plan_invocation"} <= names
    assert names.isdisjoint(RUN)
    assert names & MANAGEMENT == (MANAGEMENT if expected == "classic" else set()), names
    if binary and mode == "readonly":
        check_flow(root, env, skill, listing)
    if not binary:
        resolved = skill.resolve(strict=True)
        magic, scope, path, home = (resolved.parent / ".taffish-local").read_text().splitlines()
        assert magic == "taffish-skill-v1" and scope in ("user", "system")
        assert resolved == Path(home) / "share/skills" / SKILL.name
        paths = config["structuredContent"]
        assert Path(paths[scope + "_home"]).resolve() == Path(home), paths
        if scope == "system":
            assert Path(paths["system_bin_dir"]).resolve() == Path(path).parent.resolve(), paths
            assert Path(paths["user_home"]).resolve() == root / ".local/share/taffish", paths
    print("PASS", version["taffish_mcp"], "Skill stdio queries", mode or "default", "->", expected)


def check_paired(root, binary):
    # Two independent stdio services. The runner has no state or engine.
    # Compare independent expectations even when both services agree.
    binary = binary.resolve(strict=True)
    digest = hashlib.sha256(binary.read_bytes()).hexdigest()
    project = root / "project"
    other = root / "different project"
    project.mkdir()
    other.mkdir()
    common = dict(HOME=str(root), PATH="/usr/bin:/bin", TAFFISH_MCP_BIN=str(binary),
                  TAFFISH_USER_HOME=str(root / "user"), TAFFISH_SYSTEM_HOME=str(root / "system"))
    manage = dict(common, TAFFISH_MCP_MODE="classic")
    run = dict(common, TAFFISH_MCP_MODE="execute", TAFFISH_MCP_RUNNER=str(binary))

    def inspect(cwd, env):
        metadata, listing, config, detail, check = query(cwd, env, SKILL, paired=True)
        version = metadata["structuredContent"]
        execution = env["TAFFISH_MCP_MODE"] == "execute"
        assert version["mode"] == env["TAFFISH_MCP_MODE"]
        assert version["management_enabled"] is (not execution)
        assert version["execution_enabled"] is execution
        names = {tool["name"] for tool in listing["tools"]}
        assert {"taffish_check_execution", "taffish_plan_install", "taffish_plan_uninstall"} <= names
        assert names & MANAGEMENT == (set() if execution else MANAGEMENT)
        assert names & RUN == (RUN if execution else set())
        identity = detail["structuredContent"]["identity"]
        assert identity["disk_sha256"] == identity["startup_sha256"] == digest
        assert identity["receipt_sha256"] is None
        conn = version["connection"]
        assert Path(conn["workspace"]).resolve() == cwd
        for field in ("user_home", "system_home"):
            expected = Path(env["TAFFISH_" + field.upper()])
            assert Path(conn[field]).resolve() == expected
            assert Path(config["structuredContent"][field]).resolve() == expected
        preflight = check["structuredContent"]
        assert preflight["status"] == ("blocked" if execution else "disabled"), preflight
        if execution:
            assert "state_unavailable" in {issue["code"] for issue in preflight["issues"]}
        return conn

    with ThreadPoolExecutor(max_workers=2) as pool:
        for cwd, env in [(project, run), (other, dict(run, TAFFISH_USER_HOME=str(root / "other")))]:
            first = pool.submit(inspect, project, manage)
            second = pool.submit(inspect, cwd, env)
            left, right = first.result(), second.result()
            for field in ("workspace", "user_home"):
                assert (left[field] == right[field]) == (cwd == project)
    assert set(root.rglob("*")) == {project, other}
    print("PASS paired Skill queries, matching and distinct roots, blocked execution, no writes")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    target = parser.add_mutually_exclusive_group(required=True)
    target.add_argument("server", type=Path, nargs="?")
    target.add_argument("--installed", type=Path)
    target.add_argument("--paired", type=Path, metavar="SERVER",
                        help="exercise two isolated services with read-only queries only")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp).resolve()
        if args.paired:
            check_paired(root, args.paired)
        elif args.server:
            check_launcher(root)
            check_binding(root)
        if not args.paired:
            skill = args.installed.absolute() if args.installed else SKILL
            for mode, expected in [(None, "classic"), ("classic", "classic"),
                                   ("readonly", "readonly"), ("invalid", "readonly")]:
                check_server(root, args.server, skill, mode, expected)
