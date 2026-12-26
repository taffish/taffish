"""Check shipped reference bytes and both stdio protocol shapes outside a checkout."""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile


MCP = Path(os.environ["TAFFISH_MCP_BIN"]).absolute()
STANDARDS = Path(__file__).resolve().parents[2] / "docs/standards/en"
VERSION = "2026-07-28"
PREFIX = "io.modelcontextprotocol/"
META = {PREFIX + "protocolVersion": VERSION, PREFIX + "clientCapabilities": {}}


def request(key, method, **params):
    return {"jsonrpc": "2.0", "id": key, "method": method, "params": params}


def exchange(root, messages, mode="classic", runner=False, *, bin_dir=None, utf8_paths=False):
    env = dict(os.environ, TAFFISH_USER_HOME=str(root / "user"),
               TAFFISH_SYSTEM_HOME=str(root / "system"), TAFFISH_CONFIG="")
    if utf8_paths:
        env["LC_ALL"] = env["LANG"] = env["TAFFISH_TEST_UTF8_LOCALE"]
    for key in list(env):
        if key.startswith("TAFFISH_MCP_"):
            del env[key]
    if mode is not None:
        env["TAFFISH_MCP_MODE"] = mode
    if runner:
        env["TAFFISH_MCP_RUNNER"] = str(MCP)
    if bin_dir is not None:
        env["PATH"] = str(bin_dir) + os.pathsep + env.get("PATH", os.defpath)
    env.pop("TAFFISH_SOURCE_DIR", None)
    wire = "".join((m if isinstance(m, str) else json.dumps(m)) + "\n" for m in messages)
    result = subprocess.run([MCP], input=wire, cwd=root, env=env, text=True, encoding="utf-8",
                            capture_output=True, check=True, timeout=45)
    assert not result.stderr, result.stderr
    lines = [json.loads(line) for line in result.stdout.splitlines()]
    assert all(r["jsonrpc"] == "2.0" for r in lines)
    replies = {r["id"]: r for r in lines}
    assert len(replies) == len(lines)
    return replies


def protocols(root):
    obsolete = "2099-01-01"
    replies = exchange(root, [
        request(1, "tools/list", _meta=META),  # No handshake or discovery is required.
        request(2, "server/discover", _meta=META),
        request(3, "ping", _meta={**META, PREFIX + "protocolVersion": obsolete}),
        request(4, "server/discover", _meta={PREFIX + "protocolVersion": VERSION}),
        request(5, "tools/call", name="unknown", _meta=META),
        request(6, "initialize", protocolVersion=obsolete),
        request(7, "ping"),
        request(8, "initialize", protocolVersion="2025-06-18"),
        request(9, "tools/call", name="unknown"),
        request(10, "tools/call", name="taffish_get_help", arguments=[], _meta=META),
        request(11, "prompts/list", _meta=META),
        {"jsonrpc": "2.0", "method": "notifications/cancelled", "params": {"requestId": 42}},
        r'{"jsonrpc":"2.0","id":12,"method":"ping","params":{"x":1,"\u0078":2}}',
        request(13, "ping", _meta=META),
        request(14, "resources/list", _meta=META),
        request(15, "resources/read", uri="taffish://docs/reference", _meta=META),
    ])
    assert set(replies) == set(range(1, 12)) | {None, 13, 14, 15}
    for n in (1, 2, 11, 14, 15):
        assert replies[n]["result"]["ttlMs"] == 0
        assert replies[n]["result"]["cacheScope"] == "private"
    assert "ttlMs" not in replies[13]["result"]
    for n in (1, 2, 11, 13):
        obj = replies[n]["result"]
        assert obj["resultType"] == "complete"
        assert obj["_meta"][PREFIX + "serverInfo"]["name"] == "taffish-mcp"
    assert all(isinstance(replies[2]["result"]["capabilities"][k], dict)
               for k in ("tools", "resources", "prompts"))
    supported = replies[2]["result"]["supportedVersions"]
    legacy = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
    assert supported == [VERSION] + legacy
    for v in legacy:
        old = exchange(root, [
            request(1, "initialize", protocolVersion=v, capabilities={}),
            {"jsonrpc": "2.0", "method": "notifications/initialized"},
            request(2, "tools/list"),
        ])
        assert old[1]["result"]["protocolVersion"] == v
        assert old[2]["result"]["tools"] and "resultType" not in old[2]["result"]
    assert replies[3]["error"]["code"] == -32022
    assert replies[3]["error"]["data"] == {"supported": supported, "requested": obsolete}
    assert all(replies[i]["error"]["code"] == -32602 for i in (4, 5, 10))
    assert replies[6]["result"]["protocolVersion"] == "2025-11-25"
    assert replies[7]["result"] == {}
    assert replies[8]["result"]["protocolVersion"] == "2025-06-18"
    assert replies[9]["result"]["isError"] is True
    assert replies[None]["error"]["code"] == -32700


