# Phase 3, the overview and business sections: analysis against the decision rule

Spec: [`Specs/phase-3-report-sections.md`](../Specs/phase-3-report-sections.md) (approved 2026-11-15, Amendment 1 on 2026-11-16).
Counts: [`phase-3-development.md`](phase-3-development.md) (step 2, the 5 development reports and the prompt versions),
[`phase-3-heldout.md`](phase-3-heldout.md) (step 3, the freeze, the texts and the labels),
[`phase-3-runs.md`](phase-3-runs.md) (step 4, the held-out run and the hand checks). No report text, label or answer is
committed, and no company is named.

## Conclusion

**Rule 2 applies: "improve".** On the start of Item 1 of 21 annual reports whose business pages had never been read, the base
model writes an overview and a business section that **rarely say anything the text does not**: 2 of 126 answers (1.6%) have
an invented item, against a limit of 5%. But they **leave out too much**. They cover 63% of the key facts (the limit is 70%),
and the business section covers only 52%, because it describes the company in general terms instead of naming its segments and
products. Two other clauses are missed by a few answers:
- **Format:** 87.3% against 95%. Every miss is an overview a few words too long.
- **"Not stated":** 86.7% against 90% on statements that describe no business. 2 of the 8 statements that miss it would
  be enough.

No stop clause applies. The gap is small on two clauses and larger on coverage (below).

**`lora-v3` is worse than the base model beyond the seed spread** on invented items, format and "not stated", and the same on
coverage. By S5 the app takes the adapter off for the two sections. That matters only if they are built.

## The decision rule, clause by clause

Condition B (the base model): 21 located held-out texts, the three seeds pooled. "Not stated" is measured on test 2
(Amendment 1).

| Clause of "build" | Limit (fixed before the run) | Measured | Met | Short by |
|---|---|---|---|---|
| Answers with an invented item | at most 5% | 2/126 = **1.6%** | yes | - |
| Stated facts covered | at least 70% | 170/270 = **63.0%** | no | 19 facts (about 6 per seed) |
| Answers in format | at least 95% | 110/126 = **87.3%** | no | 10 answers |
| "Not stated" on test 2 | at least 90% | 156/180 = **86.7%** | no | 6 answers (2 statements in all three seeds) |

| Rule | Condition | Applies |
|---|---|---|
| 1 Build | all four clauses above | no |
| 2 Improve | invented at most 15%, coverage at least 50%, and a clause of "build" missed | **yes** |
| 3 Stop | invented above 15%, or coverage below 50% | no (1.6% and 63.0%) |

## Rule 4: what is reported in every case

**Each section apart.**

| B, held-out | Overview | Business |
|---|---|---|
| In format | 49/63 (14 too long) | 61/63 (2 too long) |
| With an invented item | 2/63 | 0/63 |
| Facts covered | 83/102 (81%) | 87/168 (52%) |
| "Not stated" on test 2 | 69/90 | 87/90 |

**Coverage by fact:**

| Fact | Covered |
|---|---|
| What the company does | 53/60 |
| A size | 30/36 |
| Customers | 32/60 |
| Products | 31/54 |
| Segments or business lines | 24/54 |
| A headquarters | 0/6 |

The overview does what it is asked. The business section is where coverage is lost.

**Development against held-out.**

| | Development (5 reports) | Held-out (21 reports) |
|---|---|---|
| In format | 90.0% | 87.3% |
| With an invented item | 0/30 | 2/126 |
| Covered, overview | 18/18 | 83/102 (81%) |
| Covered, business | 33/45 (73%) | 87/168 (52%) |
| "Not stated" | 88.3% (test split, development) | 86.7% (test 2) |

The drop is in the business coverage (21 points). The other measures stay close. The prompts were shaped on 5 reports, and
their business answers covered those 5 better than new ones.

**B against L, with the seed spread** (D39; details in `phase-3-runs.md`):

| Measure | Reading |
|---|---|
| Invented | L worse (difference 11.7 answers per seed, larger spread 5) |
| Format | L worse (15.7 against 6) |
| "Not stated" | L worse (52 against 0) |
| Coverage | not distinguishable (0.7 against 6) |

L's invented items are mostly made-up image links, plus the prompt's made-up example company copied into the answer.
L never answers "not stated". B's three seeds differ by at most 2 answers on any measure.

**The flags, each checked by hand:**
- **Held-out:** 101 items, 99 confirmed and 2 rejected. B had 3 items: a home country, confirmed, and an employee count
  written in another form, rejected.
- **Test 2:** 309 items, 302 confirmed and 7 rejected. B had 1 item, an amount in another form, rejected.

All other confirmed items are L's.

**The reports the rule of S1 missed or misread:**
- **21 of 22 located;** 18 texts start at the Item 1 heading of the report's body.
- **2 texts start at a table of contents,** whose "Item" lines have no period, but they run on into Item 1 within the window.
- **1 text is a cross-reference index** followed by the signature page. It holds no business description. In 1 of its 6
  answers B said "not stated", and the 2 invented answers are on this text: they give the company a home country.
