(in-package :taf.core)

;;;; ============================================================
;;;; project / new.lisp
;;;; ============================================================

(defun %error-diagnostic-p (diagnostic)
  (eql :error (han.args:arg-diagnostic-kind diagnostic)))

(defun %diagnostic-option-text (diagnostic args-result)
  (let* ((position (han.args:arg-diagnostic-position diagnostic))
         (tokens (han.args:args-input-tokens
                  (han.args:args-result-input args-result))))
    (when (and (integerp position)
               (<= 0 position)
               (< position (length tokens)))
      (han.args:arg-token-text (aref tokens position)))))

(defun %check-args-result (args-result)
  (dolist (diagnostic (han.args:args-result-diagnostics args-result))
    (when (%error-diagnostic-p diagnostic)
      (let ((option (or (%diagnostic-option-text diagnostic args-result)
                        "<unknown>")))
        (case (han.args:arg-diagnostic-code diagnostic)
          (:missing-option-value
           (%project-error "new-option-value" :option option))
          (:conflict
           (%project-error "new-option-conflict" :option option))
          (otherwise
           (%project-error
            "new-arguments"
            :detail (han.args:arg-diagnostic-message diagnostic)))))))
  args-result)

;;;; taffish.toml
(defparameter *default-container-platforms*
  "linux/amd64,linux/arm64")

(defun %make-smoke-toml-lines ()
  (list "[smoke]"
        "backend = \"docker\""
        (format nil "timeout = ~A" *default-smoke-timeout*)
        "exist = [\"TODO\"]"
        "test = [\"TODO --help\"]"
        ""))

(defun %make-taffish-toml-string
    (name tool-or-flow version release license repository-url image docker-p)
  (let ((container-p (or image docker-p)))
    (format nil "~{~A~^~%~}"
            (append
             (list "[package]"
                   (format nil "name = \"~A\"" name)
                   (format nil "kind = \"~A\"" (case tool-or-flow
                                                 (:tool "tool")
                                                 (:flow "flow")))
                   (format nil "version = \"~A\"" version)
                   (format nil "release = ~A" release)
                   (format nil "license = \"~A\"" license)
                   "main = \"src/main.taf\""
                   ""
                   "[repository]"
                   (format nil "url = \"~A\"" repository-url)
                   ""
                   "[command]"
                   (format nil "name = \"taf-~A\"" name)
                   "")
             (case tool-or-flow
               (:tool '("[runtime]"
                        "pipe = true"
                        "command_mode = true"
                        ""))
               (:flow '("[runtime]"
                        "pipe = false"
                        "command_mode = false"
                        "")))
             (when container-p
               (list "[container]"))
             (if (and container-p image)
                 (list (format nil "image = \"~A\"" image)))
             (when (and container-p docker-p)
               (list "dockerfile = \"docker/Dockerfile\""))
             (when (and container-p docker-p)
               (list (format nil "build_platforms = \"~A\""
                             *default-container-platforms*)))
             (when container-p
               (list ""))
             (when container-p
               (%make-smoke-toml-lines))))))

;;;; src/main.taf
(defun %make-src-main-flow-string (name version)
  (format nil "<taffish>~%echo '<flow>[~A: ~A] Hello, World!'" name version))

(defun %make-src-main-tool-string (name version image)
  (format nil "<taf-app:~A>~%echo '<tool>[~A: ~A] Hello, World!'"
          (if image (format nil "container:~A" image) "shell")
          name version))

(defun %make-src-main-string (name tool-or-flow version image)
  (case tool-or-flow
    (:flow (%make-src-main-flow-string name version))
    (:tool (%make-src-main-tool-string name version image))))