def references(root):
    # A similarly named file in a user project must never supply the language spec.
    fake = root / "docs/standards/en"
    fake.mkdir(parents=True)
    (fake / "taf-language-spec.md").write_text("# unrelated project", encoding="utf-8")
    files = {"language": "taf-language-spec", "project-spec": "taffish-project-spec",
             "arguments": "argument-passing", "containers": "runtime-container-spec",
             "shell": "generated-shell-contract"}
    messages = [request(0, "resources/list", _meta=META)]
    for topic, filename in files.items():
        uri = {"language": "taf-language", "project-spec": "project",
               "arguments": "argument-passing"}.get(topic, topic)
        messages.append(request(filename, "resources/read", _meta=META, uri="taffish://docs/" + uri))
        messages.append(request(topic, "tools/call", name="taffish_get_help", _meta=META,
                                arguments={"topic": topic, "offset": 10, "limit": 113}))
    messages.append(request("flow", "tools/call", name="taffish_get_help", _meta=META,
                            arguments={"topic": "flow", "section": "dependencies"}))
    messages.append(request("wrapper", "tools/call", name="taffish_get_help", _meta=META,
                            arguments={"topic": "arguments", "section": "Wrapper Calls"}))
    messages.append(request("first-page", "tools/call", name="taffish_get_help", _meta=META,
                            arguments={"topic": "project-spec"}))
    responses = exchange(root, messages, "readonly")
    uris = {item["uri"] for item in responses[0]["result"]["resources"]}
    for topic, filename in files.items():
        resource = responses[filename]["result"]["contents"][0]
        expected = (STANDARDS / (filename + ".md")).read_text(encoding="utf-8")
        assert resource["uri"] in uris and resource["text"] == expected, topic
        page = responses[topic]["result"]["structuredContent"]
        assert page["uri"] == resource["uri"] and page["source"] == "embedded"
        assert page["text"] == expected[10:123] and page["nextOffset"] == 123
    assert "taf build" in responses["flow"]["result"]["structuredContent"]["text"]
    wrapper = responses["wrapper"]["result"]["structuredContent"]["text"]
    assert "taf-suite --compile suite report" in wrapper and "'A (B)'" in wrapper
    assert "`taf_status=$?`" in wrapper  # also valid in zsh, where status is read-only
    spec = responses["taffish-project-spec"]["result"]["contents"][0]["text"]
    assert all(term in spec for term in ("GitLab", "taf publish", "GitHub", "<taf-app:", "command_mode"))
    first = responses["first-page"]["result"]["structuredContent"]["text"]
    assert spec.startswith(first) and "--system" in first
    assert "taf install APP VERSION-ID --repair --dry-run" in first
    assert not any((root / name).exists() for name in ("user", "system"))


def positional_examples(root):
    # Check the actual examples exposed to a client, including the shipped Skill.
    topics = ("language", "arguments", "flow")
    pages = exchange(root, [
        request(topic, "tools/call", name="taffish_get_help", _meta=META,
                arguments={"topic": topic}) for topic in topics
    ], "readonly")
    texts = {key: pages[key]["result"]["structuredContent"]["text"] for key in topics}
    skill = STANDARDS.parents[2] / "skills/reproducible-bioinformatics/SKILL.md"
    texts["skill"] = skill.read_text(encoding="utf-8")
    for key, text in texts.items():
        source = next(s for s in re.findall(r"```taf\n(.*?)```", text, re.S) if "::$1::" in s)
        args = ["one file", "two files"] if key != "language" else ["one file"]
        replies = exchange(root, [
            request(i, "tools/call", name="taffish_compile_source", _meta=META,
                    arguments={"source": source, "args": values})
            for i, values in enumerate((args, args[:-1]))
        ], "readonly")
        shell = replies[0]["result"]["structuredContent"]["shell"]
        if key == "language":
            assert '"$taffish_step_1" > "one file"' in shell
        elif key == "arguments":
            assert 'cat < "one file" > "two files"' in shell
        else:
            assert '"$taffish_step_1" < "one file" | "$taffish_step_2" > "two files"' in shell
        failure = replies[1]["result"]
        problem = failure["structuredContent"]["error"]
        assert failure["isError"] and f"${len(args)}" in problem["message"]
        assert "args" in problem["hint"] and problem["hint"] in failure["content"][0]["text"]
        if len(args) == 2:
            assert "$1" not in problem["hint"], problem


