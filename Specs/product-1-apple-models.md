# Spec: Product 1, Apple's models for the two texts

Status: **APPROVED by the user on 2026-12-11.** **Steps 1 to 5 DONE** (2026-12-11): rule 2, **"Close"** ([`Results/product-1-apple-models.md`](../Results/product-1-apple-models.md)). **GATE of step 5 (2026-12-16): the user chose option 2, the length safeguard (Amendment 1, at the end).**
Product track (`status.md`), not a research phase. Follows `Spec-Driven Development.md`. Depends on `v2.9.0`.
The decisions are mine, each with the alternative, except those marked as the user's.

**Goal:** decide whether the product's two texts, "In short" (the overview) and "How it makes money" (the business), can
come from Apple's own models instead of our Qwen3-4B. That would remove the 2.3 GB download and MLX from the product. Apple's
models are the on-device model of Apple Intelligence now, and Private Cloud Compute (PCC) once Apple grants access. They are
measured on the same texts, with the same prompts and the same checker as Phase 3.

**Out of scope:** the app target (no Swift in the app), the XBRL metrics, the snapshot screens, new or tuned prompts (a prompt
change is a new test), a Core AI export of Qwen, the phone, and PCC before the entitlement is granted.

## What we know before starting

- **Phase 3's result for Qwen3-4B** (base model, 21 held-out texts, 3 seeds, 126 answers; `Results/phase-3-analysis.md`):
  - answers with an invented item: 1.6% (2 of 126), both from a cross-reference index text;
  - key facts covered: 63.0% (overview 81%, business 52%);
  - answers in format: 87.3%, every miss an overview over 60 words;
  - Mac time: 11.3 s (overview) and 12.7 s (business), median.
- **Apple's docs** (Xcode 27.2 documentation search, 2026-12-11):
  - the on-device model (`SystemLanguageModel`) works offline, with no usage limit;
  - PCC (`PrivateCloudComputeLanguageModel`, iOS and macOS 27): 32K context, online only, a daily quota per user, and a
    managed entitlement granted on request;
  - both use the same `LanguageModelSession` API;
  - `GenerationOptions(samplingMode: .greedy, maximumResponseTokens:)`: an answer that reaches the limit ends without an
    error;
  - `tokenCount(for:)` and each response's `usage` give Apple's token counts;
  - a context overflow or a guardrail stop throws a `LanguageModelError`.
- **Checked on this Mac** (macOS 27.2.1, build 26B131, 2026-12-11):
  - the on-device model is available, and English (US) is supported;
  - `contextSize` is **8,192** tokens; the docs' table says 4K, and the phone's value is not checked here.