;; DOCKERFILE
(defun %make-dockerfile-string (name)
  (format nil "FROM ~A

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \\
 && apt-get install -y --no-install-recommends \\
      ca-certificates \\
      curl \\
      git \\
      build-essential \\
 && rm -rf /var/lib/apt/lists/*

WORKDIR /root

ENV TAFFISH_ENV=TAFFISH
ENV TAFFISH_NAME=~A"
          (%default-base-container-image)
          name))

;;;; README.md
(defun %make-readme-string (name)
  (format nil "# ~A~%~%A TAFFISH app project.~%" name))

;;;; LICENSE
(defun %normalize-license-id (license)
  (cond
    ((or (null license)
         (string-equal license "Apache-2.0")
         (string-equal license "Apache"))
     "Apache-2.0")
    (t
     (%project-error "new-license-template"
                     :license (%project-repr license)))))

(defun %make-apache-2.0-license-string ()
  (format nil "~{~A~%~}"
          '("                                 Apache License"
            "                           Version 2.0, January 2004"
            "                        http://www.apache.org/licenses/"
            ""
            "   TERMS AND CONDITIONS FOR USE, REPRODUCTION, AND DISTRIBUTION"
            ""
            "   1. Definitions."
            ""
            "      \"License\" shall mean the terms and conditions for use, reproduction,"
            "      and distribution as defined by Sections 1 through 9 of this document."
            ""
            "      \"Licensor\" shall mean the copyright owner or entity authorized by"
            "      the copyright owner that is granting the License."
            ""
            "      \"Legal Entity\" shall mean the union of the acting entity and all"
            "      other entities that control, are controlled by, or are under common"
            "      control with that entity. For the purposes of this definition,"
            "      \"control\" means (i) the power, direct or indirect, to cause the"
            "      direction or management of such entity, whether by contract or"
            "      otherwise, or (ii) ownership of fifty percent (50%) or more of the"
            "      outstanding shares, or (iii) beneficial ownership of such entity."
            ""
            "      \"You\" (or \"Your\") shall mean an individual or Legal Entity"
            "      exercising permissions granted by this License."
            ""
            "      \"Source\" form shall mean the preferred form for making modifications,"
            "      including but not limited to software source code, documentation"
            "      source, and configuration files."
            ""
            "      \"Object\" form shall mean any form resulting from mechanical"
            "      transformation or translation of a Source form, including but"
            "      not limited to compiled object code, generated documentation,"
            "      and conversions to other media types."
            ""
            "      \"Work\" shall mean the work of authorship, whether in Source or"
            "      Object form, made available under the License, as indicated by a"
            "      copyright notice that is included in or attached to the work"
            "      (an example is provided in the Appendix below)."
            ""
            "      \"Derivative Works\" shall mean any work, whether in Source or Object"
            "      form, that is based on (or derived from) the Work and for which the"
            "      editorial revisions, annotations, elaborations, or other modifications"
            "      represent, as a whole, an original work of authorship. For the purposes"
            "      of this License, Derivative Works shall not include works that remain"
            "      separable from, or merely link (or bind by name) to the interfaces of,"
            "      the Work and Derivative Works thereof."
            ""
            "      \"Contribution\" shall mean any work of authorship, including"
            "      the original version of the Work and any modifications or additions"
            "      to that Work or Derivative Works thereof, that is intentionally"
            "      submitted to Licensor for inclusion in the Work by the copyright owner"
            "      or by an individual or Legal Entity authorized to submit on behalf of"
            "      the copyright owner. For the purposes of this definition, \"submitted\""
            "      means any form of electronic, verbal, or written communication sent"
            "      to the Licensor or its representatives, including but not limited to"
            "      communication on electronic mailing lists, source code control systems,"
            "      and issue tracking systems that are managed by, or on behalf of, the"
            "      Licensor for the purpose of discussing and improving the Work, but"
            "      excluding communication that is conspicuously marked or otherwise"
            "      designated in writing by the copyright owner as \"Not a Contribution.\""
            ""
            "      \"Contributor\" shall mean Licensor and any individual or Legal Entity"
            "      on behalf of whom a Contribution has been received by Licensor and"
            "      subsequently incorporated within the Work."
            ""
            "   2. Grant of Copyright License. Subject to the terms and conditions of"
            "      this License, each Contributor hereby grants to You a perpetual,"
            "      worldwide, non-exclusive, no-charge, royalty-free, irrevocable"
            "      copyright license to reproduce, prepare Derivative Works of,"
            "      publicly display, publicly perform, sublicense, and distribute the"
            "      Work and such Derivative Works in Source or Object form."
            ""
            "   3. Grant of Patent License. Subject to the terms and conditions of"
            "      this License, each Contributor hereby grants to You a perpetual,"
            "      worldwide, non-exclusive, no-charge, royalty-free, irrevocable"
            "      (except as stated in this section) patent license to make, have made,"
            "      use, offer to sell, sell, import, and otherwise transfer the Work,"
            "      where such license applies only to those patent claims licensable"
            "      by such Contributor that are necessarily infringed by their"
            "      Contribution(s) alone or by combination of their Contribution(s)"
            "      with the Work to which such Contribution(s) was submitted. If You"
            "      institute patent litigation against any entity (including a"
            "      cross-claim or counterclaim in a lawsuit) alleging that the Work"
            "      or a Contribution incorporated within the Work constitutes direct"
            "      or contributory patent infringement, then any patent licenses"
            "      granted to You under this License for that Work shall terminate"
            "      as of the date such litigation is filed."
            ""
            "   4. Redistribution. You may reproduce and distribute copies of the"
            "      Work or Derivative Works thereof in any medium, with or without"
            "      modifications, and in Source or Object form, provided that You"
            "      meet the following conditions:"
            ""
            "      (a) You must give any other recipients of the Work or"
            "          Derivative Works a copy of this License; and"
            ""
            "      (b) You must cause any modified files to carry prominent notices"
            "          stating that You changed the files; and"
            ""
            "      (c) You must retain, in the Source form of any Derivative Works"
            "          that You distribute, all copyright, patent, trademark, and"
            "          attribution notices from the Source form of the Work,"
            "          excluding those notices that do not pertain to any part of"
            "          the Derivative Works; and"
            ""
            "      (d) If the Work includes a \"NOTICE\" text file as part of its"
            "          distribution, then any Derivative Works that You distribute must"
            "          include a readable copy of the attribution notices contained"
            "          within such NOTICE file, excluding those notices that do not"
            "          pertain to any part of the Derivative Works, in at least one"
            "          of the following places: within a NOTICE text file distributed"
            "          as part of the Derivative Works; within the Source form or"
            "          documentation, if provided along with the Derivative Works; or,"
            "          within a display generated by the Derivative Works, if and"
            "          wherever such third-party notices normally appear. The contents"
            "          of the NOTICE file are for informational purposes only and"
            "          do not modify the License. You may add Your own attribution"
            "          notices within Derivative Works that You distribute, alongside"
            "          or as an addendum to the NOTICE text from the Work, provided"
            "          that such additional attribution notices cannot be construed"
            "          as modifying the License."
            ""
            "      You may add Your own copyright statement to Your modifications and"
            "      may provide additional or different license terms and conditions"
            "      for use, reproduction, or distribution of Your modifications, or"
            "      for any such Derivative Works as a whole, provided Your use,"
            "      reproduction, and distribution of the Work otherwise complies with"
            "      the conditions stated in this License."
            ""
            "   5. Submission of Contributions. Unless You explicitly state otherwise,"
            "      any Contribution intentionally submitted for inclusion in the Work"
            "      by You to the Licensor shall be under the terms and conditions of"
            "      this License, without any additional terms or conditions."
            "      Notwithstanding the above, nothing herein shall supersede or modify"
            "      the terms of any separate license agreement you may have executed"
            "      with Licensor regarding such Contributions."
            ""
            "   6. Trademarks. This License does not grant permission to use the trade"
            "      names, trademarks, service marks, or product names of the Licensor,"
            "      except as required for reasonable and customary use in describing the"
            "      origin of the Work and reproducing the content of the NOTICE file."
            ""
            "   7. Disclaimer of Warranty. Unless required by applicable law or"
            "      agreed to in writing, Licensor provides the Work (and each"
            "      Contributor provides its Contributions) on an \"AS IS\" BASIS,"
            "      WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or"
            "      implied, including, without limitation, any warranties or conditions"
            "      of TITLE, NON-INFRINGEMENT, MERCHANTABILITY, or FITNESS FOR A"
            "      PARTICULAR PURPOSE. You are solely responsible for determining the"
            "      appropriateness of using or redistributing the Work and assume any"
            "      risks associated with Your exercise of permissions under this License."
            ""
            "   8. Limitation of Liability. In no event and under no legal theory,"
            "      whether in tort (including negligence), contract, or otherwise,"
            "      unless required by applicable law (such as deliberate and grossly"
            "      negligent acts) or agreed to in writing, shall any Contributor be"
            "      liable to You for damages, including any direct, indirect, special,"
            "      incidental, or consequential damages of any character arising as a"
            "      result of this License or out of the use or inability to use the"
            "      Work (including but not limited to damages for loss of goodwill,"
            "      work stoppage, computer failure or malfunction, or any and all"
            "      other commercial damages or losses), even if such Contributor"
            "      has been advised of the possibility of such damages."
            ""
            "   9. Accepting Warranty or Additional Liability. While redistributing"
            "      the Work or Derivative Works thereof, You may choose to offer,"
            "      and charge a fee for, acceptance of support, warranty, indemnity,"
            "      or other liability obligations and/or rights consistent with this"
            "      License. However, in accepting such obligations, You may act only"
            "      on Your own behalf and on Your sole responsibility, not on behalf"
            "      of any other Contributor, and only if You agree to indemnify,"
            "      defend, and hold each Contributor harmless for any liability"
            "      incurred by, or claims asserted against, such Contributor by reason"
            "      of your accepting any such warranty or additional liability."
            ""
            "   END OF TERMS AND CONDITIONS"
            ""
            "   APPENDIX: How to apply the Apache License to your work."
            ""
            "      To apply the Apache License to your work, attach the following"
            "      boilerplate notice, with the fields enclosed by brackets \"[]\""
            "      replaced with your own identifying information. (Don't include"
            "      the brackets!)  The text should be enclosed in the appropriate"
            "      comment syntax for the file format. We also recommend that a"
            "      file or class name and description of purpose be included on the"
            "      same \"printed page\" as the copyright notice for easier"
            "      identification within third-party archives."
            ""
            "   Copyright [yyyy] [name of copyright owner]"
            ""
            "   Licensed under the Apache License, Version 2.0 (the \"License\");"
            "   you may not use this file except in compliance with the License."
            "   You may obtain a copy of the License at"
            ""
            "       http://www.apache.org/licenses/LICENSE-2.0"
            ""
            "   Unless required by applicable law or agreed to in writing, software"
            "   distributed under the License is distributed on an \"AS IS\" BASIS,"
            "   WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied."
            "   See the License for the specific language governing permissions and"
            "   limitations under the License.")))

(defun %make-license-string (license)
  (let ((normalized-license (%normalize-license-id license)))
    (cond
      ((string= normalized-license "Apache-2.0")
       (%make-apache-2.0-license-string))
      (t
       (%project-error "new-license" :license (%project-repr license))))))

;;;; .gitignore
(defun %make-gitignore-string ()
  "*.fasl
*.dx64fsl
*.lx64fsl
.DS_Store
release.md
/target/*
!/target/.gitkeep
")

;;;; release.md
(defun %make-release-string ()
  "# TODO: release summary

Describe what changed in this release.

## Changes

- TODO

## Reproducibility

- TODO
")

;;;; help.md
(defun %make-help-string (name)
  (format nil "# ~A Help

Usage:
  taf-~A [-h | --help]
  taf-~A [-v | --version]
  taf-~A [ARGS...]
  taf-~A -- [ARGS...]
  taf-~A --compile [ARGS...]

Options:
  -h, --help       Show this help
  -v, --version    Show package and command version
  --compile        Print generated shell code instead of running it
  --               Pass following arguments to the .taf program
"
          name name name name name name))

;;;; .github/workflows/build-image.yml
(defun %make-github-actions-build-image-workflow-string ()
  (format nil "~{~A~%~}"
          '("name: Build container image"
            ""
            "on:"
            "  push:"
            "    tags:"
            "      - \"v*\""
            "  workflow_dispatch:"
            "    inputs:"
            "      source_ref:"
            "        description: \"Git ref to build; defaults to the triggering ref\""
            "        required: false"
            "        type: string"
            "      platforms:"
            "        description: \"Optional comma-separated subset to rebuild\""
            "        required: false"
            "        type: string"
            ""
            "permissions:"
            "  contents: read"
            "  packages: write"
            ""
            "env:"
            "  SOURCE_REF: ${{ inputs.source_ref || github.ref }}"
            "  REQUESTED_PLATFORMS: ${{ inputs.platforms || '' }}"
            ""
            "jobs:"
            "  prepare:"
            "    runs-on: ubuntu-24.04"
            "    outputs:"
            "      image: ${{ steps.taffish.outputs.image }}"
            "      dockerfile: ${{ steps.taffish.outputs.dockerfile }}"
            "      version_id: ${{ steps.taffish.outputs.version_id }}"
            "      source_commit: ${{ steps.taffish.outputs.source_commit }}"
            "      declared_platforms: ${{ steps.taffish.outputs.declared_platforms }}"
            "      platform_images: ${{ steps.taffish.outputs.platform_images }}"
            "      matrix: ${{ steps.taffish.outputs.matrix }}"
            "    steps:"
            "      - name: Checkout"
            "        uses: actions/checkout@v6"
            "        with:"
            "          ref: ${{ env.SOURCE_REF }}"
            ""
            "      - name: Validate taffish.toml and prepare native build matrix"
            "        id: taffish"
            "        shell: bash"
            "        run: |"
            "          source_commit=\"$(git rev-parse HEAD)\""
            "          printf 'source_commit=%s\\n' \"$source_commit\" >> \"$GITHUB_OUTPUT\""
            "          SOURCE_COMMIT=\"$source_commit\" python3 - <<'PY' >> \"$GITHUB_OUTPUT\""
            "          import json"
            "          import os"
            "          import re"
            "          import tomllib"
            "          from pathlib import Path"
            ""
            "          def parse_platforms(value, label):"
            "              if isinstance(value, str):"
            "                  items = [item.strip() for item in value.split(\",\")]"
            "              elif isinstance(value, list) and all(isinstance(item, str) for item in value):"
            "                  items = [item.strip() for item in value]"
            "              else:"
            "                  raise SystemExit(f\"{label} must be a comma-separated string or string array\")"
            "              if not items or any(not item for item in items) or len(items) != len(set(items)):"
            "                  raise SystemExit(f\"{label} must be non-empty and unique\")"
            "              return items"
            ""
            "          data = tomllib.loads(Path(\"taffish.toml\").read_text(encoding=\"utf-8\"))"
            "          package = data.get(\"package\", {})"
            "          container = data.get(\"container\", {})"
            "          image = container.get(\"image\")"
            "          dockerfile = container.get(\"dockerfile\", \"docker/Dockerfile\")"
            "          version = package.get(\"version\")"
            "          release = package.get(\"release\")"
            "          if not isinstance(image, str) or not image.strip():"
            "              raise SystemExit(\"missing [container].image in taffish.toml\")"
            "          image = image.strip()"
            "          if not isinstance(dockerfile, str) or not dockerfile.strip():"
            "              raise SystemExit(\"[container].dockerfile must be a non-empty string\")"
            "          dockerfile = dockerfile.strip()"
            "          if not Path(dockerfile).is_file():"
            "              raise SystemExit(f\"container dockerfile does not exist: {dockerfile}\")"
            "          if not isinstance(version, str) or not version.strip():"
            "              raise SystemExit(\"missing [package].version in taffish.toml\")"
            "          if isinstance(release, bool) or not isinstance(release, int) or release < 1:"
            "              raise SystemExit(\"[package].release must be a positive integer\")"
            ""
            "          version_id = f\"{version.strip()}-r{release}\""
            "          repository, separator, image_tag = image.rpartition(\":\")"
            "          if not separator or not repository or image_tag != version_id:"
            "              raise SystemExit(f\"container image tag must be {version_id}: {image}\")"
            ""
            "          source_ref = os.environ.get(\"SOURCE_REF\", \"\")"
            "          expected_source_tag = f\"v{version_id}\""
            "          if source_ref.startswith(\"refs/tags/\"):"
            "              source_tag = source_ref.removeprefix(\"refs/tags/\")"
            "              if source_tag != expected_source_tag:"
            "                  raise SystemExit(f\"source tag {source_tag} does not match {expected_source_tag}\")"
            "          elif re.fullmatch(r\"v.+-r[1-9][0-9]*\", source_ref) and source_ref != expected_source_tag:"
            "              raise SystemExit(f\"source tag {source_ref} does not match {expected_source_tag}\")"
            ""
            "          current = container.get(\"build_platforms\")"
            "          legacy = container.get(\"platforms\")"
            "          if current is not None and legacy is not None:"
            "              if parse_platforms(current, \"build platforms\") != parse_platforms(legacy, \"legacy platforms\"):"
            "                  raise SystemExit(\"[container].build_platforms and legacy platforms disagree\")"
            "          raw_platforms = current if current is not None else legacy"
            "          if raw_platforms is None:"
            "              raw_platforms = \"linux/amd64,linux/arm64\""
            "          build_platforms = parse_platforms(raw_platforms, \"build platforms\")"
            ""
            "          runner_for = {"
            "              \"linux/amd64\": \"ubuntu-24.04\","
            "              \"linux/arm64\": \"ubuntu-24.04-arm\","
            "          }"
            "          unsupported = [platform for platform in build_platforms if platform not in runner_for]"
            "          if unsupported:"
            "              raise SystemExit(f\"unsupported native build platforms: {', '.join(unsupported)}\")"
            ""
            "          requested_raw = os.environ.get(\"REQUESTED_PLATFORMS\", \"\").strip()"
            "          selected_platforms = build_platforms"
            "          if requested_raw:"
            "              selected_platforms = parse_platforms(requested_raw, \"requested platforms\")"
            "              undeclared = [platform for platform in selected_platforms if platform not in build_platforms]"
            "              if undeclared:"
            "                  raise SystemExit(f\"requested platforms are not declared: {', '.join(undeclared)}\")"
            ""
            "          source_commit = os.environ[\"SOURCE_COMMIT\"]"
            "          platform_images = []"
            "          image_for = {}"
            "          for platform in build_platforms:"
            "              arch = platform.split(\"/\", 1)[1]"
            "              platform_image = f\"{repository}:taffish-{arch}-{source_commit}\""
            "              platform_images.append(platform_image)"
            "              image_for[platform] = platform_image"
            ""
            "          matrix = {\"include\": ["
            "              {"
            "                  \"platform\": platform,"
            "                  \"arch\": platform.split(\"/\", 1)[1],"
            "                  \"runner\": runner_for[platform],"
            "                  \"image\": image_for[platform],"
            "              }"
            "              for platform in selected_platforms"
            "          ]}"
            ""
            "          print(f\"image={image}\")"
            "          print(f\"dockerfile={dockerfile}\")"
            "          print(f\"version_id={version_id}\")"
            "          print(f\"declared_platforms={json.dumps(build_platforms, separators=(',', ':'))}\")"
            "          print(f\"platform_images={json.dumps(platform_images, separators=(',', ':'))}\")"
            "          print(f\"matrix={json.dumps(matrix, separators=(',', ':'))}\")"
            "          PY"
            ""
            "  build:"
            "    needs: prepare"
            "    strategy:"
            "      fail-fast: false"
            "      matrix: ${{ fromJSON(needs.prepare.outputs.matrix) }}"
            "    runs-on: ${{ matrix.runner }}"
            "    steps:"
            "      - name: Checkout"
            "        uses: actions/checkout@v6"
            "        with:"
            "          ref: ${{ needs.prepare.outputs.source_commit }}"
            ""
            "      - name: Set up Docker Buildx"
            "        uses: docker/setup-buildx-action@v4"
            ""
            "      - name: Log in to GHCR"
            "        uses: docker/login-action@v4"
            "        with:"
            "          registry: ghcr.io"
            "          username: ${{ github.actor }}"
            "          password: ${{ secrets.GITHUB_TOKEN }}"
            ""
            "      - name: Build and push native platform image"
            "        uses: docker/build-push-action@v7"
            "        with:"
            "          context: ."
            "          file: ${{ needs.prepare.outputs.dockerfile }}"
            "          platforms: ${{ matrix.platform }}"
            "          push: true"
            "          tags: ${{ matrix.image }}"
            "          cache-from: type=gha,scope=build-${{ matrix.arch }}"
            "          cache-to: type=gha,mode=max,scope=build-${{ matrix.arch }}"
            "          labels: |"
            "            org.opencontainers.image.source=https://github.com/${{ github.repository }}"
            "            org.opencontainers.image.revision=${{ needs.prepare.outputs.source_commit }}"
            "            org.opencontainers.image.version=${{ needs.prepare.outputs.version_id }}"
            "            org.opencontainers.image.description=TAFFISH app container image"
            ""
            "  manifest:"
            "    needs: [prepare, build]"
            "    runs-on: ubuntu-24.04"
            "    concurrency:"
            "      group: build-container-image-${{ needs.prepare.outputs.image }}"
            "      cancel-in-progress: false"
            "      queue: max"
            "    steps:"
            "      - name: Set up Docker Buildx"
            "        uses: docker/setup-buildx-action@v4"
            ""
            "      - name: Log in to GHCR"
            "        uses: docker/login-action@v4"
            "        with:"
            "          registry: ghcr.io"
            "          username: ${{ github.actor }}"
            "          password: ${{ secrets.GITHUB_TOKEN }}"
            ""
            "      - name: Verify declared platform images and publish final manifest"
            "        env:"
            "          IMAGE: ${{ needs.prepare.outputs.image }}"
            "          PLATFORM_IMAGES: ${{ needs.prepare.outputs.platform_images }}"
            "        run: |"
            "          python3 - <<'PY' > \"$RUNNER_TEMP/taffish-platform-images.txt\""
            "          import json"
            "          import os"
            "          for image in json.loads(os.environ[\"PLATFORM_IMAGES\"]):"
            "              print(image)"
            "          PY"
            "          mapfile -t images < \"$RUNNER_TEMP/taffish-platform-images.txt\""
            "          if [ \"${#images[@]}\" -eq 0 ]; then"
            "            echo \"no declared platform images were prepared\" >&2"
            "            exit 1"
            "          fi"
            "          for image in \"${images[@]}\"; do"
            "            docker buildx imagetools inspect \"$image\""
            "          done"
            "          docker buildx imagetools create --prefer-index=true \\"
            "            --tag \"$IMAGE\" \\"
            "            \"${images[@]}\""
            ""
            "      - name: Verify final manifest platforms"
            "        env:"
            "          IMAGE: ${{ needs.prepare.outputs.image }}"
            "          DECLARED_PLATFORMS: ${{ needs.prepare.outputs.declared_platforms }}"
            "        run: |"
            "          docker buildx imagetools inspect \"$IMAGE\" --raw > \"$RUNNER_TEMP/taffish-final-manifest.json\""
            "          python3 - <<'PY'"
            "          import json"
            "          import os"
            "          from pathlib import Path"
            ""
            "          expected = set(json.loads(os.environ[\"DECLARED_PLATFORMS\"]))"
            "          manifest = json.loads((Path(os.environ[\"RUNNER_TEMP\"]) / \"taffish-final-manifest.json\").read_text())"
            "          actual = set()"
            "          for entry in manifest.get(\"manifests\", []):"
            "              platform = entry.get(\"platform\", {})"
            "              architecture = platform.get(\"architecture\")"
            "              operating_system = platform.get(\"os\")"
            "              if architecture == \"unknown\":"
            "                  continue"
            "              if architecture and operating_system:"
            "                  actual.add(f\"{operating_system}/{architecture}\")"
            "          missing = sorted(expected - actual)"
            "          unexpected = sorted(actual - expected)"
            "          if missing:"
            "              raise SystemExit(f\"final manifest is missing declared platforms: {', '.join(missing)}\")"
            "          if unexpected:"
            "              raise SystemExit(f\"final manifest has unexpected platforms: {', '.join(unexpected)}\")"
            "          print(\"verified final manifest platforms:\", \", \".join(sorted(actual)))"
            "          PY"
            ""
            "      - name: GHCR visibility note"
            "        run: |"
            "          echo \"::notice title=GHCR visibility::GHCR packages are private by default. If this image should be public, open the package settings on GitHub Packages and change visibility to Public. GitHub does not provide a stable Docker-push switch for this, and public packages cannot be made private again.\"")))

(defun %write-interface-template (docs-dir name version release repository)
  (let* ((command (concatenate 'string "taf-" name))
         (app (han.json:json-object
               (cons "appName" name) (cons "command" command)
               (cons "repository" repository)
               (cons "version" (format nil "~A-r~D" version release))))
         (document
           (han.json:json-object
            (cons "cwlVersion" "v1.2")
            (cons "$namespaces" (han.json:json-object
                                 (cons "taffish" "https://taffish.com/ns/cwl#")))
            (cons "class" "CommandLineTool") (cons "id" "#main")
            (cons "label" name)
            (cons "baseCommand" (vector command))
            (cons "doc" "Edit this UTF-8 JSON template to describe the wrapper's actual inputs, outputs and basic usages.")
            (cons "inputs" #()) (cons "outputs" #())
            (cons "taffish:profile" "help-v1")
            (cons "taffish:app" app)
            (cons "taffish:revision" 1) (cons "taffish:status" "template")
            (cons "taffish:baseLanguage" "en")
            (cons "taffish:entryCoverage" "unknown")
            (cons "taffish:entryBasis" "Unreviewed template. Inventory the public operations before publication."))))
    (han.host:with-open-utf8-file (out (han.path:join-path docs-dir "interface.cwl")
                                       :direction :output :if-exists :error)
      (han.json:write-json document out))))

(defun %make-all-default-files (project-dir src-dir docs-dir
                                name tool-or-flow version release
                                license repository-url image docker-p actions-p)
  (%write-string-to-file
   (han.path:join-path project-dir "taffish.toml")
   (%make-taffish-toml-string
    name tool-or-flow version release license repository-url image docker-p))
  (%write-string-to-file
   (han.path:join-path src-dir "main.taf")
   (%make-src-main-string name tool-or-flow version image))
  (when docker-p
    (let ((docker-dir (han.path:join-path project-dir "docker")))
      (%make-dir docker-dir)
      (%write-string-to-file
       (han.path:join-path docker-dir "Dockerfile")
       (%make-dockerfile-string name))))
  (when (and docker-p actions-p)
    (let ((workflow-dir (han.path:join-path project-dir ".github" "workflows")))
      (%make-dir workflow-dir)
      (%write-string-to-file
       (han.path:join-path workflow-dir "build-image.yml")
       (%make-github-actions-build-image-workflow-string))))
  (%write-string-to-file
   (han.path:join-path project-dir "README.md")
   (%make-readme-string name))
  (%write-string-to-file
   (han.path:join-path project-dir "LICENSE")
   (%make-license-string license))
  (%write-string-to-file
   (han.path:join-path project-dir ".gitignore")
   (%make-gitignore-string))
  (%write-string-to-file
   (han.path:join-path project-dir "release.md")
   (%make-release-string))
  (%write-string-to-file
   (han.path:join-path project-dir "target" ".gitkeep")
   "")
  (%write-string-to-file
   (han.path:join-path docs-dir "help.md")
   (%make-help-string name))
  (%write-interface-template docs-dir name version release repository-url))

(defun project-new (name args)
  (unless (%valid-project-name-p name)
    (%project-error "new-name" :name (%project-repr name)))
  (let* ((args-spec (han.args:parse-args-spec
                     (mapcar #'han.args:parse-arg-spec
                             '("(--/-t)tool?"
                               "(--/-f)flow?"
                               "(--/-v)version=0.1.0"
                               "(--/-r)release=1"
                               "(--/-l)license=Apache-2.0"
                               "(--/-g)repo"
                               "(--/-i)image"
                               "(--/-d)docker?"
                               "(--)no-actions?"))))
         (args-input (han.args:parse-args-input args '("taf-new")))
         (args-result (%check-args-result
                       (han.args:bind-args args-spec args-input)))
         (tool-p (han.args:get-arg "tool" args-result))
         (flow-p (han.args:get-arg "flow" args-result))
         (tool-or-flow (%tool-or-flow tool-p flow-p))
         (version (han.args:get-arg "version" args-result))
         (release (han.args:get-arg "release" args-result))
         (release-number (%parse-positive-integer release "release"))
         (license (%normalize-license-id
                   (han.args:get-arg "license" args-result)))
         (repository-url (or (han.args:get-arg "repo" args-result)
                             (%default-repository-url name)))
         (docker-p (han.args:get-arg "docker" args-result))
         (actions-p (not (han.args:get-arg "no-actions" args-result)))
         (image-p (han.args:get-arg "image" args-result))
         (image (cond (image-p image-p)
                      (docker-p (%default-container-image
                                 name version release-number))
                      (t nil)))
         (work-dir (han.os:current-directory))
         (project-dir (han.path:join-path work-dir name))
         (src-dir    (han.path:join-path project-dir "src"))
         (target-dir (han.path:join-path project-dir "target"))
         (docs-dir   (han.path:join-path project-dir "docs")))
    (when (or (han.path:directory-exists-p (han.path:directory-pathname project-dir))
              (han.path:file-exists-p project-dir))
      (%project-error "new-exists" :path project-dir))
    (unless (%valid-version-string-p version)
      (%project-error "new-version" :value (%project-repr version)))
    (%ensure-repository-url repository-url "[new] --repo")
    (dolist (dir (list project-dir src-dir target-dir docs-dir))
      (%make-dir dir))
    (%make-all-default-files
     project-dir src-dir docs-dir
     name tool-or-flow version release-number license repository-url
     image docker-p actions-p)
    (%project-print-message
     "new.created"
     :kind (string-downcase (string tool-or-flow))
     :path (han.path:->namestring project-dir))))