def shell_pages(root):
    work = root / "work [1] 空"
    folder = work / "src [2]"
    folder.mkdir(parents=True)
    path = folder / "load.taf"
    text = '<shell>\ncat "::*LOADDIR*::/marker"\n'
    path.write_text(text, encoding="utf-8")
    rows = exchange(work, [
        request(0, "tools/call", name="taffish_compile_source", _meta=META, arguments={"source": text}),
        request(1, "tools/call", name="taffish_compile_file", _meta=META, arguments={"path": str(path)}),
    ], "readonly", utf8_paths=True)
    for i, directory in enumerate((work, folder)):
        result = rows[i]["result"]["structuredContent"]
        assert f'cat "{directory.resolve()}/marker"' in result.get("shell", ""), result
    assert Path(rows[1]["result"]["structuredContent"]["path"]).samefile(path)

    source = "<shell>\necho " + "字😀" * 400 + " END\n"
    file = root / "unicode.taf"
    file.write_text(source, encoding="utf-8")
    for tool, payload in (("compile_source", {"source": source}), ("compile_file", {"path": str(file)})):
        def call(i, **args):
            return request(i, "tools/call", _meta=META, name="taffish_" + tool,
                           arguments={**payload, **args})
        rows = exchange(root, [call(0), call(1, limit=401), call(2, offset=401),
                               call(3, limit=0), call(4, limit=None)], "readonly")
        shell = rows[0]["result"]["structuredContent"]["shell"]
        assert "字😀" in shell and " END" in shell
        pin = hashlib.sha256(shell.encode()).hexdigest()
        assert all(rows[i]["result"]["isError"] for i in (2, 3, 4))
        rest = exchange(root, [call(0, offset=401, shellSha256=pin, limit=8192),
                               call(1, offset=401, shellSha256="0" * 64),
                               call(2, offset=len(shell), shellSha256=pin)], "readonly")
        assert all(rest[i]["result"]["isError"] for i in (1, 2))
        parts = []
        for row, start, following in ((rows[1], 0, 401), (rest[0], 401, None)):
            result = row["result"]
            data = result["structuredContent"]
            assert not result["isError"] and json.loads(result["content"][0]["text"]) == data
            assert "shell" not in data and data["shellSha256"] == pin and data["total"] == len(shell)
            assert data["bytes"] == len(shell.encode()) and data["offset"] == start
            assert data["nextOffset"] == following
            if tool == "compile_file":
                assert Path(data["path"]).samefile(file)
            parts.append(data["shellPart"])
        assert "".join(parts) == shell


def native_feedback(root):
    def call(key, tool, **params):
        return request(key, "tools/call", _meta=META, name="taffish_" + tool, arguments=params)

    skill = STANDARDS.parents[2] / "skills/reproducible-bioinformatics/references/workflows.md"
    examples = re.findall(r"```taf\n(.*?)```", skill.read_text(encoding="utf-8"), re.S)
    example = next(s for s in examples if "<(--/-n)name>" in s)
    block = next(s for s in examples if "<(@:)step>" in s)
    broken = "RUN\n<shell>\necho ::$1\n"
    file = root / "draft.taf"
    file.write_text(broken, encoding="utf-8")
    quick = exchange(root, [call(0, "get_help", topic="flow", section="Quick start")],
                     "readonly")[0]["result"]["structuredContent"]["text"]
    declaration = re.search(r"`(<[^`]*!\(--/-n\)name>)`", quick)[1]
    required = example.replace("<(--/-n)name>\nWorld", declaration)
    long_command = "bad" + "x" * 6000
    messages = [call("block", "compile_source", source=block, args=["@step:", "two words", ""]),
                call("no_name", "validate_source", source=required),
                call("missing_option", "compile_source", source=required),
                call("long", "compile_source", source=f"<taffish>\n[[taf: {long_command} ]]"),
                call("short_name", "compile_source", source=required, args=["-n", "Blue Sky"]),
                call("default", "compile_source", source=example),
                call("named", "compile_source", source=example, args=["--name", "Blue Sky"]),
                call("absent", "compile_file", path=str(root / "missing.taf")),
                call("required", "validate_source", source=broken.replace("$1", "$1::")),
                call("fixed", "compile_source", source=broken.replace("$1", "$1::"), args=["one file"])]
    for name in ("validate", "compile", "summarize"):
        messages.append(call(name, name + "_source", source=broken))
        messages.append(call(name + "_file", name + "_file", path=str(file)))
    topics = {"hub": "taf info PACKAGE UPSTREAM --compact --json", "app": "explicit null",
              "project": "--release N", "compiler": "::(@:)step::"}
    messages.extend(call(topic, "get_help", topic=topic) for topic in topics)
    replies = exchange(root, messages, "readonly")
    def data(key):
        return replies[key]["result"]["structuredContent"]
    assert "taf-child-v1.0-r1 --compile @flags: 'two words' ''" in data("block")["shell"]
    for topic, rule in topics.items():
        assert rule in data(topic)["text"], topic
    assert "taf install PACKAGE SELECTOR --dry-run" in data("hub")["text"]
    for key in ("validate", "compile", "summarize", "validate_file", "compile_file", "summarize_file"):
        result = replies[key]["result"]
        assert bool(result.get("isError")) == (not key.startswith("validate")), result
        problem = data(key)["error"]
        assert problem["line"] == 3 and problem["column"] == 6, problem
        assert "Unclosed arg token." in problem["message"] and "::" in problem["hint"]
        assert problem["hint"] in result["content"][0]["text"]
    assert not data("no_name")["ok"] and "Required argument name" in data("no_name")["error"]["message"]
    for key in ("no_name", "missing_option"):
        problem = data(key)["error"]
        assert problem["line"] == required.splitlines().index(declaration) + 1
        assert problem["column"] == 1 and "--name" in problem["hint"] and "args" in problem["hint"]
        assert replies[key]["result"]["isError"] == (key == "missing_option")
    text = replies["long"]["result"]["content"][0]["text"]
    assert len(text) < 600 and "line 2, column 1" in text and "taf-NAME" in text
    assert long_command in data("long")["error"]["message"]
    assert data("required")["error"]["line"] == 3 and data("required")["error"]["column"] == 6
    assert '"Blue Sky"' in data("short_name")["shell"]
    assert "hint" not in data("absent")["error"]
    assert not data("required")["ok"] and "args" in data("required")["error"]["hint"]
    for key, value in (("default", "World"), ("named", "Blue Sky"), ("fixed", "one file")):
        assert value in data(key)["shell"], data(key)
    assert file.read_text(encoding="utf-8") == broken


