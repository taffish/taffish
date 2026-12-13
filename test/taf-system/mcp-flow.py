"""Read-only Flow understanding. No child calls, external services or real data."""
import importlib
import json
import sys

sys.dont_write_bytecode = True
m = importlib.import_module("mcp-interface")
catalog = m.fixture.catalog
raw = catalog.CWL.with_name("interface-v1.cwl").read_bytes()
child = json.loads(raw)["taffish:app"]
pinned = f"taf-{m.APP}-v{m.VERSION}"


def content(row):
    assert not row["isError"], row
    return row["structuredContent"]


def check_preview_boundary(f):
    args = dict(target=pinned, args=["--count", "-1"])
    preview, = m.tool_calls(f, "taffish_compile_app_invocation", args)
    body = content(preview)
    assert body["ok"] and body["compiled"] and body["args"] == args["args"]
    assert body["executed"] is False and body["app_option_validity"] == "unknown"
    assert "unknown" in preview["content"][0]["text"] and "planId" not in body
    plan, = m.tool_calls(f, "taffish_plan_invocation", dict(
        kind="app", appRef=pinned, entry="#main", scenario="count",
        interfaceSha256=catalog.digest(raw), values={"sample_count": -1}))
    assert content(plan)["status"] == "invalid" and not content(plan)["executionEligible"]
    bad, = m.tool_calls(f, "taffish_validate_source", dict(
        source="ARGS\n<!(--/-i)input>\nRUN\n<taffish>\n: ::input::\n"))
    assert not content(bad)["ok"] and "input" in content(bad)["error"]["message"]
    assert "input" in bad["content"][0]["text"] and "failed" in bad["content"][0]["text"]


def check_steps(f):
    source = """ARGS
<!(--/-n)number>
RUN
<taffish>
# [[taf: taf-not-a-call ]]
[[taf: taf-contract-demo --compile --quiet --count "::number::" ]] | [[taf: %s --count 3 ]] > 'out file' 2>&1
[[taf: taf-not-installed ]] || [[taf: taf-contract-demo --unknown --quiet ]]
""" % pinned
    args = dict(source=source)
    rows = m.tool_calls(f, "taffish_summarize_source", args, dict(args, step=1, scenario="count"),
                        dict(args, step=2), dict(args, step=3), dict(args, step=4),
                        dict(args, step=0), dict(args, step=2, scenario="typo"))
    view = content(rows[0])
    flow = view["flow"]
    assert len(view["taf_calls"]) == 2 and len(flow["steps"]) == 4, view
    assert flow["phase"] == "compile-before-body" and "child" not in flow
    a, b, c, d = flow["steps"]
    assert a["explicit_compile"] and a["pipe_to"] == 2 and b["pipe_from"] == 1
    assert [r["effect"] for r in b["redirects"]] == ["truncate", "duplicate"]
    assert b["redirects"][0]["target"] == "out file"
    assert c["after"] == d["before"] == "||" and d["pipe_from"] is None
    local, exact, missing, partial = [content(r)["flow"]["child"] for r in rows[1:5]]
    assert local["version_source"] == "local-alias" and local["app_ref"] == pinned, local
    assert exact["version_source"] == "explicit" and exact["help_query"] == local["help_query"]
    count, quiet = local["inputs"]
    assert count["source"] == "parameter" and count["words"][0]["name"] == "number", count
    assert quiet["listed"] and quiet["words"][0]["value"] is True
    assert not local["override_proven"] and exact["inputs"][0]["words"][0]["value"] == "3"
    assert missing["status"] == "unavailable" and partial["inputs"][1]["source"] == "unknown"
    assert rows[5]["isError"] and rows[6]["isError"]
    path = f.root / "input.taf"
    path.write_text(source)
    row, = m.tool_calls(f, "taffish_summarize_file", dict(path=str(path), step=2))
    assert content(row)["flow"]["child"] == exact
    row, = m.tool_calls(f, "taffish_summarize_source", dict(
        source="<taffish>\n[[taf: taf-first ]] | [[taf: taf-second ]] < other.txt\n"))
    flow = content(row)["flow"]
    second = flow["steps"][1]
    assert second["pipe_from"] is None and second["redirects"][0]["target"] == "other.txt"
    assert "stdin" in flow["notice"] and "Static" in row["content"][0]["text"]


