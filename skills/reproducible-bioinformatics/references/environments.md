# Choose a tool and its environment per step

Preserve the user's method, version constraints, platform and existing orchestration. Treat tool availability, usage evidence and installation authority as separate questions.

## Identify the gap

| Observation | Next move |
| --- | --- |
| Public search misses the App | Check spelling, command aliases, release and [Index fallback](hub.md#published-index-fallback). Continue with an existing installation or another source for that program. |
| App exists but the interface or a parameter is missing | Read [same-version help](#find-usage-evidence). Keep the release. A missing description cannot justify an upgrade. |
| Command cannot be found | Identify the actual host, job environment, PATH, scope and selected executable. A login shell, compute job and MCP can differ. |
| A `taf-*` command loses arguments or cannot see a host file | Check [wrapper quoting and mounts](workflows.md#wrapper-arguments-and-mounts) before changing the environment. |
| Tool exists but the requested version or method is incompatible | Preserve the baseline. Explain the gap and propose a separately labeled migration or alternative with a comparison plan. |

## Choose the least disruptive viable option

For reproduction, try to recover the original environment first. For a new step with comparable choices, prefer a pinned TAFFISH App, then a trusted digest-pinned image, a locked package environment such as Conda or Mamba, a verified release binary, an existing system tool or a documented source build. Adapt that order to actual evidence, platform support, cluster policy, licensing, cost and user preference. A verified existing environment can be the strongest choice.

| Delivery | Evidence worth keeping |
| --- | --- |
| TAFFISH | Exact App and packaging release including `-rN`, resolved launcher, origin and commit, interface identity when used, backend and relevant image or platform. See [local checks](local.md). |
| Container | Registry and image digest, selected architecture, runtime, relevant mounts and writable destinations. A moving tag can change. |
| Conda or Mamba | Preserve the original specification and available lock or explicit package records with channels, versions, builds, platform and separately installed dependencies. An environment name or loose YAML leaves resolution open. A different platform may need a separate resolution and comparison. |
| Release binary, module or system tool | Actual executable used by the job, version, package or module build and source, platform and artifact checksum if available. Record how another user can obtain it. A PATH entry alone is machine-specific. |
| Source or custom script | Repository and immutable revision or file digest, local changes, runtime, dependencies, build inputs and any relevant build options. |

When moving platforms, keep the original environment record intact. For example, a Linux package lock identifies the Linux baseline. Label a native macOS resolution as a separate migration and compare its outputs against that baseline.

Keep original records private. Redact credentials, user-specific prefixes and private identifiers from shared copies. Record missing fields as unknown. Never invent a digest or infer the installed build from a search result.

## Find usage evidence

Use the actual release's stored help, supplied help output or official manual for the selected command and subcommand. Match the wrapper and upstream version separately. Check versioned release notes for renamed flags or changed defaults. Community answers are leads. A paper may justify a method without documenting CLI syntax.

If facts are missing, identify the exact help section needed. Even `--help` or `--version` may start a program or container. Prefer stored text for read-only requests. Never fetch or execute an unknown binary to fill a gap. With no matching evidence, keep the uncertain option out of runnable suggestions.

## Keep a mixed workflow coherent

1. Keep the existing Flow, Shell script, Snakemake rule or Nextflow process. Change only the affected step. Define its input and output contract, working directory, streams, environment and failure behavior. Keep environment changes local to that step.
2. Record one selected source for each step. During planning, offer alternatives. During a repeat, stop at an unresolved pin. Never silently choose a different program from PATH. Keep independent work moving where possible.
3. In a [TAFFISH Flow](workflows.md#make-a-reusable-flow), `[dependencies]` tracks TAFFISH commands discovered through `[[taf:...]]`. Keep other requirements in an accompanying environment record or existing project manifest. Do not add fictitious `taf-` packages. A successful `taf check` cannot verify external installations.
4. Check file visibility, schema, units, ordering, output collisions and error propagation at each boundary. Capture [what was verified](reproducibility.md) and what still needs a target-machine check. If a TAFFISH package appears later, compare its semantics before replacing a working step.

For example, a Flow can keep its TAFFISH steps around a lab's existing table formatter. Preserve the formatter's locked environment, the expected column names and the check for duplicate keys. If only its version string survives, report that the build still needs identification.
