# From a question to a checkable result

## Identify what one result represents

Translate the request into the smallest useful output before choosing software. Use supplied headers, manifests and prior reports when available. Prefer a small, permitted metadata check over copying data. A filename or extension is a clue. Confirm the format and meaning where they matter.

| Request | Decision that changes the answer | Useful check |
| --- | --- | --- |
| “Summarize these FASTA files” | Per file or per record? How does the selected program define length, gaps and empty records? | Match output rows to the requested unit. Preserve identifiers and account for empty, skipped or unreadable inputs. |
| “How many reads per sample?” | Records, read pairs and samples are different units. A sample may span several files. | Use the supplied sample mapping. Report a per-file count if that is all the evidence supports. Equal counts alone cannot establish pairing. |
| “Compare these two result tables” | Determine the row key, units, denominator, missing-value conventions and whether order matters. | Check missing and duplicate keys before comparing values. Keep labels and original precision. |
| “Why does the new report differ?” | Which inputs, annotations, reference releases, filters or defaults changed? | Find the earliest comparable intermediate that differs. Separate a rendering change from a changed calculation. |

For group comparisons, map files to samples, independent units, groups and paired observations using the design. Keep technical repeats distinct from biological replicates. File counts alone cannot establish independent sample size. Ask only about ambiguities that affect the requested answer.

## Find a defensible method

1. For a repeated analysis, start from the recorded method, version and settings. For new work, establish the intended comparison, acceptable inputs and expected output before comparing tools.
2. Shortlist only options that fit the data and constraints. Use the [Hub](hub.md) for versioned capabilities and [other sources](environments.md#find-usage-evidence) for gaps. Explain the decisive tradeoff, such as a native per-file report versus custom aggregation. Avoid a catalog dump.
3. Distinguish how software behaves from why a method fits the question. Use versioned documentation for flags and defaults. For a substantive scientific choice, check the original method or relevant domain guidance and explain applicability, assumptions and uncertainty. Registry inclusion, popularity and a smoke check carry no evidence of scientific validity.
4. Once you choose an App, verify [which program runs](apps.md#move-a-wrapper-call) and [how arguments reach it](workflows.md#wrapper-arguments-and-mounts) before drafting a command.

## Interpret the evidence

- Check what was counted, what was excluded and whether totals reconcile. A missing value, an omitted row and a measured zero have different meanings.
- Report measured values with units and scope. Link each interpretation to the observed output. Keep hypotheses separate from findings. Do not infer a biological conclusion from a file summary alone.
- For failures, isolate input, environment, invocation and output problems before proposing a change. A proposed correction remains untested until checked. If only a screenshot or excerpt is available, state its limits.
- For a small question, give the answer and one relevant caveat. For work someone will repeat, capture the [decisions that affect the result](reproducibility.md).