- **The size of one call:** at most 2,899 prompt tokens plus 256 output tokens (Qwen's tokenizer), well under 8,192. Apple's own
  counts are recorded in the run.
- **The inputs, all private in `RealSet/sections/heldout/` (git-ignored):**

  | File | Hash | Contents |
  |---|---|---|
  | `texts.json` | `20f7c6efd464` | 21 texts, each the start of Item 1 cut at 2,500 Qwen tokens: the exact text Qwen read |
  | `labels.json` | `39bcb5f7b718` | 90 stated facts: 34 overview, 56 business |
  | `verdicts.json` | `4c613e034261` | Phase 3's hand verdicts on flagged items |
  | `Prompts/` | `eb246e80bd26` | v8, as `sections.load_prompts()` hashes them |

  The Phase 3 record calls these texts used up for research claims. They are reused here once, for a product comparison
  (the user's decision, 2026-12-11), and nothing is tuned on them.

## Decisions

| | Decision | Alternative and why not |
|---|---|---|
| A1 | **The model:** `SystemLanguageModel.default` on the Mac, condition **"A"**, greedy sampling, `maximumResponseTokens` 256, one run (greedy decoding gives the same answer each time, so there are no seeds). | Random sampling with 3 seeds, as for Qwen: Apple calls a seed "best effort", and greedy is what an app would use to get repeatable texts. |
| A2 | **The prompts:** the frozen Phase 3 v8 prompts, unchanged. The instructions file becomes the session's `Instructions`, and the template with the text in place of `{text}` becomes the prompt. Each call uses a new session. | Prompts tuned for Apple's model: they would need development texts and a new freeze. That can be a later step if the result is close. |
| A3 | **The texts (the user's decision):** the 21 texts exactly as Qwen read them, not cut again. | New 10-K texts: these would need new labels. A longer cut that uses the 8K context: there are no labels for the extra text. |
| A4 | **No "not stated" set (the user's decision):** the product reads the company's SEC filing, never text a user types. The one product case with no business description (the code picking the wrong part of the filing) is handled in code: if no Item 1 heading is found, no call is made. | Test 2's statements: synthetic, and not the product's input. |
| A5 | **The scoring:** `Scripts/sections.py check`, unchanged, with Phase 3's verdicts file. The user gives verdicts by hand on new flags, as new keys in a copy of that file; Phase 3's verdicts stay as they are. An answer that reaches 256 output tokens is marked `finish: "length"` and counts as cut. A refusal or an error becomes an empty answer with its reason, and counts as not in format. | A judge model: the same reason as in Phase 3. |
| A6 | **PCC:** the same script with `--model pcc`, condition **"P"**, run only after Apple grants the entitlement (the user asks for it), scored the same way and reported apart. Without the entitlement, the decision is made on "A" alone. | Waiting for PCC before deciding: the delay is unknown. |

## Decision rule (fixed before the run)

The rule is applied to condition A's 42 answers (21 texts × 2 sections), against Qwen's Phase 3 figures (condition B,
126 answers):

1. **Use Apple's model** for the product's texts if all four hold:
   - answers with an invented item: **at most 5%** (at most 2 of 42);
   - key facts covered: **at least 63.0%** (at least Qwen's);
   - answers in format: **at least 87.3%** (at least Qwen's);
   - no context-size error.
2. **Close:** invented at most 5%, with coverage from 55% up to 63.0% or format below 87.3%. The user decides after reading
   the answers, and a prompt step for Apple's model can follow under an amendment.
3. **Not Apple's model:** invented above 5%, or coverage below 55%. The texts stay with Qwen, or the product ships without
   AI texts (the user's choice).
4. **Reported in every case:**
   - each section apart;
   - every flag with its verdict (counts only);
   - the time per call, and Apple's prompt and output token counts;
   - refusals and errors;
   - the macOS build, because the model changes with the OS.

## Design: the test tool only

`Scripts/afm_sections.swift` is a Swift script for the Mac (Foundation and FoundationModels), run with `swift`.

- **Arguments:** `--texts FILE` (the `texts.json` format), `--answers FILE`, `--model ondevice|pcc`,
  `--sections overview business`, `--prompts DIR` (default `Prompts/`), and `--hash-only`.
- **The prompts:** it reads the four prompt files and computes the same 12-character hash as `sections.load_prompts()`:
  sha256 of the bytes joined in the same order.
- **Each call:** a new `LanguageModelSession(model:instructions:)`, then `respond(to:options:)` with greedy sampling and
  `maximumResponseTokens` 256.
- **Each answer line:**
  - the fields that `sections.py check` reads: `id`, `section`, `seed` (always 1), `condition` ("A" or "P"), `answer`, and
    `finish` ("length", "stop" or "error");
  - plus `promptTokens`, `generationTokens`, `seconds`, `prompts` (the hash), `model`, `error` and the OS build.
- **Resuming:** a run can be resumed, as with `section_generate.py`. A file written with another condition or another prompts
  hash is refused.
- **Output:** nothing from a text is printed, only counts.

**UI / UX:** none in this step. The canvas's AI label and the welcome screen's download card change only after the decision.

## Tests

- `Scripts/tests/test_afm_sections.py`, skipped when `swift` or FoundationModels is missing, with three cases:
  1. `--hash-only` gives the same hash as `sections.prompts_hash()` for the repository's `Prompts/`;
  2. **tamper test:** a copy of `Prompts/` with one byte changed gives a different hash, and the script refuses to resume a
     file written with the original hash;
  3. a dry run on a committed fictional fixture (a made-up company, `Scripts/tests/fixtures/afm_fictional.json`) writes lines
     that `sections.py check` reads without error.
- `python3 -m unittest discover -s Scripts/tests` stays green, and `sections.py` is unchanged.

## Steps (branch `feature/apple-models`, each one commit, Conventional Commits)

1. **GATE: the user approves this spec** (`docs`).
2. **The script and its test** (`feat`, `test`), with the dry run on the fictional fixture.
3. **Freeze** (`eval`): the commit and the hashes of the script, the prompts and the inputs are recorded in
   `Results/product-1-apple-models.md` before the run.
4. **The run** (`eval`, counts only): condition A on the 21 texts; the new flags are listed.
   **GATE: the user's verdicts on the new flags.**
5. **Analysis against the rule** (`docs`), in `Results/product-1-apple-models.md`. **GATE: the user decides.**
6. **Optional, after the entitlement:** the PCC run (condition P), reported apart.
7. Merge into `dev` after the user's go. No PR to `main` for this test alone: it goes with the next product milestone.

## Cost

About a day of my work:
- the script and its test: half a day;
- the run: 42 calls, about 5 to 10 minutes on the Mac;
- the analysis: about an hour.

For the user: the verdicts on the new flags, about 15 minutes. No phone time.

## Acceptance

1. The script, the prompts' hash and this rule are frozen by commit before the run, and the rule is unchanged.
2. All 42 answers are scored, with refusals and errors counted.
3. No report text, answer or company name is in a committed file or commit message; counts only. The branch is searched
   before the merge.
4. `sections.py` and the Phase 3 records are unchanged, and the script tests are green.
5. A written conclusion says which rule applies and why.

## Risks

- **A small sample:** 42 answers, so one answer moves the invented rate by 2.4 points. The thresholds allow for it. The result
  is a product decision, not a research claim.
- **The model may know these companies** and add true facts that the text does not state. These count as invented, as they
  did for Qwen, because the app must show only what the report says.
- **Guardrails** may refuse some texts; refusals are counted.
- **The Mac is not the phone:** the context here is 8,192 tokens, while the docs say 4K. The phone is checked before the app
  uses the model, under the app's own spec.
- **The model changes with the OS:** the result holds for macOS 27.2.1's model, and the build is recorded.
- **Different decoding:** Apple's model runs greedy, Qwen ran at temperature 0.2 with 3 seeds. Each is decoded the way an app
  would ship it.

## Amendment 1 (2026-12-16): a length safeguard, the user's option 2 at the gate of step 5

Status: **APPROVED on 2026-12-16** under the user's delegation of the gates for this session ("work alone, ask my approval only if you are blocked"). **DONE (2026-12-16): all three criteria hold; Apple's on-device model is adopted for the two texts, with the length safeguard.**

**Goal:** a long answer from Apple's model is shown as its opening full sentences within the word limit. The decision is then
made on the 42 saved answers, with no new run and no prompt change.

**What was seen first:**
- the counts of step 4: the 7 answers out of format, their word and token counts, and the 60.0% coverage when an answer out of
  format counts as covering nothing;
- not the texts of the answers: I have read none of the 42. The user had the private reading file (`answers.A.md`).

### Decisions

| | Decision | Alternative and why not |
|---|---|---|
| L1 | **The rule:** an answer over its word limit, or cut at 256 tokens, is shortened to the longest run of its opening full sentences that fits the limit. The limits are the checker's: 60 words for overview, 100 for business. A full sentence ends with ".", "!" or "?", optionally followed by a closing quote or bracket. Sentences are found by Apple's NaturalLanguage sentence tokenizer, which knows abbreviations such as "U.S." and "Inc.". Every other answer, and "Not stated in the text.", stays unchanged, byte for byte. | Cut at the word limit: it ends mid-sentence. Ask the model again for a shorter answer: a second call, and a new experiment. A lower `maximumResponseTokens`: it cuts more answers mid-sentence. |
| L2 | **No full sentence fits:** the answer stays unchanged, is marked too long, and counts as out of format. | Show the first sentence anyway: it is over the limit. Show nothing: it loses a grounded text. |
| L3 | **Where it lives:** a pure Swift type, `SectionLength` (nonisolated), in `FinancialEdgeAI/Services/`, so the product can use it as it is. The snapshot spec decides where the product's code lives, and may move it. | A Python version for the measure and a Swift one later: two copies of the rule that can drift. |
| L4 | **Shown, and never used by an evaluation:** the result says whether the answer was shortened, and the snapshot shows it (designed in the snapshot spec). The strict scores of step 4 (83.3% in format) stay as recorded. | A silent cut: against the project's rule for safeguards. |
| L5 | **The measure:** a Mac driver, `Scripts/section_length.sh` with `Scripts/section_length/main.swift`. It compiles the app's own `SectionLength.swift`, as `table_reader.sh` does, and applies it to the 42 saved answers. It writes the private `answers.A.short.jsonl`: `finish` becomes "shortened" for a shortened answer, so the checker does not count it as cut, and other lines are unchanged. `sections.py check`, unchanged, scores the file with Phase 3's labels and verdicts. | A Swift measurement test as in Phase 2c: the coverage measure lives in the Python checker. |

### Criteria (fixed before the measure), on the 42 saved answers

1. The 35 answers in format are unchanged, byte for byte.
2. Each shortened answer is the opening of its original (the same characters up to a sentence end), fits its word limit, and
   ends with a full sentence. `SectionLength`'s own check of this is run by the driver on every answer.
3. After the safeguard:
   - answers in format: **at least 87.3%** (37 of 42);
   - answers with an invented item: **at most 5%**;
   - key facts covered: **at least 63.0%** (57 of 90).

**The decision:**
- **All three criteria hold:** Apple's on-device model is adopted for the two texts, with the safeguard, and the snapshot spec
  builds it.
- **Any criterion fails:** the gate goes back to the user, with options 1, 3 and 4.

### Tests (Swift Testing, on the simulator)

**The rule:**
- an answer within its limit is unchanged;
- "Not stated in the text." is unchanged;
- a long answer is shortened at a sentence end;
- "U.S.", "Inc." and "3.5 billion" do not end a sentence;
- a cut answer loses its unfinished last sentence;
- when no full sentence fits, the answer is unchanged and marked.

**The check of criterion 2, with tamper cases:** a shortening that is not an opening of the original, or that ends
mid-sentence, or that is over the limit, must be rejected.

The full suite stays green, and the metrics files are unchanged.

### Steps (same branch, each one commit)

- **a. GATE: the user approves this amendment** (`docs`).
- **b. `SectionLength` and its tests** (`feat`, `test`):
  - the file is created through Xcode and symlinked into the test target;
  - the previews are untouched, since there is no UI.
- **c. The driver and the measure** (`eval`, counts only), recorded in `Results/product-1-apple-models.md`.
- **d. The decision against the criteria** (`docs`). **GATE: the user,** for the merge into `dev`.

**Cost:** about half a day. No phone, no model run.
