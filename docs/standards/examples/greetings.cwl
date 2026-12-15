{
  "cwlVersion": "v1.2",
  "$namespaces": {
    "taffish": "https://taffish.com/ns/cwl#"
  },
  "taffish:profile": "help-v1",
  "taffish:status": "ready",
  "taffish:baseLanguage": "en",
  "taffish:app": {
    "repository": "https://github.com/taffish/greetings",
    "appName": "greetings",
    "version": "0.1.0-r1",
    "command": "taf-greetings"
  },
  "taffish:revision": 1,
  "taffish:entryCoverage": "complete",
  "taffish:entryBasis": "The example defines two subcommands and no default operation.",
  "taffish:evidence": [
    {
      "key": "example",
      "doc": "TAFFISH help-v1 examples, greetings 0.1.0-r1. The two fixed phrases are fictional."
    }
  ],
  "$graph": [
    {
      "class": "CommandLineTool",
      "id": "#hello",
      "label": "Greet the reader",
      "doc": "Print a greeting at the start of a session.",
      "baseCommand": [
        "taf-greetings",
        "hello"
      ],
      "inputs": [],
      "outputs": [],
      "taffish:coverage": {
        "inputs": "complete",
        "outputs": "complete",
        "bindings": "complete",
        "rules": "complete",
        "scenarios": "complete",
        "results": "complete",
        "effects": "complete",
        "basis": "This fictional subcommand takes no options or data and writes only to stdout."
      },
      "taffish:form": {
        "entry": {
          "origin": "upstream",
          "dispatch": "program"
        },
        "scenarios": [
          {
            "key": "hello",
            "level": "basic",
            "kind": "query",
            "label": "Greet the reader",
            "doc": "Print a greeting at the start of a session.",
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
                "doc": "Use the fixed command words alone.",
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
              "example"
            ]
          }
        ],
        "results": [
          {
            "key": "text",
            "kind": "stdout",
            "quantity": "one",
            "label": "Printed text",
            "doc": "Print the line Hello! to standard output.",
            "evidence": [
              "example"
            ]
          }
        ]
      }
    },
    {
      "class": "CommandLineTool",
      "id": "#bye",
      "label": "Say goodbye",
      "doc": "Print a farewell at the end of a session.",
      "baseCommand": [
        "taf-greetings",
        "bye"
      ],
      "inputs": [],
      "outputs": [],
      "taffish:coverage": {
        "inputs": "complete",
        "outputs": "complete",
        "bindings": "complete",
        "rules": "complete",
        "scenarios": "complete",
        "results": "complete",
        "effects": "complete",
        "basis": "This fictional subcommand takes no options or data and writes only to stdout."
      },
      "taffish:form": {
        "entry": {
          "origin": "upstream",
          "dispatch": "program"
        },
        "scenarios": [
          {
            "key": "bye",
            "level": "basic",
            "kind": "query",
            "label": "Say goodbye",
            "doc": "Print a farewell at the end of a session.",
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
                "doc": "Use the fixed command words alone.",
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
              "example"
            ]
          }
        ],
        "results": [
          {
            "key": "text",
            "kind": "stdout",
            "quantity": "one",
            "label": "Printed text",
            "doc": "Print the line Goodbye! to standard output.",
            "evidence": [
              "example"
            ]
          }
        ]
      }
    }
  ]
}
