"""Check shipped reference bytes and both stdio protocol shapes outside a checkout."""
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


def exchange(root, messages, mode="classic"):
    env = dict(os.environ, TAFFISH_USER_HOME=str(root / "user"),
               TAFFISH_SYSTEM_HOME=str(root / "system"), TAFFISH_CONFIG="",
               TAFFISH_MCP_MODE=mode)
    env.pop("TAFFISH_SOURCE_DIR", None)
    env.pop("TAFFISH_MCP_RUNNER", None)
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
    spec = responses["taffish-project-spec"]["result"]["contents"][0]["text"]
    assert all(term in spec for term in ("GitLab", "taf publish", "GitHub", "<taf-app:", "command_mode"))
    first = responses["first-page"]["result"]["structuredContent"]["text"]
    assert spec.startswith(first) and all(flag in first for flag in ("--repair", "--system", "--dry-run"))
    assert not any((root / name).exists() for name in ("user", "system"))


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
    compiled = exchange(root, calls, "readonly")
    for i, fragment in enumerate(["echo hello", 'echo "hello World"', "example-command",
                                  "taf-example-v1.0.0-r1 --compile", 'echo "hello Ada"']):
        data = compiled[i]["result"]["structuredContent"]
        assert data["ok"] and fragment in data["shell"]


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


def permissions(root):
    for mode in ("classic", "readonly", "execute"):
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
        ], mode)
        prompt = replies[1]["result"]["messages"][0]["content"]["text"]
        names = {t["name"] for t in replies[2]["result"]["tools"]}
        safety = replies[3]["result"]["contents"][0]["text"]
        assert ("taffish_create_project" in names) == (mode == "classic")
        assert ("taffish_build_project" in names) == (mode == "classic")
        assert ("taffish_create_project" in prompt) == (mode == "classic")
        assert "taffish_run_plan" not in names  # No runner configured.
        assert "Repair is CLI-only" in safety
        tools = {t["name"]: t for t in replies[2]["result"]["tools"]}
        for name in ("taffish_get_app_interface", "taffish_locate_app"):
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
        for guide in (help_text, replies[6]["result"]["messages"][0]["content"]["text"],
                      replies[7]["result"]["instructions"]):
            assert all(token in guide for token in ("taffish_get_app_interface", "kind=app",
                                                    "taffish_plan_invocation", "taffish_compile_app_invocation"))
        assert "Validate candidate" not in tools["taffish_compile_app_invocation"]["description"]


with tempfile.TemporaryDirectory(dir=os.environ.get("TAFFISH_TEST_TMP_ROOT")) as work:
    protocols(Path(work))
    project_build(Path(work))
    references(Path(work))
    examples(Path(work))
    permissions(Path(work))