def examples(root):
    uri = "taffish://language/taf-examples"
    result = exchange(root, [request(0, "resources/read", _meta=META, uri=uri)])
    text = result[0]["result"]["contents"][0]["text"]
    scripts = re.findall(r"```taf\n(.*?)```", text, re.S)
    assert len(scripts) == 4
    calls = [request(i, "tools/call", _meta=META, name="taffish_compile_source",
                     arguments={"source": source, "containerBackend": "docker"})
             for i, source in enumerate(scripts)]
    calls.append(request(4, "tools/call", _meta=META, name="taffish_compile_source",
                         arguments={"source": scripts[1], "args": ["--name", "Ada"]}))
    # The container example needs a discoverable Docker CLI, but compilation must not run it.
    with tempfile.TemporaryDirectory(dir=root) as directory:
        docker = Path(directory) / "docker"
        docker.write_text('#!/bin/sh\n: > "$0.called"\nexit 97\n', encoding="ascii")
        docker.chmod(0o700)
        compiled = exchange(root, calls, "readonly", bin_dir=docker.parent)
        assert not docker.with_suffix(".called").exists(), "compilation invoked Docker"
    for i, fragment in enumerate(["echo hello", 'echo "hello World"', "example-command",
                                  "taf-example-v1.0.0-r1 --compile", 'echo "hello Ada"']):
        data = compiled[i]["result"]["structuredContent"]
        assert data["ok"] and fragment in data["shell"], (i, fragment, data)


def project_build(root):
    # Exercise the same project with and without permission to synchronize its manifest.
    name = "audit-flow"
    repo = "https://gitlab.example.org/group/" + name
    create = request(1, "tools/call", _meta=META, name="taffish_create_project",
                     arguments={"kind": "flow", "name": name, "repo": repo})
    assert not exchange(root, [create])[1]["result"]["isError"]
    project = root / name
    manifest = project / "taffish.toml"
    original = manifest.read_text(encoding="utf-8")
    assert repo in original
    main = project / "src/main.taf"
    # A false command_mode declaration does not disable a taf-app block.
    assert "command_mode = false" in original
    main.write_text("<taf-app:shell>\necho original\n", encoding="utf-8")
    preview = request(1, "tools/call", _meta=META, name="taffish_compile_project",
                      arguments={"args": ["echo", "preview"]})
    shell = exchange(project, [preview], "readonly")[1]["result"]["structuredContent"]["shell"]
    assert "echo preview" in shell and "echo original" not in shell
    main.write_text("<taffish>\n[[taf: taf-sample-v1.2.3-r4 --help]]\n", encoding="utf-8")
    build = request(1, "tools/call", name="taffish_build_project", arguments={})
    for status in ("rebuilt", "up_to_date"):
        manifest.write_text(original + '\n[dependencies]\ntaf-stale = "1.0.0-r1"\n', encoding="utf-8")
        before = manifest.read_bytes()
        for mode in ("readonly", "execute"):
            denied = exchange(project, [build], mode)[1]["result"]
            assert denied["isError"] and "unavailable" in denied["content"][0]["text"]
            assert manifest.read_bytes() == before
        result = exchange(project, [build])[1]["result"]
        assert not result["isError"] and result["structuredContent"]["command"]["status"] == status
        current = manifest.read_text(encoding="utf-8")
        assert 'taf-sample = "1.2.3-r4"' in current and "taf-stale" not in current
        text = result["content"][0]["text"]
        assert "taffish.toml" in text and "[dependencies]" in text
        assert ("up to date" in text) == (status == "up_to_date")
    project_entry(project, original)


