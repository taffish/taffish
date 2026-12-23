# project/new

`project/new.lisp` implements `project-new`, which generates a new taf-app project skeleton.

## Role

`taf new` creates a project that authors can check and build locally. For a tool or flow, it writes an English `help-v1` template with the project identity, the wrapper as the first command word and `#main` as an initial entry. Replace the placeholders with verified [inputs, usages, results and evidence](../../../standards/en/taffish-project-spec.md#app-parameter-description) before marking it `ready`. The separate `docs/help.md` supplies terminal help.

```text
<project>/
  taffish.toml
  src/main.taf
  docs/help.md
  docs/interface.cwl
  README.md
  LICENSE
  .gitignore
  release.md
  target/.gitkeep
  docker/Dockerfile                 optional
  .github/workflows/build-image.yml optional
```

The generated `.gitignore` ignores `/target/*` and keeps `!/target/.gitkeep`. The command wrapper and snapshot stay available for local tests. When adopting these rules in an older app, remove any previously tracked generated files from the Git index separately.

## Input Arguments

`project-new` uses `han.args` to parse arguments:

| Argument | Default | Role |
| --- | --- | --- |
| `--tool` / `-t` | false | Create a tool. |
| `--flow` / `-f` | false | Create a flow. |
| `--version` / `-v` | `0.1.0` | Initial version. |
| `--release` / `-r` | `1` | Initial release; must be a positive integer. |
| `--license` / `-l` | `Apache-2.0` | License template. |
| `--repo` / `-g` | default GitHub URL | Repository URL. |
| `--image` / `-i` | nil | Explicit container image. |
| `--docker` / `-d` | false | Write a Dockerfile and set the image reference in `taffish.toml`. |
| `--no-actions` | false | Do not generate GitHub Actions. |

If neither tool nor flow is specified, flow is created by default.

## taffish.toml Generation

`%make-taffish-toml-string` generates core metadata:

1. `[package]`
2. `[repository]`
3. `[command]`
4. `[runtime]`
5. Optional `[container]`
6. `[smoke]`, generated and required when `[container]` declares `image` or `dockerfile`

It intentionally does not generate optional ecosystem metadata sections such as
`[meta]` and `[upstream]`. The default skeleton should stay small and locally
usable. Hub maintainers can add those sections manually when preparing an app
for public discovery, categorization, and upstream provenance tracking.

Tool default:

```toml
[runtime]
pipe = true
command_mode = true
```

Flow default:

```toml
[runtime]
pipe = false
command_mode = false
```

## main.taf Generation

Flow default:

```taf
<taffish>
echo '<flow>[name: version] Hello, World!'
```

Tool default:

```taf
<taf-app:shell>
echo '<tool>[name: version] Hello, World!'
```

If image is set, the tool entry becomes `taf-app:container:<image>`.

## Docker And Actions

`taf new My_Tool --tool --docker` writes `docker/Dockerfile` and, unless you pass
`--no-actions`, `.github/workflows/build-image.yml`. It does not build an image.

The default repository and image names use lowercase letters and replace underscores
with hyphens. The project keeps the name `My_Tool`. Its default image reference is
`ghcr.io/taffish/my-tool:0.1.0-r1`. Use `--image` to change the reference.
Setting `--repo` alone changes only the source repository.

The Actions workflow reads and validates `taffish.toml`, then builds every
declared platform on a native GitHub-hosted runner. The generated template maps
`linux/amd64` to `ubuntu-24.04` and `linux/arm64` to
`ubuntu-24.04-arm`; unknown platforms fail instead of falling back to QEMU.

`[container].build_platforms` is treated as the complete publication contract.
The final manifest is created only when all declared, source-commit-specific
platform images are available, and its platform set is verified after
publication. Manual `workflow_dispatch` supports `source_ref` and a `platforms`
subset for retrying one failed architecture without rebuilding successful
architectures. Existing app repositories are not rewritten when this generator
changes.

Containerized projects also get a default smoke template:

```toml
[smoke]
backend = "docker"
timeout = 60
exist = ["TODO"]
test = ["TODO --help"]
```

Before running `taf check`, replace all `TODO` placeholders with real checks.
Keep at least one entry in `exist` or `test`. The check validates these declarations
without starting a container.

## License

Currently only the Apache-2.0 template is supported. Other licenses are errors.

## Modification Guide

When changing `project/new`, also check:

1. Whether `project/check` still accepts the new skeleton, except for intended placeholders such as default smoke TODO values.
2. Whether `project/build` can build the new skeleton.
3. Whether `project/publish` can publish the new skeleton.
4. Whether Hub index generation needs to adapt to new fields.
5. Whether default Actions still match the current GitHub/GHCR strategy.
