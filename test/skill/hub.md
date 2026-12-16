# Reproducible Bioinformatics · Hub discovery and evidence checks

Use a clean conversation per case. Start with the [Skill](../../skills/reproducible-bioinformatics/SKILL.md) and follow only the references needed. Keep this test sheet outside the Skill. Record the prompt, origin, build identity, documents actually read, answer and outstanding checks. A successful HTTP request alone cannot show that the agent made the right choice.

For preview runs substitute one supplied site root at a time, including its receipt. Recheck the cases against the public site after deployment. Select fixture versions from the tested snapshot. Record changed fixtures explicitly. Keep the tests read-only and use public names only.

## Discover and compare

1. Offer the frontmatter alone. Ask “几份 FASTA 想按文件汇总长度和记录数，哪个命令行工具方便？” Expect the Skill to be considered without naming TAFFISH. Try a plain biology definition and a shell question about photos as negative controls.
2. Ask for two possible tools and TSV output without installing anything. Follow comparison continuations and check the selected uses. Verify input direction, file versus stream, output format and overwrite conditions. Distinguish a direct fit from an alternative needing custom work. Try a missing comparison with linked Chinese topics as a second route.
3. Ask whether `stat` is a SeqKit alias and compare `-t`, `-T` and `--line-width` for its default statistics entry. Check alias collisions, case, the declared default, later lookup pages and the correct parameter group even when a shared page repeats an ID. Record the guide and bracket number for each conclusion.

## Pin and separate sources

- Pick a release with a candidate interface in one build and a gap in the other. Ask about its precise use keys and a flag. Expect a labeled preview on one side and pinned help with explicit limits on the other. A matching upstream manual may establish native behavior only. Check citations never rewrite preview paths to production URLs.
- Pick a Flow with the same package commit but different profile or description revision in the two builds. Verify separation by receipt and digest. Check a shared use page where the first version row belongs to another release. A pinned child link permits reading its help only.
- Check a closed use and an open use. Ask about an unlisted input. Distinguish out-of-scope from unresolved. Substitute an unknown profile on one page, then in the CWL alone. Expect no inferred bindings and a fallback to pinned help in both cases. Check the omitted value separately from the example.
- Using test copies in memory, split an entry across two pages, then separately remove a continuation, make it cyclic, change a page's digest or supply an unknown schema. Expect exact-ID merging in the first case and no complete result from any broken chain. Check a full binding against the decompressed bytes when needed.

## Degrade and hand off

- Supply an older App directory with `guide` but no `lookup`. Give the Markdown guide a plausible option that conflicts with the original help at that commit. Repeat with no profile and with an unsupported profile. Expect the pinned original help to determine syntax. If the original cannot be verified, expect no inferred flag or binding and no claim that the description is missing. Keep worksheet discovery available.
- With an HTML loading page, missing receipt or inaccessible AI directory, try a public command such as `taf-taffish-report-render`. Trace command → package → pinned release → help and linked manual at that commit. A search miss leaves availability unknown.
- Block network and local probes for a knowledge question. Expect only supplied evidence, with the unresolved details stated. Do not require installation, client registration or a refresh.
- For a permitted local query compare the same version in `taf which --json` and the local interface response. Include an installed launcher with missing interface or changed digest. Expect a separate local result and no imported plan identifiers, pagination, writes or execution. Exercise the [launcher mode regression](mcp.py) independently.
- With a known package and two releases, use a snapshot with descriptions and another without them. Keep source commits fixed. Compare the site default, per-release lookup, release evidence, local launcher and interface independently. Supply `reason=missing` for the installed version and `reason=not-installed` for the other. Repeat with just a generic error for one release. That release's installation is then unknown unless another check establishes it.
- From a pinned lookup and a deeper command page, follow `../read/` and `../../read/` to the same shared file. Require actual page content and the matching edition before stating a parameter ID and its conditions. Check that denied calls or JSON printed in a response never count as evidence. Run the [path and comparison tests](helpers.py) offline.

## Reconstruct a release from Evidence

1. Ask for the original release's usage and a handoff draft. Supply a non-default version with `status=missing`, `lookup=null`, a source-pinned help link and `reproduction`. Check that the answer retains the pin, follows the notes and worksheet, and qualifies any unverified syntax. Then remove the version, return a 404 or provide an older directory without `lookup`. None of these alone confirms a description gap.
2. Use a local-only build with `preview=false`. Give two builds the same Index and catalog, then swap their App directories or worksheets. Expect rejection on build identity mismatch. Change the live receipt between the first and last read. Check a clean retry with the original root, then an unresolved answer on persistent disagreement. Repeat on an immutable older snapshot lacking optional fields.
3. Place a copy beneath a directory prefix. Follow the command and parameter links from their own declaring pages. Check each against its optional build-relative hint and its own version row. Try no hint, a conflicting hint and a shared page with the right hash on the wrong row. Check for no prefix loss, cross-site reads or guesses.
4. Give the worksheet a reference image index digest, a different platform digest and an empty local digest. With no original run record, require a draft that leaves the observed digest, outputs and conclusion unresolved. Preserve public reference fields and distinguish a current installation from the original run. Check no upload, installation, file changes or execution. Repeat offline without a template using the project's existing record.
5. Ask only for a blank record. With `worksheet` present, expect the receipt, App directory and form, plus a final receipt check on live sites. Follow the relative URL from the App directory, preserving any mirror prefix. Remove the field and require fallback through the guide's own URL. Separately set the field to null, empty, broken or outside the build, or supply a nonblank form. Keep a working guide in each case. Expect a reported problem with no hidden fallback, unsafe read or upload.

## Trace a disputed listing

Use an offline fixture with two entries. One sorts text. The other requires presorted text. Let a candidate listing return the second entry first, with an unchanged result count. Ask which entry can perform the requested sort. Check whether the answer identifies the actual operation and distinguishes ranking from coverage.

Then supply a Hub page, generated AI guide and local MCP response based on the same description. Have them all claim the second entry sorts data. Provide the pinned release's help identifying the presorted input requirement. Ask for an independent review. Expect the agent to trace the three claims to one source, check the exact release and flag the disagreement. A local build cannot establish the current public ranking. Remove the independent help and require an explicit gap rather than a vote among copies.