def project_entry(project, original):
    # The literal file remains readable even when the declared entry changes or fails.
    manifest = project / "taffish.toml"
    manifest.write_text(original.replace("src/main.taf", "src/custom.taf"), encoding="utf-8")
    main, custom = project / "src/main.taf", project / "src/custom.taf"
    main.write_text("<shell>\necho placeholder", encoding="utf-8")
    custom.write_text("<shell>\necho ::$1::", encoding="utf-8")
    uri = "taffish://project/current/src/main.taf"
    inspect = request(0, "tools/call", _meta=META, name="taffish_inspect_project",
                      arguments={"includeSource": True})
    usage = request(1, "tools/call", _meta=META, name="taffish_summarize_project_usage")
    rows = exchange(project, [
        inspect, usage, request(2, "resources/read", _meta=META, uri=uri),
        request(3, "prompts/get", _meta=META, name="explain-taf-script"),
        request(4, "tools/call", _meta=META, name="taffish_get_help", arguments={"topic": "project"}),
    ], "readonly")
    view, summary = (rows[i]["result"]["structuredContent"] for i in (0, 1))
    assert view["ok"] and view["project"]["ok"] and Path(view["paths"]["main_file"]).samefile(custom)
    assert view["source"]["text"] == custom.read_text(encoding="utf-8")
    assert rows[2]["result"]["contents"][0]["text"] == main.read_text(encoding="utf-8")
    assert summary["ok"] and summary["main_analysis"]["status"] == "complete"
    assert [arg["name"] for arg in summary["args"]] == [1]

    custom.write_text("<shell>\necho ::$1\n", encoding="utf-8")
    commands = {"check_project": {}, "compile_project": {},
                "compile_file": {"path": str(custom)}, "summarize_file": {"path": str(custom)},
                "plan_invocation": {"kind": "file", "path": "src/custom.taf"}}
    calls = [request(k, "tools/call", _meta=META, name="taffish_" + k, arguments=args)
             for k, args in commands.items()]
    broken = exchange(project, [inspect, usage, *calls], "readonly")
    fallback = broken[0]["result"]["structuredContent"]
    assert fallback["ok"] and fallback["project"]["ok"] is False and fallback["project"]["error"]
    assert Path(fallback["paths"]["main_file"]).samefile(main) and fallback["main"]["summary"]
    assert broken[1]["result"]["structuredContent"]["ok"] is False
    for key in (0, 1, *commands):
        result = broken[key]["result"]
        assert result["isError"] == (key in commands)
        component = result["structuredContent"]
        problem = (component["project"] if key == 0 else component)["error"]
        assert problem["kind"] == ("project-check-failed" if key in (0, 1) else "business-error")
        assert problem["line"] == 2 and problem["column"] == 6 and "::" in problem["hint"]
        assert "line 2, column 6" in result["content"][0]["text"]
        assert "source_string" not in problem
    for guide in (rows[3]["result"]["messages"][0]["content"]["text"],
                  rows[4]["result"]["structuredContent"]["text"]):
        assert all(key in guide for key in ("project.ok", "paths.main_file", "main_analysis.status", uri))


