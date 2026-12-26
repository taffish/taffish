# Writing help-v1 descriptions for Tools and Flows

[中文](../zh-CN/help-v1-examples.md) · [Project specification](taffish-project-spec.md#app-parameter-description) · [Argument forwarding](argument-passing.md)

Starting with TAFFISH 0.13.0, `taf new` creates `docs/interface.cwl`. Check the commands, inputs and results for the exact packaged version before completing the template in English. The examples below use fictional projects and repository URLs to illustrate identity checks. You can follow along without downloading, installing or running any example App.

## Set up a practice directory

Start at the root of a TAFFISH source checkout. Check that both `taf` and `taffish` are at 0.13.1. Use the same shell throughout. The examples write the practice projects in a new temporary directory.

```sh
repo=$PWD
work=$(mktemp -d) && cd "$work" || exit 1
taf new contract-demo --tool --version 0.1.0
taf new greetings --tool --version 0.1.0
taf new counter-flow --flow --version 0.1.0
```

The generated `template` can pass `taf check`. Even a publication dry run requires `ready`. The commit selected for publication must contain the matching description. Both Tools below keep the placeholder programs from the scaffold so you can see the limits of static checking.

## A single-entry Tool with a zero value

In the [counter description](../../../test/taf-project/interface-v1.cwl), find the `zero` example under scenario `count` in `#main`. Omitting `sample_count` gives the CWL default of 1. Explicitly setting it to 0 produces `--count 0`. The `quiet` input defaults to false and emits `--quiet` only when enabled. An empty `outputs` array means no CWL collection ports are declared. Read `taffish:form.results` to find the result, in this case on standard output.

```sh
cp "$repo/test/taf-project/interface-v1.cwl" contract-demo/docs/interface.cwl
(cd contract-demo && taf check)
```

## A Tool with two subcommands

The [greetings example](../examples/greetings.cwl) declares the project identity and evidence once at the root. Each process in `$graph` has its own fixed words, scenarios and results. Choose `#bye` to say goodbye. Its `baseCommand` is `["taf-greetings", "bye"]`. Callers must choose between `#hello` and `#bye` because the tool has no default operation. Use `#main` only for an established primary operation or a real help entry.

```sh
cp "$repo/docs/standards/examples/greetings.cwl" greetings/docs/interface.cwl
(cd greetings && taf check)
```

## A Flow with a fixed child call

In the practice project, replace the contents of `counter-flow/src/main.taf` with these two lines.

```taf
<taffish>
[[taf: taf-contract-demo-v0.1.0-r1 --count 3 ]]
```

Append this section to `counter-flow/taffish.toml`. Include the packaging revision. If a `[dependencies]` section already exists, merge the entry into it.

```toml
[dependencies]
taf-contract-demo = "0.1.0-r1"
```

```sh
(cd counter-flow && taf check && taffish src/main.taf > fixed.sh)
```

Find `taf-contract-demo-v0.1.0-r1 --compile --count 3` in `counter-flow/fixed.sh`. This project still uses the template. When describing a fixed call, document the Flow's own scenario and result, set `entry.dispatch` to `flow` and omit `slots` when users cannot supply a step block. The child owns its options, defaults and rules.

## A Flow with an optional step block

Now replace `counter-flow/src/main.taf` with the following text. Keep the same dependency. The declaration `<(@:)count>` accepts a block of arguments. The position of `::(@:)count::` determines where they go.

```taf
ARGS
<(@:)count>
RUN
<taffish>
[[taf: taf-contract-demo-v0.1.0-r1 --count 3 ::(@:)count:: ]]
```

```sh
cp "$repo/docs/standards/examples/counter-flow.cwl" counter-flow/docs/interface.cwl
(cd counter-flow && taf check &&
  taffish src/main.taf > plain.sh &&
  taffish src/main.taf @count: --quiet @: > quiet.sh)
```

Compare the child commands in `plain.sh` and `quiet.sh`. The first retains `--count 3`. The second appends `--quiet` after it. These commands only generate shell text. Compare the results with `taffish:form.slots` in the [complete Flow description](../examples/counter-flow.cwl).

| Field | Meaning in this Flow |
| --- | --- |
| `key`, `marker`, `uses` | The slot key is `count`. The block starts with `@count:` and ends with `@:`. It applies to the parent's `three` scenario. Give distinct steps separate slots even if they call the same child. |
| `target` | Match `repository`, `appName`, `version`, `command` and `entry` together to identify `#main` in `contract-demo` version `0.1.0-r1`. Never guess the latest version. |
| `provided` | The Flow supplies 3 for the child's `sample_count` input. A second `--count` has unknown precedence, so `rules` is `partial` and the review gap applies only to this slot. |

If the target is unknown, document the known forwarding behavior, omit `target` and `provided`, and add a dedicated `impact=review` gap in `taffish:coverage.gaps`. List just this slot key in `slots` and lower coverage for the affected dimension. Add a `binding` gap if you cannot establish faithful argument forwarding.

The `slots` metadata produces no arguments. To [inspect an installed Flow step](mcp-interface-spec.md#inspecting-flow-steps), supply the parent description digest, entry, scenario and slot key. A true `slotResolution.helpResolved` confirms a match for child help only. Follow the returned `helpQuery` and carry the `trail` across hops. A parent preview cannot establish delivery to the child or permission to execute.

## Before using a real project

The last `taf check` for each of the three projects should report `ready`. Here `complete` covers the fictional operations only. For a real release, also check wrapper help, version queries and compilation previews. Mark entry coverage as partial if you omit known entries. Compare each entry and basic scenario against the matching version's help, dispatch and outputs. Check omitted values, boundary values, file writes and overwrite risks. Record compilation and actual runs separately. Replace the templates, placeholder programs and example evidence before preparing a real release.
