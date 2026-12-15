{
  "cwlVersion": "v1.2",
  "$namespaces": {
    "taffish": "https://taffish.com/ns/cwl#"
  },
  "taffish:profile": "help-v1",
  "taffish:status": "ready",
  "taffish:baseLanguage": "en",
  "taffish:app": {
    "repository": "https://github.com/taffish/counter-flow",
    "appName": "counter-flow",
    "version": "0.1.0-r1",
    "command": "taf-counter-flow"
  },
  "taffish:revision": 1,
  "taffish:entryCoverage": "complete",
  "taffish:entryBasis": "The example Flow exposes one operation with one optional step block.",
  "taffish:evidence": [
    {
      "key": "flow_script",
      "doc": "TAFFISH help-v1 examples, counter-flow 0.1.0-r1, src/main.taf with the optional count block."
    },
    {
      "key": "counter_fixture",
      "doc": "TAFFISH test/taf-project/interface-v1.cwl, contract-demo 0.1.0-r1, #main."
    }
  ],
  "class": "CommandLineTool",
  "id": "#main",
  "label": "Print three items",
  "doc": "Use the fixed count while optionally changing the child’s progress display.",
  "baseCommand": [
    "taf-counter-flow"
  ],
  "inputs": [],
  "outputs": [],
  "taffish:coverage": {
    "inputs": "complete",
    "outputs": "complete",
    "bindings": "complete",
    "rules": "partial",
    "scenarios": "complete",
    "results": "complete",
    "effects": "complete",
    "basis": "The example defines one fixed child call and no parent data files. The wrapper uses temporary scripts. Repeated count options have not been checked.",
    "gaps": [
      {
        "key": "repeated_count",
        "area": "rules",
        "impact": "review",
        "slots": [
          "count"
        ],
        "doc": "Check how the child handles repeated --count options before trying to replace the fixed count."
      }
    ]
  },
  "taffish:form": {
    "entry": {
      "origin": "taffish-native",
      "dispatch": "flow"
    },
    "scenarios": [
      {
        "key": "three",
        "level": "basic",
        "kind": "query",
        "label": "Print three items",
        "doc": "Use the fixed count while optionally changing the child’s progress display.",
        "context": {
          "stdin": "unused",
          "doc": "No input stream is needed."
        },
        "inputScope": "closed",
        "inputs": [],
        "common": [],
        "examples": [
          {
            "key": "plain",
            "completeness": "complete",
            "doc": "Omit the optional step block.",
            "context": {
              "stdin": {
                "provided": false
              }
            },
            "values": []
          }
        ],
        "results": [
          "text"
        ],
        "evidence": [
          "flow_script",
          "counter_fixture"
        ]
      }
    ],
    "results": [
      {
        "key": "text",
        "kind": "stdout",
        "quantity": "one",
        "label": "Printed text",
        "doc": "The counter prints three items on stdout with the block omitted or with --quiet. The switch suppresses progress only.",
        "evidence": [
          "flow_script",
          "counter_fixture"
        ]
      }
    ],
    "slots": [
      {
        "key": "count",
        "marker": "@count:",
        "uses": [
          "three"
        ],
        "doc": "Omit this block for the fixed call. Use @count: --quiet @: to suppress progress. The Flow supplies --count 3 before any block arguments. Avoid a second --count because precedence is unknown.",
        "evidence": [
          "flow_script",
          "counter_fixture"
        ],
        "target": {
          "command": "taf-contract-demo",
          "version": "0.1.0-r1",
          "repository": "https://github.com/taffish/contract-demo",
          "appName": "contract-demo",
          "entry": "#main"
        },
        "provided": [
          {
            "input": "sample_count"
          }
        ]
      }
    ]
  }
}