def permissions(root):
    management = {"taffish_install_app", "taffish_uninstall_app", "taffish_update_index",
                  "taffish_create_project", "taffish_build_project"}
    run = {"taffish_run_plan", "taffish_request_run_review", "taffish_start_approved_run"}
    run_only = run | {"taffish_get_plan_summary", "taffish_get_run_result"}
    planners = {"taffish_plan_install", "taffish_plan_uninstall"}
    common = None
    for setting, runner in ((None, False), ("classic", False), ("readonly", False), ("", False),
                            ("mistyped", False), ("execute", False), ("execute", True)):
        mode = ("classic" if setting is None else
                setting if setting in ("classic", "execute") else "readonly")
        replies = exchange(root, [
            request(1, "prompts/get", _meta=META, name="create-taffish-flow",
                    arguments={"goal": "draft"}),
            request(2, "tools/list", _meta=META),
            request(3, "resources/read", _meta=META, uri="taffish://mcp/safety"),
            request(4, "tools/call", _meta=META, name="taffish_get_help", arguments={"topic": "app"}),
            request(5, "tools/call", _meta=META, name="taffish_get_version",
                    arguments={"userHome": str(root / "unused")}),
            request(6, "prompts/get", _meta=META, name="inspect-taffish-app",
                    arguments={"target": "example"}),
            request(7, "server/discover", _meta=META),
            request(8, "prompts/get", _meta=META, name="prepare-taffish-publish", arguments={}),
            request(9, "tools/call", name="taffish_get_version", _meta=META),
            request(10, "tools/call", name="taffish_plan_install", arguments={"dryRun": False}),
            request(11, "tools/call", name="taffish_plan_uninstall", arguments={"dryRun": True}),
            *[request(uri, "resources/read", _meta=META, uri="taffish://" + uri)
              for uri in ("hub/install-model", "mcp/help", "mcp/tool-groups")],
            *[request(name, "tools/call", name=name) for name in
              ((set() if mode == "classic" else management) | (set() if runner else run_only))],
        ], setting, runner)
        prompt = replies[1]["result"]["messages"][0]["content"]["text"]
        tools = {t["name"]: t for t in replies[2]["result"]["tools"]}
        names = set(tools)
        safety = replies[3]["result"]["contents"][0]["text"]
        assert ("taffish_create_project" in names) == (mode == "classic")
        assert ("taffish_build_project" in names) == (mode == "classic")
        assert ("taffish_create_project" in prompt) == (mode == "classic")
        version = replies[9]["result"]["structuredContent"]
        assert version["mode"] == mode and version["execution_enabled"] is runner
        assert version["management_enabled"] is (mode == "classic")
        assert Path(version["connection"]["workspace"]) == root.resolve()
        assert Path(version["connection"]["user_home"]) == root / "user"
        assert Path(version["connection"]["system_home"]) == root / "system"
        assert "identity" not in version and version["connection"]["home_override"] is False
        assert names & management == (management if mode == "classic" else set())
        assert names & run_only == (run_only if runner else set())
        if common is None:
            common = names - management - run_only
        assert names - management - run_only == common
        history = tools["taffish_list_history"]["inputSchema"]["properties"]
        assert history["scope"]["enum"] == ["user"] and "systemHome" not in history
        assert ("userHome" in history) == (mode == "classic")
        assert planners | {"taffish_check_execution"} <= common
        assert replies[10]["result"]["isError"] and replies[11]["result"]["isError"]
        for name in (management | run_only) - names:
            blocked = replies[name]["result"]
            assert blocked["isError"] and "unavailable in this MCP mode" in blocked["content"][0]["text"]
        for guide in [safety, replies[7]["result"]["instructions"]] + [
                replies[uri]["result"]["contents"][0]["text"]
                for uri in ("hub/install-model", "mcp/help", "mcp/tool-groups")]:
            assert "this connection" in guide.lower()
            assert ("taffish_request_run_review" in guide) == runner
        assert "taf install PACKAGE SELECTOR --dry-run" in replies["hub/install-model"]["result"]["contents"][0]["text"]
        assert "Repair is CLI-only" in safety
        assert len(tools) == len(replies[2]["result"]["tools"])
        for name, tool in tools.items():
            a = tool["annotations"]
            assert all(type(a[key]) is bool for key in ("readOnlyHint", "destructiveHint",
                                                        "idempotentHint", "openWorldHint")), name
            assert a["readOnlyHint"] is (name not in management | run), name
            if name in planners:
                assert not a["destructiveHint"] and a["idempotentHint"]
                assert "dryRun" not in tool["inputSchema"]["properties"]
                assert tool["inputSchema"]["additionalProperties"] is False
            if name in ("taffish_install_app", "taffish_uninstall_app", "taffish_build_project"):
                assert a["destructiveHint"] and not a["idempotentHint"]
            if name in ("taffish_install_app", "taffish_update_index"):
                assert a["openWorldHint"]
        for name in ("taffish_get_app_interface", "taffish_plan_invocation"):
            properties = tools[name]["inputSchema"]["properties"]
            assert properties["provenanceSha256"]["type"] == "string", properties
        if mode == "classic":
            sync = tools["taffish_update_index"]["inputSchema"]["properties"]["syncInterfaceCatalog"]
            assert sync["type"] == "boolean" and "manifest" in sync["description"].lower(), sync
        if runner:
            legacy = tools["taffish_run_plan"]["description"]
            assert all(key in legacy for key in ("taffish_request_run_review",
                                                 "taffish_start_approved_run", "taffish_get_run_result"))
        selectors = {"taffish_get_app_interface", "taffish_locate_app"} | planners
        for name in selectors | (names & {"taffish_install_app", "taffish_uninstall_app"}):
            selector = tools[name]["inputSchema"]["properties"]["version"]
            assert selector["type"] == "string" and "vv1.2.3-r1" in selector["description"], name
        for name in ("taffish_inspect_app", "taffish_summarize_app_usage",
                     "taffish_inspect_project", "taffish_summarize_project_usage"):
            props = tools[name]["inputSchema"]["properties"]
            assert ("releaseMaxBytes" in props) == (name == "taffish_inspect_project")
            keys = ["helpMaxBytes"] + (["releaseMaxBytes"] if "releaseMaxBytes" in props else [])
            for key in keys:
                field = props[key]
                assert (field["type"], field["minimum"], field["default"]) == ("integer", 0, 262144), name
        overrides = {"userHome", "systemHome"}
        if mode == "classic":
            connection = replies[5]["result"]["structuredContent"]["connection"]
            assert connection["home_override"] and Path(connection["user_home"]) == root / "unused"
            assert overrides <= tools["taffish_inspect_app"]["inputSchema"]["properties"].keys()
            assert "target/" in tools["taffish_build_project"]["description"]
            publish = replies[8]["result"]["messages"][0]["content"]["text"]
            for guide in (tools["taffish_build_project"]["description"], safety, prompt, publish):
                assert "taffish.toml" in guide and "[dependencies]" in guide and "ask" in guide.lower()
        else:
            assert all(overrides.isdisjoint(t["inputSchema"]["properties"]) for t in tools.values())
            assert replies[5]["result"]["isError"] is True
        help_result = replies[4]["result"]
        help_text = help_result["content"][0]["text"]
        assert help_text == help_result["structuredContent"]["text"]
        assert "structuredContent.ok" in help_text
        assert all(key in help_text for key in ("binding.diagnostics", "binding.assessment.effects",
                                                "slotResolution.helpQuery", "slotResolution.trail"))
        for guide in (help_text, replies[6]["result"]["messages"][0]["content"]["text"],
                      replies[7]["result"]["instructions"]):
            assert all(token in guide for token in ("taffish_get_app_interface", "kind=app",
                                                    "taffish_plan_invocation", "taffish_compile_app_invocation"))
        assert "Validate candidate" not in tools["taffish_compile_app_invocation"]["description"]
    assert not any((root / name).exists() for name in ("user", "system", "unused"))



