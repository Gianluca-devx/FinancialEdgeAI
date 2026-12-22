# Product 2: Snapshot v1 (counts only)

Spec: `Specs/product-2-snapshot-v1.md` (approved on 2026-12-16, under the user's delegation), with Amendment 1
(2026-12-21, written after the live check) and Amendment 2 (2026-12-22, written after the second number check). The live
check's draw, snapshots, filings and checks are private (`RealSet/snapshot-live/`, git-ignored). This file holds only
counts, and names no company.

## What was built

An iPhone app (targets `Snapshot` and `SnapshotTests`, iOS 27, Swift 6). It gives a beginner a snapshot of any US SEC
filer:
- **The numbers** come exact from the SEC's XBRL company facts, with no AI: 12 reported metrics and 6 computed ones. Each
  shows its source, five years of history and its change.
- **The two texts** ("In short" and "How it makes money") are written by Apple's on-device model from Item 1 of the
  10-K. They are shortened by `SectionLength` when too long, and labelled as AI-written.
- **Saved automatically** when a company is opened, and readable offline.
- **No advice wording,** and a stated reason for every missing value.

The work ran in waves, each built in its own worktree, then reviewed and fixed by an adversarial agent:
1. wave A: data, metrics, text, store and presentation;
2. wave B: the builder, the coordinator, the library and the view models;
3. wave C: the views;
4. the wiring;
5. the simulator run;
6. Amendment 1;
7. the final review.

## Acceptance (spec, "Acceptance")

| # | Criterion | Result |
|---|---|---|
| 1 | Builds with no warnings; all tests pass; the research suite stays green | **Met.** 1,108 `SnapshotTests` cases pass, 0 fail, 1 skipped (the live check, gated), 0 Swift warnings. The research suite (407 cases) and the 64 script tests pass |
| 2 | Every tamper patch makes a test fail | **Met.** At least 126 tamper patches, each reverted, none committed (see "Tamper checks") |
| 3 | Every screen and state built; previews in light, dark and AX5; the main flow on the simulator | **Met.** 109 previews rendered and looked at; the main flow run on the simulator (98 screenshots, kept outside the repository) |
| 4 | No number shown differs from its filing | **Met after Amendment 2,** on the 7 filers checked: 0 values differ (see "The number check"). The other 4 built filers were not checked |
| 5 | Privacy: no company name, report text or real number committed; the branch searched before the merge | **Met after a history rewrite** (see "Privacy") |
| 6 | No advice wording; every missing value shows a reason | **Met** (the tests) |

## Tests

- **`SnapshotTests`,** at `c43e3ae`: 1,108 passed, 0 failed, 1 skipped, 0 Swift warnings. The count grew as each step was
  merged:

  | After | Passed |
  |---|---|
  | wave A | 664 |
  | waves B and C | 984 |
  | the wiring | 1,031 |
  | the simulator run | 1,035 |
  | Amendment 1 | 1,078 |
  | the final review | 1,110 |
  | Amendment 2 (3 repeated cases of the removed tag dropped, 1 test added) | 1,108 |

- **The live check** (`LiveCheckTests`) runs only with `TEST_RUNNER_SNAPSHOT_LIVE=1`. It reads the private draw and writes
  counts and snapshots to the private folder.
- **The research suite** (`FinancialEdgeAITests`): 407 passed, 0 failed. **The script tests** (`Scripts/tests`): 64 pass.

## Tamper checks

Each patch broke one rule on purpose, the suite was run, at least one test failed, and the patch was reverted with
`git checkout`:

| Step | Patches |
|---|---|
| wave A (5 modules, built and reviewed) | 68 |
| waves B and C (builder, coordinator, views A and B) | 31 |
| Amendment 1, built (one per change, two for change 1) | 6 |
| Amendment 1, reviewed | 10 |
| the final review's fixes (one per fix) | 10 |
| Amendment 2 (the tag put back) | 1 |
| **In all** | **at least 126** |

The wiring and the simulator run added tests whose failure on the old code was checked, but did not count patches.

## The live check (the simulator, the private draw)

The draw rule was committed before the draw (`d7793db`). It took 12 filers from fixed groups: a bank, an insurer, a
foreign filer, two over-the-counter filers, a filing with Items 1 and 2 together, a filing with a cross-reference
index, and five more listed filers.

| | Run 1 (before the fixes) | Run 2 (before the fixes) | Run 5 (after Amendment 1) |
|---|---|---|---|
| Built | 11 of 12 | 11 of 12 | 11 of 12 |
| The foreign filer (20-F) | the foreign-filer message | the same | the same |
| Item 1 found by its heading | 10 | 10 | 10 |
| Item 1 found by the fallback | 0 (1 not found) | 0 (1 not found) | 1 (553 words) |
| Apple's model | not ready (a fresh simulator) | available | available |
| Overview written | 1 | 10 | 11 |
| Business written (shortened) | 1 (1) | 10 (2) | 11 (3) |
| Metrics with a value (of 198) | 156 | 156 | 162 |
| Missing, with a reason | 42 | 42 | 36 |
| Seconds per filer | 1 to 25 | 2 to 17 | 10 to 19 |

- **The metrics:** 11 filers × 18 metrics = 198. Run 5 shows 114 reported values and 48 computed.
- **The 36 missing in run 5:** 18 `notInFiling`, 17 `inputMissing` and 1 `negativeEquity`.
- **History breaks:** run 5 shows a break in the history (a change of tag between years) for 5 filers, against 3 before.
  Two of the numbers found again by Amendment 1 change tag across the years.
- **Runs 3 and 4** (after Amendment 1) met a very slow SEC: one 4.6 MB file took 52 s, and once stopped partway after
  140 s. In run 3, 3 filers failed on timeouts or a dropped connection. In run 4, 1 filer failed, and 2 more got their
  numbers without their texts. Run 5, with the SEC fast again, built all 11.
- **Run 6** (after Amendment 2, the same draw): 11 of 12 built. Of the 198 metric values, 196 are identical to run 5's and
  2 changed, both as intended: one filer's total debt and debt to equity are now missing, with their reason. That leaves
  160 values (113 reported, 47 computed) and 38 missing: 19 `notInFiling`, 18 `inputMissing` and 1 `negativeEquity`. A
  break in the history shows for 4 filers. Apple's model was not ready on the simulator in this run, so the texts are
  the opening lines; the change does not touch the texts, and run 5's results for them stand.

## The number check (adversarial, one agent per filer)

Each agent compared the app's values with the filing's own statements (current year, previous year, the history and the
labels), and audited every missing metric against the filing's XBRL facts. The check ran on 7 of the 11 built filers:
the bank, the insurer, both over-the-counter filers, the cross-reference filer, and two listed filers chosen for their
missing metrics. The first attempt on all 11 hit the usage limit.

| | Before Amendment 1 | After Amendment 1 | After Amendment 2 |
|---|---|---|---|
| Values compared | 118 | 129 | 129 |
| Match the statement | 92 | 110 | 108 |
| Lines the statements do not show | 14 | 14 | 14 |
| Missing in the app, shown in the filing | 8 | 3 | 7 |
| Differ from the filing | 4 (2 causes) | 2 (1 cause) | **0** |

- **What Amendment 1 changed:** total debt from more tags (a zero no longer hides a value), the largest interest-expense
  tag, a bank's cash tag, the negative-equity reason first, accurate wording for missing numbers, and the Item 1 fallback.
  The 4 differences before it are gone.
- **The 3 still missing after it** exist in the filing only with a dimension, which the SEC's company facts leave out:
  two-class EPS, total debt split by segment, and capital spending under a company axis. Amendment 1 accepts these. Their
  wording, "The SEC's data for this filing doesn't include …", is true.
- **The 2 that still differed after it:** one filer's previous-year total debt, and the debt to equity built on it. The app
  read `NotesPayable`, but that year the filer also had convertible notes under its own, company-specific tag, which
  company facts leave out. So the app showed about one sixth of the statement's debt.
- **What Amendment 2 changed:** the user chose to stop reading `NotesPayable` (2026-12-22). That filer's total debt and debt
  to equity are now missing for both years, with their reason. The cost is 2 current-year values that did match, which is
  why the matches fall from 110 to 108 and the missing rise from 3 to 7.
- **How the last column was obtained:** no agent was run again. Run 6's metrics were compared with run 5's by a script. The
  196 that are identical keep their verdicts, and the 4 compared values of the other 2 were counted as missing.
- **The known limit that stays:** a line filed under a company's own tag is invisible to the app, whichever standard tag it
  reads. The check found one such case on 7 filers. Others can exist on filers not checked.
- **The texts:** the check read the written summaries of 7 companies (14 texts) against Item 1. It found 5 claims that
  Item 1 does not support, in 2 companies: a segment count, and the state of incorporation read as the headquarters. The
  model is greedy, so the same Item 1 gives the same text, and run 5's texts are identical to run 2's where the input is
  the same. Product 1 measured 0 invented items on its 21 texts; this is a different, smaller check of real use.

## The final review (spec step 7)

Four reviewers, one per lens, each checked by a skeptic, then one agent fixed what was confirmed:

| Lens | Reported | Confirmed |
|---|---|---|
| Correctness | 7 | 5 |
| UX against the canvas | 4 | 3 |
| Accessibility | 6 | 2 |
| Privacy and advice | 7 | 1 |
| **In all** | **24** | **11** |

- **10 were fixed**, each with a test and a tamper patch:
  - the located Item 1 text is saved before the model writes;
  - no refresh of a company deleted while its screen is open;
  - no "Writing…" with nothing running;
  - completing one text calls the model once;
  - a refresh takes the new ticker;
  - coming back from a number detail starts nothing;
  - the system red on delete;
  - the empty state's search button;
  - the secondary text's contrast;
  - VoiceOver cues for failures, arrival and stages.
- **The 11th** (a real amount in an early commit) needed the history rewrite below.

## Privacy

- **The search** covered the branch history since `dev` (92fccce): the 29 company names of the private draw files and the
  12 drawn CIKs.
- **It found 2 items, both in code comments of wave A, and no name:**
  - a drawn filer's CIK, as an example in a doc comment;
  - a reported amount, as an example in two doc comments.
- **The fix:**
  - both were replaced in later commits;
  - then, on 2026-12-22, before any merge or push, the branch history was rewritten with `git filter-branch` so that the
    first commits already hold made-up values;
  - the commit that only replaced the CIK became empty and was dropped: 82 commits became 81, and the final code is
    identical (same tree);
  - the merged work branches (`wave-*`, `live-fixes`) were deleted.
- **The search after the rewrite** found 0 hits.
- **The fixtures** are made up: fictional companies, CIKs from 9,900,000, made-up EINs and numbers.

## Open for the user

- The AI note says "It can miss details." but not that a summary can be wrong.
- Item 1 on a cross-reference filing keeps only its first page (running headers). The fallback may reach a heading in
  Item 7.
- "Basic EPS: this filing doesn't report diluted EPS." and the card label "Not reported" can be untrue for a value that
  has only a dimension.
- Copy style: straight against curly apostrophes. "Not written yet…" can show while online, after a timeout.
- Refuted in the review, but worth a later look:
  - the unified log shows which CIKs are opened;
  - no privacy manifest yet (needed for the App Store);
  - the AI texts are not checked for advice wording.
- From the spec:
  - the phone run (the context size, the time, the Apple Intelligence setting, VoiceOver);
  - the SEC contact address in the User-Agent;
  - P/E;
  - the PR to `main`.