- **1 report is missed:** its only "Item 1 ... Business" line is in a 13-heading index.
- **How the texts score:** on the 18 body texts, coverage is 64.2% and format 97/108. On the other 3, coverage is 50.0% and
  format 13/18.

  So a better locate rule would not reach 70% by itself.

**The hand reading of seed 1 (B, 42 answers),** for claims with no flagged number or name:
- **2 answers have an unsupported claim:** a business section describing what the index text "details", and customers that
  the text names only as groups the company works with.
- **2 are borderline.**
- **By hand, seed 1 covers 59/90 facts instead of 57/90:** the key terms miss 2 paraphrases. If the other seeds hold the same
  two (they differ from seed 1 by at most 2 answers), the pooled coverage is about 176/270 (65%). That is still under 70%,
  so the reading does not change.

**The Mac time and tokens:**
- **Per answer, B:** 11.3 s median for the overview and 12.7 s for the business, with 1,256 to 2,899 prompt tokens; 77 and
  106 tokens written (median).
- **On the phone, an estimate from Phase 2f's speeds:** about 26 s of reading plus 6 to 8 s of writing per section, so about
  65 s for both against the spec's 90 s.

  Not measured: step 7 runs only on "build".

## Limits

- **21 texts, 90 stated facts:** one fact is about 0.4% of the pooled coverage, so the coverage gap is 19 facts, not a
  rounding.
- **The seeds are not independent samples.** At temperature 0.2 they give nearly the same answer, so each count moves by whole
  texts or statements: 21 texts and 30 statements, not 126 and 180 answers. "Not stated" misses come by statement, 3 answers
  at a time.
- **The labeller wrote the prompts.** The freeze order and the user's spot-check of the seeded report (6 of 6 confirmed)
  limit this.
- **Key terms undercount paraphrases** by about 2 facts per seed (the hand reading); the rule is read on the key terms, as
  fixed.
- **Large US companies only, and the first 2,500 tokens of Item 1:** a segment described later in Item 1 is null in the
  labels and out of reach of the answer.
- **The prompts are measured on the Mac** (Python `mlx_lm`); the phone gave 17 of 18 identical answers in Phase 2f, but these
  prompts have not run there.
- **The reports are all used.** The 27 reports and both "not stated" sets (the test split in development, test 2 here) are
  now used; a new measurement needs new reports and a fresh "not stated" set.

## What an improve round would change

These are prompt changes only, each aimed at one measured miss. None is measured here.

| Miss | Change | What it must recover |
|---|---|---|
| Coverage (business 52%) | Ask for the segments and the main products by the names the text gives them, in the text's order, instead of a description. | Most of the 19 facts, from segments (24/54) and products (31/54) |
| Format (14 overviews too long) | Ask for about 40 words instead of 50. The median is 54 against a limit of 60, so the overruns are a few words. | 10 answers |
| "Not stated" (8 statements) | A made-up example with events, a workforce and results but no description of the business, answered "Not stated in the text." Five of the 8 misses restate results; two restate events. | 2 statements |
| The locate rule (S1) | Accept "Item" lines without a period when counting a table of contents, and skip an index followed by signatures. | 1 missed report, 3 texts that start in the wrong place |

**What a round needs:**
- **Development:** on the 26 known reports (the 5 development reports, plus these 21, which are now spent as held-out).
- **The freeze:** by commit and hash, as here.
- **The test:**
  - **at least 10 new reports from the user,** admitted by an inclusion rule written first (as in Phase 2h);
  - **a fresh "not stated" set:** test 3 (`Dataset/v3/test3.jsonl`), which no section prompt has seen, after a check like
    Amendment 1's.

**A caution:**
- **Here:** development overstated the business coverage by 21 points.
- **In Phase 2h:** the rule changes gained 21 amounts on the reports they came from and 3 on new ones.

A round's gain on the reports it is written from says little about new ones.

## The user's decision (GATE of step 5)

The spec builds the app steps only on "build". The options:

1. **Improve:** a second round as above, with new reports from the user. It takes about 3 to 5 days of my work (the spec's
   estimate without the app): development, labels of the new reports, the run and the hand check.
2. **Build anyway,** disclosed as the user's decision against the rule. What the app would show:
   - **What stands:** sections that rarely state anything the text does not (1.6%), and the adapter switched off for them.
   - **What is short:** about a third of the key facts are left out, mostly segment and product names, and about 1 overview in
     5 is over 60 words.
   - **What still happens:** the phone timing of step 7 still runs.
3. **Stop here:** the result stands as measured, and the app stays with the metrics.

**The decision (2026-12-10): stop here.**
- **Why:** the user closed the research track after a critical review of the whole project
  ([`research-review.md`](research-review.md)).
- **What follows:** no improve round is run. The prompts (`Prompts/`) and the checker (`Scripts/sections.py`) stay in the
  repository; later product work may reuse them under its own spec and its own measurement.
