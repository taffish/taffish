{
  "cwlVersion": "v1.2",
  "$namespaces": {
    "taffish": "https://taffish.com/ns/cwl#"
  },
  "taffish:profile": "help-v1",
  "taffish:app": {
    "command": "taf-contract-demo",
    "version": "0.1.0-r1",
    "repository": "https://github.com/taffish/contract-demo",
    "appName": "contract-demo"
  },
  "taffish:revision": 1,
  "taffish:status": "ready",
  "taffish:entryCoverage": "complete",
  "taffish:baseLanguage": "en",
  "class": "CommandLineTool",
  "id": "#main",
  "label": "Interface validation fixture",
  "doc": "A synthetic counter used to check project descriptions without running the described tool.",
  "baseCommand": [
    "taf-contract-demo"
  ],
  "inputs": [
    {
      "id": "sample_count",
      "type": "int",
      "default": 1,
      "label": "Count",
      "doc": "Purpose: Set the number of items to print.\nValue: A nonnegative integer in items.\nIf omitted: Print one item.\nConditions: Zero requests empty output.\nExample: 3",
      "inputBinding": {
        "prefix": "--count",
        "position": 1
      }
    },
    {
      "id": "quiet",
      "type": "boolean",
      "default": false,
      "label": "Quiet",
      "doc": "Purpose: Suppress progress.\nValue: A switch with no extra value.\nIf omitted: Progress may be displayed.\nConditions: This does not affect the count.\nExample: Enable --quiet.",
      "inputBinding": {
        "prefix": "--quiet",
        "position": 2
      }
    }
  ],
  "outputs": [],
  "taffish:coverage": {
    "inputs": "complete",
    "outputs": "complete",
    "bindings": "complete",
    "scenarios": "complete",
    "results": "complete",
    "rules": "complete",
    "effects": "complete",
    "basis": "This synthetic fixture has two options, no files and no native writes."
  },
  "taffish:form": {
    "entry": {
      "origin": "upstream",
      "dispatch": "program"
    },
    "rules": [
      {
        "key": "nonnegative",
        "severity": "error",
        "assert": {
          "op": "ge",
          "ref": {
            "input": "sample_count"
          },
          "value": 0
        },
        "doc": "A count must be nonnegative.",
        "evidence": [
          "fixture"
        ]
      }
    ],
    "scenarios": [
      {
        "key": "count",
        "level": "basic",
        "kind": "query",
        "label": "Print a count",
        "doc": "Print a result with no input stream.",
        "context": {
          "stdin": "unused",
          "doc": "No data stream is required."
        },
        "inputs": [
          {
            "input": "sample_count"
          },
          {
            "input": "quiet"
          }
        ],
        "common": [
          {
            "input": "sample_count"
          }
        ],
        "examples": [
          {
            "key": "zero",
            "completeness": "complete",
            "doc": "Request an empty result.",
            "context": {
              "stdin": {
                "provided": false
              }
            },
            "values": [
              {
                "ref": {
                  "input": "sample_count"
                },
                "value": 0
              }
            ]
          }
        ],
        "results": [
          "text"
        ],
        "evidence": [
          "fixture"
        ],
        "inputScope": "closed",
        "interaction": {
          "requires": [],
          "doc": "This counter needs no interactive session."
        }
      }
    ],
    "results": [
      {
        "key": "text",
        "kind": "stdout",
        "quantity": "one",
        "label": "Counted items",
        "doc": "The selected number of items is printed on stdout.",
        "evidence": [
          "fixture"
        ]
      }
    ]
  },
  "taffish:entryBasis": "The synthetic counter has only one entry.",
  "taffish:evidence": [
    {
      "key": "fixture",
      "doc": "Synthetic counter 0.1.0-r1, defined by this test fixture. No program is run."
    }
  ]
}
