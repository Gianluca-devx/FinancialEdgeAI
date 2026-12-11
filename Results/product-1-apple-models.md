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