def parent_project(f):
    doc = json.loads(raw)
    app = dict(appName="parent", command="taf-parent", version="1.0.0-r1",
               repository="https://github.com/taffish/parent")
    doc["taffish:app"] = app
    doc["baseCommand"] = [app["command"]]
    form = doc["taffish:form"]
    form["entry"] = dict(origin="taffish-native", dispatch="flow")

    def slot(key, target, provided="sample_count"):
        return dict(key=key, marker="@"+key+":", uses=["count"], evidence=["fixture"],
                    doc="The parent supplies a count.", target=dict(target, entry="#main"),
                    provided=[dict(input=provided)])
    form["slots"] = [slot("one", child), slot("two", child),
                     slot("old", dict(child, version="0.1.0-r2")),
                     slot("foreign", dict(child, repository="https://github.com/other/"+m.APP)),
                     slot("typo", child, "missing"), slot("self", app)]
    f.cli("new", "parent", "--flow", "--version", "1.0.0", "--repo", app["repository"], cwd=f.root)
    folder = f.root / "parent"
    (folder / "src/main.taf").write_text(f.source_text("parent", app["version"]))
    data = catalog.encode(doc)
    (folder / "docs/interface.cwl").write_bytes(data)
    f.cli("install", "--from", str(folder))
    return dict(target="parent", entry="#main", scenario="count", interfaceSha256=catalog.digest(data))


def check_slots(f, args):
    rows = m.query(f, *(dict(args, slot=k) for k in ("one", "two", "old", "foreign", "typo", "self")))
    view = content(rows[0])
    one, two, old, foreign, typo, cycle = [content(row)["slotResolution"] for row in rows]
    assert one["helpResolved"] and one["helpQuery"] == two["helpQuery"] and two["slot"] == "two"
    assert one["provided"] == [{"input": "sample_count"}] and len(one["trail"]) == 1
    assert not one["overrideProven"] and not one["forwarded"]
    assert not old["helpResolved"] and "helpQuery" not in old
    assert foreign["reason"] == "target-mismatch" and typo["reason"] == "provided-mismatch"
    assert cycle["cycle"] and not cycle["helpResolved"]
    child_page, repeated, bad, no_hash = m.query(
        f, one["helpQuery"], dict(args, slot="one", trail=one["trail"]), dict(args, slot="absent"),
        dict(target="parent", entry="#main", scenario="count", slot="one"))
    assert content(child_page)["appRef"] == pinned
    assert content(repeated)["slotResolution"]["cycle"] and bad["isError"] and no_hash["isError"]
    plan = dict(kind="app", appRef=view["appRef"], interfaceSha256=args["interfaceSha256"],
                entry="#main", scenario="count", values={"sample_count": 3})
    plain, transfer, unknown = m.tool_calls(f, "taffish_plan_invocation", plan,
                                            dict(plan, context={"slot": "one"}),
                                            dict(plan, context={"slot": "missing"}))
    assert content(plain)["binding"]["assessment"]["callScope"] == "parent-only"
    report = content(transfer)
    assert not report["assessment"]["fullCall"] and not report["assessment"]["predict"]
    assert report["argv"] == [] and not report["executionEligible"] and "planId" not in report
    assert unknown["isError"]


if __name__ == "__main__":
    installation = m.fixture.Installation("mcp-flow", bundled=raw)
    installation.install(m.APP, m.VERSION)
    check_preview_boundary(installation)
    parent = parent_project(installation)
    installation.index_path.unlink()
    check_steps(installation)
    check_slots(installation, parent)
    print("Flow: source, dataflow, installed child, slot identity and parent-only plans passed")
