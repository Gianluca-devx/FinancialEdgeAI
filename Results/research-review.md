# A critical review of the research track (2026-12-10)

**Written at the user's request after Phase 3**, to decide whether the project was worth more time. After reading it, the user
closed the research track and moved product work to a separate track.

The project lasted about 10 weeks (2026-10-01 to 2026-12-10), with 14 releases (`v0.1` to `v2.8.0`); Phase 3 closes with
`v2.9.0`. The AI
assistant proposed the phases and the user approved them, so the choices criticised below are shared. Counts only, and no
company is named.

## In short

The research question is mostly answered, and the phone was not the main obstacle. What proved out of reach was one
combination: a 4-billion-parameter model on the phone reading whole annual-report PDFs and returning exact numbers. That is at
the edge of what a model of this size does well. For the reports used here it was also unnecessary, because their numbers
already exist in machine-readable form.

## Two goals, mixed from the start

1. **Research:** can a small language model be specialised to extract financial data, and is running it on an iPhone
   practical?
2. **Product:** an app that turns a report into a company overview, the main business and the key metrics.

The phases were planned as one track serving both goals. Much of the later difficulty comes from that: research results were
read as product progress, and product needs pushed the research towards harder inputs.

## What the project showed

**On short, clean text: yes.**
- **Specialisation works.** A LoRA adapter raised the fully correct answers from 57 to 85 of 90
  ([`lora-v3-analysis.md`](lora-v3-analysis.md)), and from 34 to 77–81 of 90 on wording it had never seen.
- **The phone runs it.** About 11 s per statement and 2.9 GiB of memory on an iPhone 16, offline.

**On real annual reports: no, at the quality bar that was set.**
- **The synthetic gains did not transfer.** On passages from real reports, `lora-v2` was no better than the unmodified model.
  `lora-v3` invented fewer values, but a third seed made part of that gain indistinguishable from the noise
  ([`lora-seed3-analysis.md`](lora-seed3-analysis.md)). The real passages held almost no values to extract (0 to 3 per set),
  so they mostly measured whether the model stays silent, not whether it extracts.
- **On the statement pages of whole PDFs,** the model was correct on 53 to 62% of the amounts
  ([`phase-2f-analysis.md`](phase-2f-analysis.md)). Its errors were structural: the oldest of three year columns, and the row
  next to the right one.
- **A table reader written in code** never showed a wrong amount. It read 81% of the amounts on its first test
  ([`phase-2g-analysis.md`](phase-2g-analysis.md)), but after a second round, 55% on new reports
  ([`phase-2h-analysis.md`](phase-2h-analysis.md)). Each new set of reports brought layouts that the rules did not know.
- **The overview and business texts** rarely state what the report does not (1.6% of answers), but cover 63% of the key facts
  ([`phase-3-analysis.md`](phase-3-analysis.md)).

## Hardware, model or choices?

### Hardware: a small part
- **It caps the model at about 4 billion parameters** (4-bit) on an 8 GB iPhone.
- **It never stopped a measured run.** A statement took about 11 s, a statement page about 19 s, and a section is estimated
  at about 30 s. The cost was thermal slowdown on long runs, not failure.

### The model: a real part
- **What a 4B model does reliably:** copy a value from a short sentence, and write a cautious summary.
- **What it does not:** read tables with several years of figures, or tell apart many similar rows.
- **Not measured:** a larger model on the same reports. So it is not known how much of the gap is the model's size and how
  much is the task. This is the main gap in the evidence.

### Choices: the largest part
1. **The proxy came first.** For about four weeks (Phases 1 to 2e) the work trained and measured on one-sentence synthetic
   statements, before looking closely at the real input: a long PDF whose numbers are in tables. The synthetic task was
   solved, but it was not the real one.
2. **The structured data already existed.** All 27 reports are US 10-K filings, and every 10-K is filed with its financial
   values tagged in XBRL, which the SEC publishes free of charge. Each value comes with its period and unit:
   - revenue;
   - net income;
   - earnings per share;
   - operating cash flow;
   - capital expenditure.

   Companies choose among a few tag names for the same item, so a small mapping is still needed, but there is no table to
   read. Reading the printed PDF with a model rebuilt this data imperfectly. Listed EU companies tag their annual reports in
   the same way (ESEF). This should have been raised after the PDF pilot (Phase 2f), instead of two rounds of a table reader.
3. **The process was heavy for a personal project.** It kept every number trustworthy, which is why this review can be
   precise. But each question cost days. Its parts:
   - a written spec per phase;
   - code frozen by hash before held-out data;
   - three seeds;
   - hand-checked flags.

   With 27 reports in all, every test used some of them up, so each new question needed new reports. The thresholds were
   also set before any use of the app, so "improve" did not mean "unusable".
4. **Running on the device adds little for public filings.** Privacy and offline use are its strengths, and they matter
   most for documents that are not public.

## What remains of value

- **A measured answer to the research question,** with its limits stated. The negative results are results too.
- **Skills that transfer:** MLX on iOS, LoRA training, building a dataset, evaluation design, and measuring on a device.
- **Parts that work and can be reused:**
  - extraction from pasted text, the value parser and the derived ratios;
  - the safeguards of Phase 2c;
  - a table reader that never shows a wrong amount;
  - a keyword search that found every statement page;
  - section prompts that rarely invent.
- **Missing: a usable product.** The app still needs pasted text, with no PDF import and no sections.

## Is more time worth it?

- **As a learning or portfolio project:** yes, but only to close it, with a technical summary and an explanatory one. No more
  research phases.
- **As an app to use:** yes, with a different design:
  - the metrics from the filings' structured data;
  - the on-device model only where it is already safe, for the overview and the business.
- **The original research path** (a small model reading whole PDF reports on the phone at a high bar): not now. The chance of
  progress per week is low. It would need a larger model or a model that reads page images, and both are bets.

**The user's decision (2026-12-10):** close the research track with the two summaries, and plan product work separately,
from the start.
