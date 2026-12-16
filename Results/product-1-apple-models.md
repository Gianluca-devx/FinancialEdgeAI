# Product 1: Apple's models for the two texts (counts only)

Spec: `Specs/product-1-apple-models.md` (approved on 2026-12-11). The texts, labels and answers are private
(`RealSet/sections/heldout/`, git-ignored). This file holds only counts and hashes, and names no company.

## The freeze (written and committed before the run)

Frozen on 2026-12-11 at **commit 2942808**. These files do not change until the run (step 4) is done:

| File | sha256 (first 12) | Last changed |
|---|---|---|
| `Scripts/afm_sections.swift` (the calls to Apple's model) | `7d41dc1637a6` | 2942808 |
| `Scripts/tests/test_afm_sections.py` | `1a70df57614e` | 2942808 |
| `Scripts/tests/fixtures/afm_fictional.json` (a made-up company) | `c278193f5f1b` | 2942808 |
| `Scripts/sections.py` (the checker, unchanged since Phase 3) | `b7c50f95b544` | c8ee5ff |
| `Specs/product-1-apple-models.md` (the decision rule) | `a8dc68bfec51` | d1214ca |
| `Prompts/overview.instructions.txt` | `6c05893a92a2` | 29abfc3 (v8) |
| `Prompts/overview.template.txt` | `56b72c100e0a` | 5e688f3 |
| `Prompts/business.instructions.txt` | `8ee8c89747bf` | 29abfc3 |
| `Prompts/business.template.txt` | `177e59e60af9` | 5e688f3 |

- **The prompts' hash,** as every answer line records it: `eb246e80bd26`, the same as Phase 3's. The script computes it the
  way `sections.load_prompts()` does, and a test checks that the two hashes match.
- **The model:** `SystemLanguageModel.default`, condition A; greedy sampling, at most 256 output tokens, a new session for
  each call. It runs on macOS 27.2.1, build 26B131, where `contextSize` is 8,192 tokens.
- **The inputs** are private and unchanged since Phase 3:

  | File | sha256 (first 12) |
  |---|---|
  | `texts.json` (21 texts) | `20f7c6efd464` |
  | `labels.json` (90 stated facts: 34 overview, 56 business) | `39bcb5f7b718` |
  | `verdicts.json` (Phase 3's hand verdicts) | `4c613e034261` |

- **What has been seen of them:** everything Phase 3 recorded. No answer of Apple's model exists yet; the only test call
  was on the made-up company.
- **Tests:** `python3 -m unittest discover -s Scripts/tests` passes all 56 tests, including the dry run on the made-up
  company (2 answers, about 2 s per call, about 560 prompt tokens by Apple's count).

After this commit, in order:
1. the run on the 21 texts, written to the private `answers.A.jsonl`;
2. the checker, with a copy of Phase 3's verdicts (`verdicts.A.json`);
3. the new flags, listed for the user's verdicts.

## The run (step 4, 2026-12-11)

Before the run, the hashes were checked again and all matched the freeze. The binary was rebuilt from the frozen source, and
its prompts hash is `eb246e80bd26`.

- **Answers:** 42 written (21 texts × 2 sections), condition A, macOS 27.2.1 (build 26B131).
- **Errors:** none. No guardrail stop, no refusal, no context-size error.
- **Prompt tokens, by Apple's count:** 1,301 to 3,027 per call (median 2,976 for overview and 2,964 for business), against
  a context of 8,192.
- **Cut at 256 output tokens:** 3, all in the business section.
- **Mac time per call, median:** 4.3 s for overview (at most 7.3 s) and 5.8 s for business (at most 11.8 s). Qwen's
  Phase 3 medians were 11.3 s and 12.7 s.

**The checker** (`sections.py check`, unchanged) was run with a copy of Phase 3's verdicts (`verdicts.A.json`):

| Condition A | Answers | In format | Not stated | Flags | With an invented item | Facts covered |
|---|---|---|---|---|---|---|
| Overview | 21 | 20 | 1 | 0 | 0 | 25 / 34 |
| Business | 21 | 15 | 1 | 0 | 0 | 40 / 56 |
| **Both** | **42** | **35 (83.3%)** | **2** | **0** | **0 (0.0%)** | **65 / 90 (72.2%)** |

- **Flags:** none. Every number and every name in the 42 answers is found in its text, so there was nothing for the gate of
  step 4 (the user's verdicts) to check.
- **Out of format:** 7 answers, all too long.
  - Overview: 1 answer, 72 words (the limit is 60; the prompt asks for 50).
  - Business: 6 answers. 3 were over 100 words (102, 121 and 141). 3 were cut at 256 tokens: two of them over 100 words
    (115 and 191) and one at exactly 100. The prompt asks for 85 words; the business median is 81.
  - Qwen's misses were of the other section: overviews over 60 words.
- **"Not stated in the text":** 2 answers, one per section, both on the same text. It is the text with no business
  description (the cross-reference index of Phase 3, 0 stated facts in each section). Qwen answered "not stated" on 1 of
  its 6 answers on that text, and its only 2 answers with an invented item came from it.

## Analysis against the rule (step 5, 2026-12-11)

| Clause of rule 1 | Needed | Apple, condition A (42 answers) | Qwen, Phase 3 B (126 answers) |
|---|---|---|---|
| Answers with an invented item | at most 5% | **0.0%** (0) | 1.6% (2) |
| Key facts covered | at least 63.0% | **72.2%** (65 / 90) | 63.0% |
| Answers in format | at least 87.3% | **83.3%** (35 / 42) | 87.3% |
| Context-size errors | none | **none** | none |

**Rule 2, "Close," applies.** Apple's model meets three clauses of rule 1 but misses the format clause, by 2 answers: 37
of 42 would have been needed. As the spec says, the user decides after reading the answers. A prompt step for Apple's model
can follow, under an amendment.

**What the numbers say:**
- **It invents less.** No answer has an invented item. On the one text with no business description, it answered "not
  stated" in both sections, where Qwen invented items in 2 of its 6 answers.
- **It covers more,** mostly in the business section: 71% against Qwen's 52%. The overview is a little lower: 74% against
  81%.
- **Its misses are all length:** 7 answers over the word limit, 3 of them cut at 256 tokens. The text of a long answer still
  passes the invented check.
- **Length and coverage, counted together** (not part of the rule): if an answer out of format counts as covering nothing,
  coverage is 60.0% for Apple and 55.9% for Qwen.
- **Speed:** on the Mac, Apple's model is about 2.5 times faster. The phone was not measured.

**Limits:**
- 42 answers, so one answer moves a rate by 2.4 points.
- One decoding each: greedy for Apple, three seeds at temperature 0.2 for Qwen.
- Not measured:
  - claims with no number or name that the text does not support (Phase 3 read them by hand; this spec does not);
  - Private Cloud Compute, which waits for the entitlement;
  - the phone's context size and time.

**The options for the user's decision:**
1. **Adopt Apple's on-device model as it is.** A long answer is shown in full.
2. **Adopt it, with a length safeguard in code.** For example, a long answer is cut at its last full sentence within the
   limit. As in Phase 2c, it would be opt-in, shown on screen, and measured on the saved answers, with no new run and no
   prompt change.
3. **A prompt step for Apple's model** before deciding. The prompt is developed on Phase 3's 5 development texts, then run
   once more on the 21 texts, which would be their second reuse.
4. **Keep Qwen,** or ship with no AI texts.

## Amendment 1: the length safeguard

### The freeze (written and committed before the safeguard reads the saved answers)

The code below is frozen at the commit that adds this section, after d04d6a1 (`SectionLength` and its 16 tests; 406 Swift
tests pass on the simulator). It does not change until the measure is done.

| File | sha256 (first 12) |
|---|---|
| `FinancialEdgeAI/Services/SectionLength.swift` (the rule) | `cd3b3abd9699` |
| `Scripts/section_length/main.swift` (the Mac driver) | `c78017fbef83` |
| `Scripts/section_length.sh` (it builds the driver from the app's own file) | `ed4178925705` |
| `Scripts/sections.py` (the checker, unchanged) | `b7c50f95b544` |

**The saved inputs,** private and unchanged since step 4:

| File | sha256 (first 12) |
|---|---|
| `answers.A.jsonl` (the 42 answers) | `96eb39fd3e8b` |
| `texts.json` | `20f7c6efd464` |
| `labels.json` | `39bcb5f7b718` |
| `verdicts.A.json` (identical to Phase 3's `verdicts.json`, no verdict added) | `4c613e034261` |

**The driver's checks, proven before use** on made-up answers in the scratchpad, not committed:
- the real driver changed nothing within the limits, wrote the unchanged line byte for byte, and shortened a long answer
  and a cut one;
- a copy of the rule that keeps a sentence's unfinished end was stopped by the check of criterion 2, with no output written;
- a copy that trims white space from an answer within its limit was stopped by the check of criterion 1, with no output
  written.

### The measure (2026-12-16, after the freeze above)

Before the measure, the hashes were checked again and all matched the freeze. The driver, built from the app's own file,
read the private `answers.A.jsonl` and wrote the private `answers.A.short.jsonl`. `sections.py check`, unchanged, scored
the new file with Phase 3's labels and verdicts.

**What the safeguard did:**

| Section | Answers | Unchanged | Shortened (words dropped) | Too long |
|---|---|---|---|---|
| Overview | 21 | 20 | 1 (37) | 0 |
| Business | 21 | 15 | 6 (306) | 0 |

The 7 shortened answers are exactly the 7 that were out of format:
- overview: 72 words became 35;
- business, the 3 over 100 words: 102 became 55, 121 became 95, 141 became 94;
- business, the 3 cut at 256 tokens: 100 became 32, 115 became 98, 191 became 90.

**The criteria:**

| Criterion | Needed | Result |
|---|---|---|
| 1. The answers in format are unchanged | all 35, byte for byte | **35 of 35** lines byte-identical |
| 2. Each shortened answer is an opening, ends with a full sentence, and fits its limit | all | **7 of 7** (the driver's check, and the checker finds no format problem) |
| 3a. Answers in format | at least 87.3% (37) | **100%** (42 of 42) |
| 3b. Answers with an invented item | at most 5% | **0%** (0 of 42; no flag) |
| 3c. Key facts covered | at least 63.0% (57 of 90) | **66.7%** (60 of 90) |

**Coverage by section:**
- the overview is unchanged at 25 of 34 (73.5%);
- the business went from 40 to 35 of 56 (from 71.4% to 62.5%): the shortening dropped 5 covered facts. Qwen's business
  coverage was 52%.

### The decision (step d)

**All three criteria hold, so Apple's on-device model is adopted for the product's two texts, with the length
safeguard.** The rule was fixed in Amendment 1 before the measure. The gate of step d was delegated by the user for this
session.

**What it means for the product:**
- **No model download and no MLX for the texts.** The texts are written by Apple's on-device model when a company is saved,
  then shortened by `SectionLength` if needed, and stored with the company. The screen says when a text was shortened.
- **Phones without Apple Intelligence** (older than iPhone 15 Pro, or with it turned off) get no AI text. The no-AI
  fallback, the opening sentences of the company's own Item 1, is designed and measured in the snapshot spec.
- **Private Cloud Compute** stays optional (step 6), after Apple grants the entitlement. A Mac command-line script may not
  be able to carry a managed entitlement, so that run may need a small signed app.

**Still not measured:**
- the phone: its context size (the docs say 4K, this Mac reports 8,192), its time, and the Apple Intelligence setting;
- claims with no number or name that the text does not support;
- texts other than these 21, which were reused a second time here, on saved answers, with no new generation.

The snapshot spec has to cover these before the product depends on them.

### The privacy check before the merge

The branch's diff and commit messages (`dev..feature/apple-models`) were searched for the 69 report names found in the
private files, and for their parts of 5 letters or more: 83 search terms in all.
- 2 terms matched. Both are ordinary words, used in their ordinary sense here, and `dev` already used both before this
  branch.
- No report name, page, text, label or answer is in the branch.