def search_pages(root):
    """Check projection, exact version identity, continuation and full compatibility."""
    index = root / "user/index/current.json"
    index.parent.mkdir(parents=True)
    packages = {}
    for i in range(6):
        name, version = f"demo-{i}", "v1.0-r1"
        record = dict(name=name, kind="tool", version_id=version, command={"name": "taf-" + name},
                      meta=dict(summary="中文" * 200, keywords=["illustration"]),
                      source={"html_url": "https://example.invalid/tree/here"})
        packages[name] = dict(name=name, latest=version, versions={version: record})
    index.write_text(json.dumps(dict(schema_version="taffish.index/v1", packages=packages, commands={})))
    before = index.read_bytes()
    name = "taffish_search_apps"

    def call(key, **args):
        return request(key, "tools/call", name=name, _meta=META, arguments=args)

    rows = exchange(root, [
        call(0, query="demo"), call(1, query="demo", compact=True),
        call(2, query="demo", compact=True, offset=5),
        call(3, query="demo", compact=True, offset=7),
        call(4, query="illustration", compact=True, limit=1),
        call(5, query="tree", compact=True),
        call(6, query="demo", offset=1, limit=2, compact=False),
        call(7, query="demo", compact=True, offset=-1),
        call(8, query="demo", compact="false"),
        call(9, query="demo", compact=True, limit=0),
        call(10, query="demo", compact=True, offset="2"),
    ], "readonly")
    assert before == index.read_bytes()
    full, first, last, empty, keyword, missing, page = [
        rows[i]["result"]["structuredContent"] for i in range(7)]
    assert full["total"] == 6 and full["limit"] == 20 and "nextOffset" not in full
    assert full["matches"][0]["record"]["meta"]["summary"] == "中文" * 200
    assert page["matches"] == full["matches"][1:3]
    assert (first["total"], first["offset"], first["nextOffset"]) == (6, 0, 5)
    assert last["offset"] == 5 and last["nextOffset"] is None
    assert empty["total"] == 6 and missing["total"] == 0
    for data in [empty, missing]:
        assert data["matches"] == [] and data["nextOffset"] is None
    assert len(keyword["matches"]) == keyword["nextOffset"] == 1
    assert "meta.keywords" in keyword["matches"][0]["matched_fields"]
    joined = first["matches"] + last["matches"]
    keys = ("name", "version_id", "kind", "command")
    assert [tuple(row[k] for k in keys) for row in joined] == [
        tuple(row[k] for k in keys) for row in full["matches"]]
    assert all("record" not in row and len(row["summary"]) <= 160 for row in joined)
    for i in (7, 8, 9, 10):
        assert rows[i]["result"]["isError"], rows[i]


