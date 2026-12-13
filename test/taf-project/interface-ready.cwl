{
  "cwlVersion": "v1.2",
  "$namespaces": {"taffish": "https://taffish.com/ns/cwl#"},
  "taffish:profile": "help-v1-draft5",
  "taffish:app": {
    "name": "contract-demo",
    "command": "taf-contract-demo",
    "version": "0.1.0-r1",
    "repository": "https://github.com/taffish/contract-demo"
  },
  "taffish:revision": 1,
  "taffish:status": "ready",
  "taffish:entryCoverage": "partial",
  "taffish:baseLanguage": "en",
  "class": "CommandLineTool",
  "id": "#main",
  "label": "Interface validation fixture",
  "doc": "A synthetic counter used to check project descriptions without running the described tool.",
  "baseCommand": ["taf-contract-demo"],
  "inputs": [
    {
      "id": "sample_count", "type": "int", "default": 1,
      "label": "Count", "doc": "Print this many items; use zero for an empty result.",
      "inputBinding": {"prefix": "--count", "position": 1}
    },
    {
      "id": "quiet", "type": "boolean", "default": false,
      "label": "Quiet", "doc": "Suppress progress messages.",
      "inputBinding": {"prefix": "--quiet", "position": 2}
    }
  ],
  "outputs": [],
  "taffish:coverage": {"inputs": "partial", "outputs": "unreported"},
  "taffish:verification": [],
  "taffish:form": {
    "entry": {"kind": "callable", "targets": []},
    "aliases": [], "groups": [],
    "rules": [{
      "key": "nonnegative", "severity": "error",
      "assert": {"op": "ge", "ref": {"input": "sample_count"}, "value": 0},
      "doc": "A count must be nonnegative.", "evidence": ["Synthetic counter contract."]
    }],
    "scenarios": [{
      "key": "count", "level": "basic", "kind": "query",
      "label": "Print a count", "doc": "Print a result with no input stream.",
      "context": {"stdin": "unused", "doc": "No data stream is required."},
      "inputs": [{"input": "sample_count"}, {"input": "quiet"}],
      "common": [{"input": "sample_count"}], "rules": [], "suggestions": [],
      "examples": [{
        "key": "zero", "completeness": "complete", "doc": "Request an empty result.",
        "context": {"stdin": {"provided": false}},
        "values": [{"ref": {"input": "sample_count"}, "value": 0}]
      }],
      "results": ["text"], "evidence": ["Synthetic counter contract."]
    }],
    "results": [{
      "key": "text", "kind": "stdout", "quantity": "one",
      "label": "Counted items", "doc": "The selected number of items is printed on stdout.",
      "evidence": ["Synthetic counter contract."]
    }],
    "coverage": {
      "rules": "partial", "scenarios": "partial", "results": "partial", "bindings": "partial",
      "basis": "Only the count example is described."
    }
  }
}
