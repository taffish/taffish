"""Exercise the author checks through the development CLI, without publishing."""
import json
import os
from pathlib import Path
import subprocess
import sys


taf = Path(sys.argv[1]).resolve()
root = Path(sys.argv[2]).resolve() / "taf-project-interface-regression"
root.mkdir()
project = root / "contract-demo"
doc = project / "docs/interface.cwl"
ready = Path(__file__).with_name("interface-ready.cwl").read_bytes()
env = dict(os.environ, TAFFISH_LANGUAGE="en", GIT_ALLOW_PROTOCOL="file")


def expect(code, marker, *args, cwd=project):
    result = subprocess.run([taf, *args], cwd=cwd, env=env, timeout=30,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    text = result.stdout.decode("utf-8", errors="replace")
    assert result.returncode == code and marker in text, (args, result.returncode, text)
    return text


expect(0, "contract-demo", "new", "contract-demo", "--flow", cwd=root)
template = json.loads(doc.read_bytes())
assert template["taffish:profile"] == "help-v1"
assert template["taffish:app"]["appName"] == "contract-demo"
assert template["taffish:status"] == "template"
doc.unlink()
expect(0, "missing", "check")
for target in (root / "missing.cwl", Path(__file__).with_name("interface-ready.cwl").resolve()):
    doc.symlink_to(target)
    expect(1, "regular file", "check")
    doc.unlink()
doc.mkdir()
expect(1, "regular file", "check")
doc.rmdir()
os.mkfifo(doc)
expect(1, "regular file", "check")
doc.unlink()
doc.write_bytes(ready)
doc.parent.rename(project / "actual-docs")
doc.parent.symlink_to("actual-docs")
expect(1, "regular file", "check")
doc.unlink()
expect(0, "missing", "check")
expect(1, "docs must be included as a regular file", "publish", "--dry-run")
doc.symlink_to("absent.cwl")
expect(1, "regular file", "check")
doc.unlink()
doc.parent.unlink()
doc.parent.symlink_to("missing-docs")
expect(1, "docs/help.md", "check")
doc.parent.unlink()
(project / "actual-docs").rename(doc.parent)

draft = json.loads(ready)
scene = draft["taffish:form"]["scenarios"][0]
ref = {"input": "sample_count"}
rule = dict(draft["taffish:form"]["rules"][0], key="zero")
rule["assert"] = {"op": "eq", "ref": ref, "value": 0}
scene["rules"] = [rule]
scene["suggestions"] = [{"ref": ref, "value": 6, "doc": "Suggested count."}]
doc.write_text(json.dumps(draft), encoding="utf-8")
expect(1, "suggestions/0/value", "check")
expect(1, "suggestions/0/value", "publish", "--dry-run")
scene["suggestions"][0]["value"] = 0
doc.write_text(json.dumps(draft), encoding="utf-8")
expect(0, "ready", "check")
rule["assert"] = {"op": "any", "args": [rule["assert"],
                  {"op": "eq", "ref": {"input": "quiet"}, "value": True}]}
scene["suggestions"][0]["value"] = 6
doc.write_text(json.dumps(draft), encoding="utf-8")
expect(0, "ready", "check")
draft["taffish:form"]["rules"][0]["assert"] = {"op": "ne", "ref": ref, "value": 1}
doc.write_text(json.dumps(draft), encoding="utf-8")
expect(1, "inputs/sample_count/default", "check")

draft = json.loads(ready)
draft["taffish:form"]["coverage"]["bindings"] = "complete"
flag = draft["inputs"][1]
flag["taffish:cli"] = {"long": "--quiet", "short": "-q", "origin": "local"}
for binding, warn in (({}, True), ({"prefix": "--other"}, True),
                      ({"position": 2, "prefix": "-q"}, False)):
    flag["inputBinding"] = binding
    doc.write_text(json.dumps(draft), encoding="utf-8")
    output = expect(0, "ready", "check")
    assert ("Author note" in output) == warn, output
    if warn:
        assert "inputs/quiet" in output, output
        expect(1, "requires a ready help-v1", "publish", "--dry-run", "--create-repo")

# CWL binds nonempty boolean lists through their array prefix or separator.
draft = json.loads(ready)
ref = {"input": "features"}
field = {"id": "features", "type": "boolean[]", "inputBinding": {"position": 5}}
draft["inputs"].append(field)
form = draft["taffish:form"]
scene = form["scenarios"][0]
scene["inputs"].append(ref)
scene["examples"][0]["values"].append({"ref": ref, "value": [False, False]})
emitted = {"op": "emitted", "ref": ref}
rule = dict(form["rules"][0], key="list-argument", doc="Check the example's binding.")
form["rules"].append(rule)
for assertion, code in ((emitted, 1), ({"op": "not", "arg": emitted}, 0)):
    rule["assert"] = assertion
    doc.write_text(json.dumps(draft), encoding="utf-8")
    expect(code, "violates rule" if code else "ready", "check")
    expect(1, "violates rule" if code else "requires a ready help-v1",
           "publish", "--dry-run", "--create-repo")
rule["assert"] = emitted
for binding in ({"prefix": "--features"}, {"itemSeparator": ","}):
    field["inputBinding"] = binding
    doc.write_text(json.dumps(draft), encoding="utf-8")
    expect(0, "ready", "check")

# A declared local path makes emission knowable without opening the resource.
# Use the same complete example and hard rule at both author entry points.
file_value = {"class": "File", "path": "missing example.txt"}
directory = {"class": "Directory", "path": "example dir"}
for kind, value, binding, error in (
        ("File", file_value, {"position": -2147483648}, None),
        ("Directory", directory, {"prefix": "--dir", "position": 2147483647}, None),
        ("File[]", [file_value], {"prefix": "--files"}, None),
        ("Directory[]", [directory], {"position": 0}, None),
        ("File", {"class": "File", "location": "example.txt"}, {"position": 0}, "cannot verify"),
        ("File", file_value, {"position": -2147483649}, "signed 32-bit integer"),
        ("File", file_value, {"position": 2147483648}, "signed 32-bit integer")):
    field.update(type=kind, inputBinding=binding)
    scene["examples"][0]["values"][-1]["value"] = value
    doc.write_text(json.dumps(draft), encoding="utf-8")
    code = 1 if error else 0
    expect(code, error or "ready", "check")
    expect(1, error or "requires a ready help-v1", "publish", "--dry-run", "--create-repo")

# One real CLI field and one descriptive field. Only the first needs a binding.
for array in (False, True):
    draft = json.loads(ready)
    field = {"name": "run.threads", "type": "int",
             "taffish:cli": {"long": "--threads", "origin": "local"}}
    record = {"type": "record", "fields": [field, {"name": "note", "type": "string?"}]}
    schema = {"type": "array", "items": record} if array else record
    draft["inputs"].append({"id": "sample", "type": ["null", schema]})
    form = draft["taffish:form"]
    scene = form["scenarios"][0]
    ref = {"input": "sample"}
    scene["inputs"].append(ref)
    item = {"run.threads": 3}
    scene["examples"][0]["values"].append({"ref": ref, "value": [item] if array else item})
    doc.write_text(json.dumps(draft), encoding="utf-8")
    expect(0, "ready", "check")
    form["coverage"]["bindings"] = "complete"
    doc.write_text(json.dumps(draft), encoding="utf-8")
    expect(1, "inputs/sample/run.threads", "check")
    expect(1, "inputs/sample/run.threads", "publish", "--dry-run")
    field["inputBinding"] = {"prefix": "--threads", "position": 3}
    doc.write_text(json.dumps(draft), encoding="utf-8")
    expect(0, "ready", "check")
    if not array:
        leaf = {"input": "sample", "path": ["note"]}
        rule = dict(form["rules"][0], key="note-state")
        rule["assert"] = {"op": "all", "args": [
            {"op": "eq", "ref": leaf, "value": None},
            {"op": "not", "arg": {"op": "supplied", "ref": leaf}},
        ]}
        scene["rules"] = [rule]
        doc.write_text(json.dumps(draft), encoding="utf-8")
        expect(0, "ready", "check")
        item["note"] = None
        doc.write_text(json.dumps(draft), encoding="utf-8")
        expect(1, "violates rule", "check")
        scene["examples"][0]["values"].pop()
        doc.write_text(json.dumps(draft), encoding="utf-8")
        expect(1, "cannot verify", "check")

# Padding is valid JSON whitespace. Crossing the limit is the only difference.
limit = 32 * 1024 * 1024
doc.write_bytes(ready.ljust(limit, b" "))
expect(0, "ready", "check")
with doc.open("ab") as stream:
    stream.write(b" ")
expect(1, str(limit), "check")
expect(1, str(limit), "publish", "--dry-run")

# A frozen, English descriptor can be published. Its example is a real assertion.
v1 = json.loads(Path(__file__).with_name("interface-v1.cwl").read_bytes())
doc.write_text(json.dumps(v1), encoding="utf-8")
expect(0, "ready", "check")
expect(0, "contract-demo", "publish", "--dry-run", "--create-repo")
v1["taffish:form"]["scenarios"][0]["examples"][0]["values"][0]["value"] = -1
doc.write_text(json.dumps(v1), encoding="utf-8")
expect(1, "interface.cwl", "check")
expect(1, "interface.cwl", "publish", "--dry-run")