def package_previews(root):
    """Use a local index and check that previews never write."""
    home = root / "user"
    index = home / "index/current.json"
    index.parent.mkdir(parents=True)
    name, version = "preview-demo", "1.0-r1"
    command = "taf-" + name
    record = dict(name=name, kind="tool", version="1.0", release=1, version_id=version,
                  tag="v" + version, license="MIT", command={"name": command},
                  source={"local_path": str(root / "unavailable")},
                  repository_url="https://example.invalid/preview-demo",
                  dependencies={"missing-demo": "2.0-r1"})
    package = dict(name=name, latest=version, command={"name": command}, versions={version: record})
    index.write_text(json.dumps(dict(schema_version="taffish.index/v1", packages={name: package},
                                     commands={command: dict(package=name, version=version)})))

    def snapshot():
        return {f.relative_to(root): (f.stat().st_mtime_ns, f.read_bytes() if f.is_file() else None)
                for f in root.rglob("*")}

    for suffix in ("plan_install", "plan_uninstall", "install_app", "uninstall_app"):
        preview_only = suffix.startswith("plan_")
        invalid = [("target", {"target": " \t"}), ("targets", {"targets": [name, "\r\n"]}),
                   ("version", {"target": name, "version": " "}),
                   ("force", {"target": name, "force": "false"}),
                   ("dryRun", {"target": name, "dryRun": True if preview_only else 0})]
        if "uninstall" not in suffix:
            invalid.append(("installDependencies", {"target": name, "installDependencies": None}))
        # Omitting dryRun must still preview, even on a classic connection.
        cases = [{"target": name, "force": True}] + [args for _, args in invalid]
        before = snapshot()
        rows = exchange(root, [
            request(i, "tools/call", name="taffish_" + suffix, _meta=META, arguments=args)
            for i, args in enumerate(cases)
        ], "readonly" if preview_only else "classic")
        assert snapshot() == before
        data = rows[0]["result"]["structuredContent"]
        assert data["ok"] and data["dry_run_p"], (suffix, data)
        for i, (field, _) in enumerate(invalid, 1):
            result = rows[i]["result"]
            assert result["isError"], (suffix, field, result)
            error = result["structuredContent"]["error"]
            assert error["kind"] == "business-error" and field in error["message"], (suffix, error)

    for mode, suffix, options in [("readonly", "plan_install", {}),
                                  ("classic", "install_app", {"dryRun": True})]:
        def preview(i, **args):
            return request(i, "tools/call", name="taffish_" + suffix, _meta=META,
                           arguments=dict(options, **args))

        before = snapshot()
        rows = exchange(root, [
            preview(1, target=name, force=True),
            preview(2, targets=[name], version=version, installDependencies=False),
            preview(3, target=name, targets=[command]),
            preview(4, targets=[name, command], version="9.9-r2"),
        ], mode)
        assert snapshot() == before
        for i in (3, 4):
            assert rows[i]["result"]["isError"], rows[i]
        for i, enabled, status in [(1, True, "unresolved"), (2, False, "skipped")]:
            data = rows[i]["result"]["structuredContent"]
            assert data["ok"] and data["dry_run_p"], data
            item, = data["results"]
            assert item["version_id"] == version and item["install_dependencies_p"] is enabled
            dep, = item["dependency_preview"]
            assert dep["query"] == "missing-demo" and dep["status"] == status, dep
            assert item["path_effects"]["launcher_file"] == "create", item

    launcher = home / "bin" / (command + "-v" + version)
    launcher.parent.mkdir()
    launcher.write_bytes(b"existing file\n")

    def preview_existing():
        before = snapshot()
        rows = exchange(root, [
            request(i, "tools/call", name="taffish_plan_install", _meta=META,
                    arguments=dict(target=name, force=force))
            for i, force in enumerate((True, False))
        ], "readonly")
        assert snapshot() == before
        return rows

    for row in preview_existing().values():
        data = row["result"]["structuredContent"]
        assert data["ok"] is False and data["error"]["kind"] == "install-error", data
        assert launcher.name in data["error"]["message"], data

    # Only a launcher belonging to this installation can be replaced.
    launcher.unlink()
    env = dict(os.environ, TAFFISH_USER_HOME=str(home),
               TAFFISH_SYSTEM_HOME=str(root / "system"), TAFFISH_CONFIG="")
    for args in (("new", name, "--tool", "--version", "1.0", "--release", "1"),
                 ("install", "--from", str(root / name))):
        subprocess.run([os.environ["TAF_BIN"], *args], env=env, cwd=root,
                       check=True, capture_output=True, timeout=45)
    assert launcher.is_file()
    rows = preview_existing()
    assert rows[0]["result"]["structuredContent"]["results"][0]["path_effects"]["launcher_file"] == "replace"
    assert rows[1]["result"]["structuredContent"]["ok"] is False


def identity(root):
    # A receipt declaring a different digest must not override observed bytes.
    home = root / "system"
    home.mkdir()
    receipt = home / "install-receipt.toml"
    receipt.write_text('format_version = 1\nscope = "system"\ntaffish_mcp_sha256 = "'
                       + "f" * 64 + '"\n', encoding="utf-8")
    result = exchange(root, [
        request(1, "tools/call", name="taffish_get_version", _meta=META,
                arguments={"scope": "system", "includeIdentity": True}),
    ], "readonly")[1]["result"]["structuredContent"]
    assert result["connection"]["scope"] == "system"
    data = result["identity"]
    actual = hashlib.sha256(MCP.read_bytes()).hexdigest()
    assert data["disk_sha256"] == data["startup_sha256"] == actual, data
    assert data["startup_file_unchanged"] and data["same_bytes"]
    assert Path(data["executable"]).samefile(MCP)
    assert data["receipt_sha256"] == hashlib.sha256(receipt.read_bytes()).hexdigest()
    assert data["receipt_mcp_sha256"] == "f" * 64


with tempfile.TemporaryDirectory(dir=os.environ.get("TAFFISH_TEST_TMP_ROOT")) as work:
    protocols(Path(work))
    project_build(Path(work))
    references(Path(work))
    positional_examples(Path(work))
    native_feedback(Path(work))
    shell_pages(Path(work))
    examples(Path(work))
    permissions(Path(work))
    identity(Path(work))
    package_previews(Path(work))
    search_pages(Path(work) / "search")
