# Spec: Product 2, Snapshot v1 (the first version of the app)

Status: **APPROVED, 2026-12-16,** under the user's delegation of the gates for this session ("work alone, … ask my approval
only if you are blocked"; "You should have everything in order to work alone, if not ask to me"). Approved after an
adversarial review by four agents: SEC data, the text path, UX against the canvas, and architecture and tests. Each lens
was checked by a skeptic. Of 61 findings, 57 were confirmed and 4 refuted. Every confirmed fix is in this text; the record
is at the end.
Product track (`status.md`), after Product 1 (`Specs/product-1-apple-models.md`, Apple's on-device model adopted for the
two texts, with the length safeguard). Follows `Spec-Driven Development.md`. Built from `dev` 92fccce on
`feature/snapshot-v1`.

**Goal:** a first complete version of **Snapshot**, an iPhone app that gives a beginner in finance a quick, clear snapshot of
any US company that files with the SEC. It has three parts:
- "In short" (the company overview) and "How it makes money" (the main business), written by Apple's on-device model from
  the company's own annual report;
- the key numbers, exact from the filing's XBRL data, with no AI.

A company is saved automatically when it is opened, then read offline. The UX and UI follow the design canvas "Company
Snapshot" (version 1797410635-91fc), with the changes listed in "Canvas elements". The logic is unit-tested, and the screens
are checked in previews (light, dark, `.accessibility5`) and on the simulator.

**Out of scope for v1** (the user's decisions are marked):
- P/E and share prices (the user: "Do not include the P/E at the moment");
- comparing companies, alerts or "check for new reports", iPad (the user: later or not now);
- explanations of the numbers (the user: "none");
- languages other than English (the user);
- "Open in the annual report" (the user questioned the extra step; the detail screen names the filing instead);
- Share (v2);
- Private Cloud Compute (no entitlement);
- foreign filers (Form 20-F and 40-F), funds and trusts: they get a clear "not supported yet" state;
- quarterly numbers (10-Q);
- the phone: it is not used without the user's approval. The phone checks are listed at the end, still open.

## What we know before starting

- **The SEC's public APIs** were checked live on 2026-12-16 with a generic client name. All 25 review requests answered 200.
  - `https://www.sec.gov/files/company_tickers_exchange.json`: `{"fields": ["cik","name","ticker","exchange"], "data": [[…]]}`.
    It has 10,348 rows (one per ticker; 1,425 CIKs have several tickers), about 180 KB compressed. Exchanges seen: Nasdaq,
    NYSE, OTC, CBOE, TXSE, and null (150 rows). The row order is neither by CIK nor by ticker.
  - `https://data.sec.gov/submissions/CIK##########.json` (10-digit, zero-padded): `name`, `tickers`, `exchanges`, `sic`,
    `sicDescription` (can be empty), `fiscalYearEnd`, and `filings.recent`. `recent` is a set of parallel arrays (`form`,
    `accessionNumber`, `filingDate`, `reportDate`, `primaryDocument`, `isXBRL`, `isInlineXBRL`, …), newest first. It holds at
    least a year or 1,000 filings, and in every filer checked it held the latest 10-K.
  - `https://data.sec.gov/api/xbrl/companyfacts/CIK##########.json`: `{cik, entityName, facts: {"us-gaap": {Tag: {label,
    description, units: {"USD": [entry]}}}, "dei": …}}`. Each entry is `{start?, end, val, accn, fy, fp, form, filed,
    frame?}`; an instant fact has no `start`. EPS uses the unit `USD/shares`. The files are up to about 7 MB.
  - The document: `https://www.sec.gov/Archives/edgar/data/<cik>/<accession without dashes>/<primaryDocument>`, an inline
    XBRL `.htm` of 1.6 to 13.5 MB raw.
- **The SEC's fair-access rules:** a declared User-Agent, and at most 10 requests per second.
- **Seen in the live data:**
  - A company stopped using a tag (`InterestExpense` ends at FY2023) and moved to another. So a tag chain is tried **per
    period**.
  - Each 10-K reports 2 or 3 years. Older years come from older filings, which are never restated for later splits or
    discontinued operations.
  - An entry's `fy` is the fiscal year of the filing that holds it: the prior-year comparatives of a 10-K carry that 10-K's
    `fy`.
  - Annual durations of 363 to 371 days; consecutive period ends 364 to 371 days apart. Every current value ended exactly on
    the latest 10-K's `reportDate`.
  - `LongTermDebt` includes its current portion. `ShortTermBorrowings` usually includes commercial paper, but not always.
  - Some filers have no `us-gaap` facts (funds), and some report under `ifrs-full` (20-F filers).
  - Item 1 headings vary:
    - the table of contents splits "Item 1." and "Business" onto two lines;
    - one document breaks "Item" and "1." across a source line break, so source white space must be collapsed before block
      tags become line breaks;
    - combined headings such as "Items 1. and 2. Business and Properties";
    - some large filers use a "Form 10-K cross-reference index" with no Item 1 heading in the body;
    - Item 1 often opens with boilerplate (forward-looking statements, "references to we, us, our").
- **What can be reused from the repository:**
  - `FinancialEdgeAI/Services/SectionLength.swift` (pure; 16 tests), shared by a symlink;
  - the Phase 3 prompts in `Prompts/` (v8, hash `eb246e80bd26`), copied byte for byte into the app's resources;
  - the research formulas of `Derivations.swift`. They are written again for the product's own types, because that file is
    tied to the research schema.
- **Product 1:** Apple's on-device model on 21 Item 1 texts:
  - invented 0%, coverage 72.2%; with the length safeguard, format 100% and coverage 66.7%;
  - prompt tokens 1,301 to 3,027 by Apple's count; the Mac's context is 8,192 tokens, the docs say 4,096;
  - about 5 s per call on the Mac.
  - The app reads the **HTML** of the 10-K, not the PDF pages; that difference is not measured. Its text measured up to
    1.87 tokens per word.

## Decisions

| | Decision | Alternative and why not |
|---|---|---|
| D1 | **A new app target `Snapshot`** in `FinancialEdgeAI.xcodeproj`, with its own synchronized folder `Snapshot/`.<br>- iPhone only, iOS 27.0, bundle id `GianlucaPascarella.Dev.Snapshot`.<br>- **Swift 6** language mode, main-actor default isolation, approachable concurrency.<br>- It links no MLX package.<br>- A unit-test target `SnapshotTests` (Swift Testing, Swift 6, hosted by `Snapshot`, folder `SnapshotTests/`), with nonisolated default isolation; view-model suites are `@MainActor`.<br>- `SnapshotApp` detects a test host (`XCTestConfigurationFilePath` in the environment) and then shows an empty scene with no services started.<br>- The research targets are unchanged. | A new Xcode project: it would duplicate the shared files and settings. Reusing the research app: it would lose the research tool. Swift 5 mode: it does not diagnose data races, so "no warnings" would prove nothing. |
| D2 | **Data from the SEC's APIs** over `URLSession`.<br>- **One `SECClient` for the whole app,** with the User-Agent `Snapshot/1.0 (iOS app; contact: see app settings)` held in one constant, and `Accept-Encoding: gzip, deflate`.<br>- At most 8 requests per second: each request reserves its slot, at least 125 ms after the previous slot, before its first suspension.<br>- The developer's contact address is added before any public release (the user's decision; no personal data in the code now). | A third-party data API: a cost, a key, and a dependency. |
| D3 | **Which values count** (the reading rules, in `MetricEngine`). They are listed below the table. | The `frame` field: often missing on the latest year. The entry's `fy`: it is the filing's year, not the value's. |
| D4 | **The metrics:** 12 reported and 6 computed (tables below).<br>- A computed value, current, prior or history, exists only when every input exists, the divisor is not zero, and, for debt to equity, equity is above zero.<br>- **No value is ever estimated, and no stored value is ever non-finite.**<br>- Every missing value has a reason the screen shows. | Fewer metrics: the canvas shows these. A ratio on negative equity: it has no meaning for a beginner. |
| D5 | **The texts** are written by Apple's on-device model when the company is saved, from the body of Item 1. The rules are listed below the table. | Writing the texts on demand: they would not be ready offline. A new prompt for HTML text: a new experiment, measured later if needed. |
| D6 | **Saved companies:** one JSON file per company (`CompanySnapshot`, Codable, with a `schemaVersion`) in Application Support/`Companies/`, created on first use. The save and refresh rules are listed below the table. | SwiftData: more machinery for a list of flat records; JSON files are transparent and easy to test. |
| D7 | **Offline:**<br>- The company list is downloaded once and cached; it is refreshed when it is older than 7 days and the phone is online. Search then works offline.<br>- Saved companies open offline.<br>- Opening an unsaved company offline shows the canvas's offline message.<br>- The online state comes from `NWPathMonitor`, read as an async sequence in a main-actor task (no `pathUpdateHandler`).<br>- The company list loads again by itself when the phone comes back online after an offline or failed state. | Bundling the company list: it goes stale, and it adds a file to update. |
| D8 | **Design:** the canvas in SwiftUI, with system fonts, Dynamic Type, system grouped backgrounds, and the accent `#0064E0` (light) / `#4DA3FF` (dark).<br>- **Better/worse tones** use the canvas colours: light `#E3F5E8`/`#146C2E` and `#FDEEE3`/`#A33E00`; dark `#12301C`/`#6EE79A` and `#3A2312`/`#FFB27A`.<br>- The arrow shows which way the value moved. The judgement is shown by colour **and by a visible word** after the change ("+9.1% · Better", "−0.08 · Worse"). Neutral changes have no word, and VoiceOver speaks the same words.<br>- **Contrast:** text at least 4.5:1; graphics that carry meaning (legend dots, chart bars) at least 3:1 against their background, in light, dark and Increase Contrast, checked by a unit test over `Theme`. Light orange legend dot `#D9650F`; prior-year bars `#5B8FDF`.<br>- Charts use Swift Charts. | Fixed font sizes: they break Dynamic Type. Colour alone: colour-blind users would lose the judgement. |
| D9 | **No advice:**<br>- The app never says buy, sell, good or bad investment. Its only judgement words are "Better" and "Worse" than the prior year, from a fixed direction per metric.<br>- The footer of every snapshot says "Not investment advice".<br>- A test scans every user-facing string for advice words. | — |

### D3, the reading rules

1. **Forms:** only facts whose `form` is "10-K", "10-K/A", "10-KT" or "10-KT/A" count. An annual-length entry from a 10-Q,
   8-K, S-1 or any other form is ignored, even when it was filed later.
2. **Kinds:**
   - a duration metric uses entries with a `start` and 350 to 380 days long (52 and 53-week years);
   - an instant metric uses entries with no `start`.
3. **Units:** `USD`, and `USD/shares` for EPS. `otherCurrency(code)` is set only when, for that period, an entry in a
   non-USD currency unit passes rules 1, 2 and 4 and no USD entry does. A currency unit is a three-letter upper-case code,
   or `<code>/shares` for EPS. Other units (`pure`, `shares` and the like) are ignored.
4. **Periods:** E0 is the latest 10-K's `reportDate`.
   - The current period (k = 0) is the one whose end is within ±3 days of E0.
   - Period k = 1 to 4 is the one whose end is within ±8 days of E0 − k × 365.2425 days. Period 1 is the prior year; up
     to 4 more give the history.
   - When two distinct ends fall in one window, the one closest to its target wins.
5. **Tag choice per period:**
   - For the current period, the chain's tags are tried in order, and the first tag with a qualifying entry wins.
   - For periods 1 to 4, the tag (or composite branch) that gave the current value is tried first. Only when it has no
     value for that period are the other tags of the chain tried, in order.
   - For EPS, periods 1 to 4 use only tags of the same kind as the current value: diluted (`EarningsPerShareDiluted`,
     `EarningsPerShareBasicAndDiluted`) or basic (`EarningsPerShareBasic`).
6. **Latest filed wins:** among several qualifying entries for the same tag and period, the latest `filed` wins
   (restatements). On a tie, the entry from the latest 10-K's accession wins, and otherwise the first in file order.
7. **History link rule:** an entry for period k ≥ 1 is kept only if one of these holds:
   - its accession is the same as that of the value used for period k − 1;
   - that accession's entry for period k − 1, under the same tag, agrees with the value used: within 0.5% of its
     magnitude, or exactly when it is 0.

   At the first period that fails, the history stops and `historyBroken` is set. For the composite total debt, the check
   uses its long-term part. Computed metrics have a point only where every input has a kept point.
8. **Fiscal-year labels:** the current label L is the `fy` of the entries that carry the latest 10-K's accession (the most
   common value). If there are none, it is the year of E0 in UTC. Period k is labelled L − k. An entry's own `fy` is never
   used as a label.
9. **Revised values:** the header and footer name the latest 10-K. When a metric's `source.accession` is not that filing's,
   the detail's Report row says "Revised in Form <form> filed <date>".
10. **Dates:** every SEC date is parsed and shown in UTC (`SECDate`), so a US user never sees a date a day early. Only
    `savedAt` is shown in the device's time zone.

### D4, the metrics

Reported metrics, each with its kind, its unit and its tag chain, tried in order:

| Key | Label | Kind | Chain |
|---|---|---|---|
| revenue | Revenue | duration | Revenues, RevenueFromContractWithCustomerExcludingAssessedTax, RevenueFromContractWithCustomerIncludingAssessedTax, SalesRevenueNet, SalesRevenueGoodsNet, SalesRevenueServicesNet, RevenuesNetOfInterestExpense |
| operatingIncome | Operating income | duration | OperatingIncomeLoss |
| netIncome | Net income | duration | NetIncomeLoss, NetIncomeLossAvailableToCommonStockholdersBasic, ProfitLoss |
| epsDiluted | EPS (per share) | duration, USD/shares | EarningsPerShareDiluted, EarningsPerShareBasicAndDiluted, EarningsPerShareBasic (marked "basic") |
| operatingCashFlow | Operating cash flow | duration | NetCashProvidedByUsedInOperatingActivities, NetCashProvidedByUsedInOperatingActivitiesContinuingOperations |
| capitalSpending | Capital spending | duration, magnitude | PaymentsToAcquirePropertyPlantAndEquipment, PaymentsToAcquireProductiveAssets, PaymentsForCapitalImprovements, PaymentsToAcquireOtherPropertyPlantAndEquipment, PaymentsToAcquireOilAndGasPropertyAndEquipment |
| interestExpense | Interest expense | duration, magnitude | InterestExpense, InterestExpenseNonoperating, InterestExpenseDebt, InterestAndDebtExpense, InterestExpenseOperating |
| cash | Cash | instant | CashAndCashEquivalentsAtCarryingValue, Cash, CashCashEquivalentsRestrictedCashAndRestrictedCashEquivalents (the detail then says "Includes restricted cash") |
| currentAssets | Current assets | instant | AssetsCurrent |
| currentLiabilities | Current liabilities | instant | LiabilitiesCurrent |
| shareholdersEquity | Shareholders' equity | instant | StockholdersEquity, StockholdersEquityIncludingPortionAttributableToNoncontrollingInterest |
| totalDebt | Total debt | instant, composite | see below |

**Total debt** is built in this order:
1. `DebtLongtermAndShorttermCombinedAmount` when present.
2. Otherwise the long-term part: `LongTermDebt`, or `LongTermDebtNoncurrent` plus `LongTermDebtCurrent` when present.
3. Plus `ShortTermBorrowings` when present.
4. `CommercialPaper` is added only when `ShortTermBorrowings` has no value for that period, or when it is larger than
   `ShortTermBorrowings` (then it cannot be part of it).

The value is missing if no long-term tag has a value.

"Magnitude" means the absolute value is shown, as the research schema does for capex and interest expense.

Computed metrics, all marked "Computed" on screen:

| Key | Label | Formula |
|---|---|---|
| freeCashFlow | Free cash flow | operatingCashFlow − capitalSpending |
| operatingMargin | Operating margin | operatingIncome / revenue × 100 |
| netMargin | Net margin | netIncome / revenue × 100 |
| debtToEquity | Debt to equity | totalDebt / shareholdersEquity (missing if equity ≤ 0) |
| currentRatio | Current ratio | currentAssets / currentLiabilities |
| interestCoverage | Interest coverage | operatingIncome / interestExpense |

**Direction** (which change is "better"):
- higher is better: revenue, operating income, net income, EPS, operating cash flow, free cash flow, both margins, current
  ratio, interest coverage, equity;
- lower is better: debt to equity, total debt;
- neutral (no word, no tone): cash, capital spending, interest expense, current assets, current liabilities.

**Where each metric appears:**
- the six key cards: revenue, net income, EPS, free cash flow, debt to equity, current ratio;
- "More numbers": operating margin, operating cash flow, capital spending, cash, interest coverage;
- "All numbers": every metric, grouped Income, Cash flow, Balance sheet, Ratios.

Every key card and every row of More numbers and All numbers opens the number detail; rows have a chevron.

**Change text** (`ChangeCalculator`, in Presentation). The tone and arrow come from the change **as displayed**: a change
that rounds to zero is neutral, has no arrow, and reads "0.0%", "0.00" or "0.0 pts".
- An amount or EPS:
  - the percent change when the prior value is above 0;
  - otherwise the absolute change, with "from" and the prior value.
- A ratio: the absolute difference with 2 decimals (−0.09).
- A margin: points with 1 decimal (+1.2 pts).

### D5, the texts

1. **The input:** the body of Item 1 (`Item1Locator`), cut at a sentence end to at most **1,500 words**. At 1.87 tokens per
   word that is about 2,800 tokens, which leaves room in a 4,096-token context for the instructions, the template and 256
   output tokens.
2. **The prompts:** the Phase 3 v8 prompts as they are. The instructions file is the `Instructions`, the template with
   `{text}` is the prompt, and the files are trimmed, as in Product 1.
3. **The generation:** greedy (`GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 256)`), and a new session
   per text.
4. **The length:** `SectionLength`, called by `SectionsComposer` with `wasCut` (output tokens ≥ 256).
5. **The context guard:**
   - Before each call, `AppleSectionWriter` compares `tokenCount(instructions) + tokenCount(prompt) + 256` with
     `contextSize`; it uses 4,096 when `contextSize` is 0 or less. If the sum does not fit, it throws `.contextExceeded`
     without calling the model.
   - `LanguageModelError.contextSizeExceeded` maps to the same error. The deprecated `LanguageModelSession.GenerationError`
     is not used.
   - `SectionsComposer` retries once with the first half of the words, cut at a sentence end, and only on
     `.contextExceeded`.
6. **Without Apple Intelligence:**
   - "In short" stores the opening lines of Item 1 (`OpeningLines`), or `waitingForAppleIntelligence` when there are none.
   - "How it makes money" stores `waitingForAppleIntelligence`.
   - The note under each card follows the **current** availability at display time.
7. **If Item 1 is not found,** both texts are `descriptionNotFound`.
8. **"Not stated in the text."** (compared after trimming) becomes `notStated`. A thrown error becomes `failed`; the error
   is logged and never shown.
9. **The located text is stored** with the company (`businessText`), so the texts can be written again with no network:
   - when Apple Intelligence becomes available;
   - after an interruption;
   - once per app launch after a failure.

### D6, saving and refreshing

1. A company is saved automatically when its numbers are ready, then saved again when its texts are ready.
2. Opening a saved company shows the saved copy and does not rebuild it. An interrupted copy (a nil text) or a text waiting
   for Apple Intelligence is completed instead (below).
3. **Pull to refresh** builds a new snapshot in memory and replaces the file only when that snapshot is complete: its
   numbers, and both texts set and not `failed`. Otherwise the file stays byte-identical, and the screen says "Couldn't
   update. Showing the saved copy."
4. **Offline,** pull to refresh ends at once with "You're offline. Showing the saved copy." and leaves the file alone.
5. **Swipe to delete** in Saved goes through the `BuildCoordinator`: it cancels any build for that company, then deletes
   the file. A build never saves after a delete. An open snapshot whose file is removed drops the "Available offline" badge.
6. A file that fails to decode, or has another `schemaVersion`, is skipped with a log. It never empties the list.

## Design

### Files (folder `Snapshot/`, synchronized)

Every type and protocol in Models, Data, Metrics, Text, Store, Builder and Presentation is `nonisolated` or an `actor`,
error enums and nested types included. Only App, ViewModels and Views use the default main-actor isolation.

```
Snapshot/
├── App/          SnapshotApp (@main, test-host check), RootView (welcome on first launch, then TabView: Search, Saved),
│                 AppEnvironment (builds the one SECClient, store, directory, writer, coordinator, library)
├── Models/       the contracts below (Step 2), MetricKey+Info (labels, kinds, directions, placement), SECDate
├── Data/         SECEndpoints, SECClient, TickerDirectory, CompanySearch (+ SearchIndex), SubmissionsParser,
│                 CompanyFactsParser
├── Metrics/      MetricCatalog (chains), MetricEngine (D3, returns MetricReport), MetricCalculator (computed, D4)
├── Text/         FilingText, Item1Locator, OpeningLines, AppleSectionWriter, SectionsComposer,
│                 SectionLength.swift (symlink to ../../FinancialEdgeAI/Services/SectionLength.swift)
├── Store/        CompanyStore (actor, JSON files), NetworkMonitor (@Observable, main actor)
├── Builder/      SnapshotBuilder (@concurrent pipeline), BuildCoordinator (@Observable, main actor, app lifetime),
│                 Library (@Observable, main actor: the saved companies, updated after every save and delete)
├── Presentation/ MoneyFormatter, ChangeCalculator, MetricPresenter, SectionPresenter, SnapshotPresenter, Copy (every
│                 user-facing string of the logic), Theme
├── ViewModels/   SearchModel, SnapshotModel, LibraryModel (@Observable, main actor; they take the protocols)
├── Views/        WelcomeView, SearchView, SnapshotView, MetricCardView, MetricDetailView, AllNumbersView, LibraryView,
│                 SectionCardView, StateViews; each screen has a content view that takes plain values, which the
│                 previews render
└── Resources/    the four v8 prompt files (byte-identical, at the bundle root), Assets (AccentColor, AppIcon)
SnapshotTests/    Swift Testing; made-up fixtures named <Module>-<case>.json (no real company name or number)
```

The folder is `Builder/`, not `Build/`: the root `.gitignore` has `build/`, and with `core.ignorecase=true` it would
ignore `Build/`. Before the first commit, `git check-ignore -v --no-index` is run on every new path under `Snapshot/` and
`SnapshotTests/`, and it must print nothing.

### Contracts (Step 2, written before the modules)

```swift
nonisolated struct CompanyListing: Codable, Hashable, Sendable, Identifiable {
    let cik: Int; let name: String
    let tickers: [String]            // in file order; the first is shown
    let exchange: String?            // of the first ticker
    var id: Int { cik }
}
nonisolated struct AnnualFiling: Codable, Hashable, Sendable {
    let form: String; let accession: String; let filingDate: Date; let reportDate: Date
    let primaryDocument: String; let isXBRL: Bool
}
nonisolated struct FilerProfile: Codable, Hashable, Sendable {
    let cik: Int; let name: String; let tickers: [String]; let exchanges: [String]
    let industry: String?            // sicDescription; empty → nil
    let latestAnnual: AnnualFiling?  // the first "10-K" in recent; else the first 10-K/A, 10-KT or 10-KT/A
    let foreignAnnualForm: String?   // "20-F" or "40-F" when one comes before any 10-K
    let isFund: Bool                 // no 10-K family form and recent has N-CSR, N-CSRS, N-CEN or NPORT-P
}
nonisolated struct FactEntry: Codable, Hashable, Sendable {
    let start: Date?; let end: Date; let value: Double; let accession: String
    let fiscalYear: Int?; let fiscalPeriod: String?; let form: String; let filed: Date
}
nonisolated struct CompanyFacts: Sendable {
    let entityName: String
    let usGaap: [String: [String: [FactEntry]]]   // tag -> unit -> entries
}
nonisolated enum MetricKey: String, Codable, CaseIterable, Sendable {
    case revenue, operatingIncome, netIncome, epsDiluted, operatingCashFlow, capitalSpending, interestExpense,
         cash, currentAssets, currentLiabilities, shareholdersEquity, totalDebt,
         freeCashFlow, operatingMargin, netMargin, debtToEquity, currentRatio, interestCoverage
}
nonisolated enum ValueKind: Sendable { case amount, perShare, ratio, percent }
nonisolated enum MetricDirection: Sendable { case higherIsBetter, lowerIsBetter, neutral }
nonisolated enum MetricGroup: Sendable { case income, cashFlow, balanceSheet, ratios }
// MetricKey+Info: label, valueKind, direction, group, isComputed, inputs ([MetricKey]), isKeyCard, isMoreNumbers
nonisolated enum MissingReason: Codable, Hashable, Sendable {
    case notInFiling, otherCurrency(String), inputMissing([MetricKey]), divisorZero(MetricKey), negativeEquity
}
nonisolated struct AnnualPoint: Codable, Hashable, Sendable {
    let fiscalYear: Int; let periodEnd: Date; let value: Double   // finite
}
nonisolated struct MetricSource: Codable, Hashable, Sendable {
    let tags: [String]; let accession: String; let form: String; let filed: Date
    let periodStart: Date?; let periodEnd: Date
}
nonisolated struct MetricResult: Codable, Hashable, Sendable, Identifiable {
    let key: MetricKey
    let current: Double?; let previous: Double?
    let missing: MissingReason?          // why current is nil
    let previousMissing: MissingReason?  // why previous is nil while current is not
    let isComputed: Bool; let isBasicEPS: Bool; let includesRestrictedCash: Bool
    let source: MetricSource?            // nil for computed values
    let history: [AnnualPoint]           // kept points (D3 rule 7), oldest first, the current period last, at most 5
    let historyBroken: Bool
    var id: MetricKey { key }
}
nonisolated struct MetricReport: Sendable { let fiscalYear: Int; let metrics: [MetricResult] }
nonisolated struct BusinessText: Codable, Hashable, Sendable {
    nonisolated enum FoundBy: String, Codable, Sendable { case heading, fallback }
    let text: String; let words: Int; let truncated: Bool; let foundBy: FoundBy
}
nonisolated enum SectionText: Codable, Hashable, Sendable {
    case written(String, shortened: Bool)
    case notStated
    case openingLines(String)            // no Apple Intelligence at save time: the report's own opening sentences
    case waitingForAppleIntelligence
    case descriptionNotFound
    case failed                          // the error is logged, never shown
}
nonisolated struct CompanyTexts: Codable, Hashable, Sendable {
    var overview: SectionText?; var business: SectionText?   // nil: not written yet
}
nonisolated struct CompanySnapshot: Codable, Hashable, Sendable, Identifiable {
    static let currentSchemaVersion = 1
    let schemaVersion: Int
    let cik: Int; let name: String; let tickers: [String]; let exchange: String?; let industry: String?
    let fiscalYear: Int; let filing: AnnualFiling
    var metrics: [MetricResult]
    var businessText: BusinessText?      // nil until the document is read, or when Item 1 is not found
    var texts: CompanyTexts
    var savedAt: Date
    var id: Int { cik }
}
nonisolated enum LoadStage: Equatable, Sendable { case findingReport, readingNumbers, readingDescription, writingSummary, done }
nonisolated enum SECError: Error, Equatable, Sendable { case offline, notFound, blocked, http(Int), badData }
nonisolated enum BuildError: Error, Equatable, Sendable {
    case noAnnualReport, foreignFiler(String), unsupportedFiler, numbersNotReady, network(SECError)
}
nonisolated enum WriterAvailability: Equatable, Sendable {
    case available, unavailable(Reason)
    nonisolated enum Reason: String, Codable, Equatable, Sendable {
        case deviceNotEligible, appleIntelligenceNotEnabled, modelNotReady, other
    }
}
nonisolated enum SectionWriterError: Error, Equatable, Sendable { case contextExceeded, guardrail, refusal, rateLimited, other(String) }
nonisolated struct RawSection: Equatable, Sendable { let text: String; let wasCut: Bool }
nonisolated enum DirectoryState: Equatable, Sendable { case empty, loading, ready(Date), failed(SECError) }
nonisolated enum Tone: Equatable, Sendable { case better, worse, neutral }

nonisolated protocol SECFetching: Sendable { func data(from url: URL) async throws -> Data }   // throws SECError
nonisolated protocol SectionWriter: Sendable {
    var availability: WriterAvailability { get }
    func write(_ section: SectionLength.Section, from text: String) async throws -> RawSection  // throws SectionWriterError
}
nonisolated protocol CompanyStoring: Sendable {
    func all() async -> [CompanySnapshot]; func load(cik: Int) async -> CompanySnapshot?
    func save(_ snapshot: CompanySnapshot) async throws; func delete(cik: Int) async throws
}
nonisolated protocol SnapshotBuilding: Sendable {
    func numbers(for listing: CompanyListing) async throws -> CompanySnapshot              // throws BuildError; texts nil
    func businessText(for snapshot: CompanySnapshot) async throws -> BusinessText?         // the document; throws BuildError
    func texts(from business: BusinessText?, writer: any SectionWriter) async -> CompanyTexts
}
nonisolated protocol CompanyDirectory: Sendable {
    func refresh(online: Bool) async -> DirectoryState
    func state() async -> DirectoryState
    func search(_ query: String, limit: Int) async -> [CompanyListing]
}
@MainActor protocol Connectivity: AnyObject, Observable { var isOnline: Bool { get } }
```

**Step 2 also writes stubs,** one per cross-module function, with its exact signature and a `fatalError("Step 3")` body:
- `SubmissionsParser.parse(_ data: Data) throws -> FilerProfile`
- `CompanyFactsParser.parse(_ data: Data) throws -> CompanyFacts`
- `MetricEngine.report(facts: CompanyFacts, filing: AnnualFiling) -> MetricReport`
- `FilingText.plainText(fromHTML data: Data) -> String`
- `Item1Locator.businessText(in text: String) -> BusinessText?`
- `OpeningLines.text(from business: BusinessText) -> String?`
- `SectionsComposer.compose(business: BusinessText?, writer: any SectionWriter) async -> CompanyTexts`
- `SECEndpoints` (`tickers`, `submissions(cik:)`, `companyFacts(cik:)`, `document(cik:accession:primaryDocument:)`)
- `SECDate` (`calendar`, `parse(_:)`, `format(_:)`)

### Logic

- **SECClient** (an actor, implements `SECFetching`):
  - It takes `transport: @Sendable (URLRequest) async throws -> (Data, URLResponse)` and `clock: any Clock<Duration>`.
  - It reserves the slot before the first suspension: `let slot = max(next, clock.now); next = slot.advanced(by:
    .milliseconds(125)); try await clock.sleep(until: slot)`.
  - Errors: 404 → `notFound`; 403 and 429 → `blocked`; other non-2xx → `http(code)`; `URLError.notConnectedToInternet`,
    `.networkConnectionLost` and `.dataNotAllowed` → `offline`. A cancellation is rethrown as it is.
- **TickerDirectory** (an actor, implements `CompanyDirectory`, `init(directory:client:clock:)`):
  - It caches the raw file and its date in the given directory, and treats the cache as fresh for 7 days.
  - It builds the `SearchIndex` once, on the actor.
  - It groups rows by CIK into one `CompanyListing` per CIK, with the tickers in file order.
- **CompanySearch:**
  - `index(_:) -> SearchIndex` normalises tickers and names once: case, diacritics and punctuation folded.
  - `results(for:in:limit:)` ranks a row by its best ticker: exact ticker, ticker prefix, name prefix, name word prefix,
    name contains. Ties are broken by name. It returns at most 50.
- **SubmissionsParser:** dates use `SECDate`, and the rules are those of `FilerProfile`.
- **CompanyFactsParser:** it is lenient (`val` as an integer or a decimal; a malformed entry is skipped) and keeps only
  `us-gaap`.
- **MetricEngine** applies D3 to each reported metric. **MetricCalculator** computes the six computed metrics per period,
  wherever the D4 conditions hold. No result holds a non-finite value.
- **FilingText.plainText(fromHTML:)** scans the UTF-8 bytes in one pass, with no backtracking regular expression over the
  whole text. The steps, in order:
  1. drop `script`, `style` and `ix:header`;
  2. collapse all white space, line breaks included, to single spaces;
  3. turn the end of a block (`</p> </div> </tr> </li> </h1>`…`</h6> </table>` and `<br>`) into a line break, and the end
     of a cell (`</td> </th>`) into a space;
  4. drop the other tags;
  5. decode entities: named, decimal and hexadecimal, `&nbsp;` included;
  6. trim each line and drop empty lines.

  A made-up 6 MB input must finish in under 3 s on the Debug simulator.
- **Item1Locator.businessText(in:):**
  - A heading line matches, ignoring case:
    `^items?\s*1\s*[.:]?(\s*(and|&)\s*2\s*)?[\s.:\-–—]*(description\s+of\s+(the\s+)?)?(our\s+)?business\b`.
  - A line matching `^items?\s*1\s*[.:]?(\s*(and|&)\s*2)?\s*[.:]?$`, followed by a line starting
    `(description of (the )?)?(our )?business`, counts as one heading.
  - Each heading's section runs to the next line matching `^items?\s*(1a|1b|1c|2|3)\b`; a combined "Items 1 and 2" heading
    runs to `1a|1b|1c|3`. The longest section wins and must have at least 150 words.
  - **The fallback,** used only when no heading gives 150 words: the first standalone line matching
    `^(business|business overview|our business)\.?$` that a line of more than 25 words follows within 3 lines. The section
    runs to the next such line or to `^items?\s*(1a|1b|1c|2|3|7)\b`, and must have at least 150 words. It is flagged
    `foundBy: .fallback`. "Overview" or "General" alone is never used.
  - The result is the body without its heading line, cut at a sentence end (NLTokenizer) to at most 1,500 words, with
    `truncated`.
- **OpeningLines.text(from:)** builds the no-AI fallback in this order:
  1. Skip heading-like lines: 8 words or fewer, with or without a final period, or starting with `(a)`, `A.` or `1.`.
  2. Skip whole paragraphs whose first sentence matches, ignoring case, `forward-looking|references (in|to) |refers? to|as
     used in|unless the context|incorporated (herein )?by reference|this (annual )?report (on form 10-k )?contains`.
  3. From the first remaining paragraph, take full sentences (NLTokenizer) up to 60 words.
  4. If the first such sentence is over 60 words, or nothing remains, return nil.
- **AppleSectionWriter** (implements `SectionWriter`):
  - It maps `SystemLanguageModel.default.availability` to `WriterAvailability`.
  - It loads the bundled prompts with `Bundle.main.url(forResource:withExtension:)`, with no subdirectory, and trims them.
  - It applies D5 rules 3 and 5, and sets `wasCut = usage.output.totalTokenCount >= 256`.
  - It maps errors: `contextSizeExceeded` → `.contextExceeded`; `guardrailViolation` → `.guardrail`; `refusal` →
    `.refusal`; `rateLimited` → `.rateLimited`; anything else → `.other`.
- **SectionsComposer** turns the business text, the writer's availability and its results into `CompanyTexts`, by D5:
  - no business text gives `descriptionNotFound` twice;
  - when the writer is unavailable, it applies D5 rule 6;
  - when it is available, it writes overview then business, each with `SectionLength.apply(raw.text, section:,
    wasCut:)`, the not-stated check and the one retry.
- **CompanyStore** (an actor, `init(directory:)`):
  - It writes atomically, and creates the folder with intermediate directories.
  - `all()` returns the newest saved first, and skips a bad file or another version with a log.
- **SnapshotBuilder** (a nonisolated struct whose methods are `@concurrent`, implements `SnapshotBuilding`). Every parse
  runs inside it, never on the main actor.
  - `numbers(for:)` fetches the submissions, then decides in order:
    - a fund → `.unsupportedFiler`;
    - no 10-K family form and a foreign form → `.foreignFiler`;
    - no 10-K family form at all → `.noAnnualReport`.

    It then fetches the facts:
    - a 404, or no `us-gaap` facts while the filing's `isXBRL` is false → `.numbersNotReady`;
    - empty `us-gaap` otherwise → `.unsupportedFiler`;
    - no `us-gaap` entry carrying the filing's accession → `.numbersNotReady`.

    It runs `MetricEngine` and returns a snapshot with nil texts.
  - `businessText(for:)` fetches the document, then runs `FilingText` and `Item1Locator`.
  - `texts(from:writer:)` calls `SectionsComposer`.
  - `SECError` becomes `BuildError.network(...)`. `CancellationError` and `URLError.cancelled` are rethrown as they are.
- **BuildCoordinator** (main actor, app lifetime, in the environment) owns every build, never a view's `.task`:
  - At most one build runs per CIK, and a second request joins it. Leaving the screen does not cancel it.
  - **A new company:** numbers, save, document, texts, save. It checks `Task.checkCancellation()` before each save.
  - **Completing a saved copy:**
    - when its `businessText` is set, it writes the texts from it with no network, when they are nil, failed (once per
      launch), or waiting while the writer is now available;
    - when `businessText` is nil and a text is nil, it runs the document step if online, and otherwise leaves the texts for
      the screen's "Not written yet" copy.
  - **A refresh:** numbers, document and texts in memory; it saves only a complete snapshot (D6 rule 3).
  - **A delete:** it cancels the CIK's build, then deletes the file and updates `Library`.
  - It publishes, per CIK, the `LoadStage` and the in-memory snapshot as it fills.
- **Library** (main actor, @Observable): the saved companies' summaries (cik, name, tickers, fiscal year, savedAt). It is
  loaded at launch and updated after every save and delete. It is read by Search (the "Saved" mark), Saved, and the
  snapshot's badge.

### UI and UX (the canvas)

All copy that comes from logic lives in `Presentation/Copy.swift` and is tested. Years read "2025" in labels and the
legend, "fiscal year 2025" in subtitles, footers and spoken strings ("FY" is never used).

- **Welcome** (first launch only, `@AppStorage`, scrolls at every size):
  - the app icon, "Snapshot", and the title and subtitle from the canvas;
  - three feature lines:
    - "Exact numbers: Taken from the company's official filing, never guessed by AI."
    - "Works offline: Companies you open are saved automatically. Read them anywhere."
    - "Private: No account. Summaries are written on your iPhone. The app only downloads public filings from the SEC."
  - the Apple Intelligence card: "Summaries are written by Apple Intelligence on your iPhone, with nothing to download.
    Without it, you see the company's own description instead.";
  - "Get started".
- **Search:**
  - a search field (ticker or name) and one row per company: name, then the ticker and exchange, or the ticker alone when
    the exchange is unknown, with a "Saved" mark;
  - with an empty query: the canvas's empty hint, and the recently saved companies;
  - with no results: the canvas's no-results text, word for word;
  - the caption "Every company that files with the SEC. Search works offline." shows only once the list is cached;
  - the list states:
    - "Loading the company list…";
    - "Connect to the internet once to load the company list." (offline with no cache);
    - "Couldn't load the company list." with Retry.
- **Snapshot:**
  - **The header:** the name; the ticker · exchange · industry; "Annual report 2025 · filed Feb 24, 2026"; and the
    "Available offline" badge while the file exists.
  - **"In short" and "How it makes money":** two cards, in this order, each with its text and its note (copy table below).
  - **"Key numbers · 2025":**
    - the legend ("Better / Worse than 2024", dots of D8), hidden when no key card has a tone;
    - six cards in two columns, or one column at accessibility sizes. Each card has the value, a change pill (arrow, change
      text, tone, visible word) and an extra line. A value never truncates or wraps inside a number.
  - **"More numbers"** (rows), and "See all numbers".
  - **The footer:** "Form 10-K · fiscal year 2025 · filed Feb 24, 2026"; "Computed values are calculated by the app from the
    filing's numbers."; "Not investment advice".
  - **Pull to refresh** (D6).
  - **While loading:** the stage line ("Finding the annual report…", "Reading the numbers…", "Reading the company's
    description…", "Writing the summary…"). The numbers show as soon as they are ready, and each text card shows "Writing…"
    until its text is done.
- **Number detail:**
  - the label, the subtitle "<name> · fiscal year 2025", the value, and the pill. For amounts the pill reads "+$351M
    (+9.1%) vs 2024 · Better".
  - **The chart:** "Last N years", a bar chart of the 5 fiscal years ending at the current one (Swift Charts).
    - Years before a history break are not drawn, and the note "Earlier years were reported on a different basis" is
      shown.
    - A missing year inside the range is an empty slot labelled "n/a".
    - Negative bars go below a zero line.
    - Each bar is spoken as "fiscal year 2023, 4.2 billion dollars" or "fiscal year 2022, not reported", with audio-graph
      descriptors.
  - **"Where this number comes from":**
    - Report: "Form 10-K · fiscal year 2025", or "Revised in Form 10-K/A filed Mar 3, 2026";
    - Period: "Sep 29, 2024 – Sep 27, 2025", or "On Sep 27, 2025" for an instant;
    - Exact value: full digits, or "Computed from <input> <value> and <input> <value>";
    - "Includes restricted cash" when it applies.
  - **A missing value** shows its label ("Not reported" or "Not available") and its reason (copy table below).
- **All numbers:** grouped Income, Cash flow, Balance sheet, Ratios; each row shows the value and the change text, or its
  missing label.
- **Saved:**
  - rows read "<name> · Annual report 2025 · saved Dec 16";
  - swipe to delete (D6 rule 5);
  - the empty state points to Search.
- **Edge states:**
  - offline and not saved: the canvas's offline text, word for word;
  - `noAnnualReport`: "This company hasn't filed an annual report (Form 10-K) with the SEC yet.";
  - `foreignFiler(form)`: "This company files its annual report on Form <form>, as companies based outside the US do.
    Snapshot reads Form 10-K only, for now.";
  - `unsupportedFiler`: "Snapshot can't read this filer yet. Funds and trusts report in a different way.";
  - `numbersNotReady`: "The numbers for this report are not available yet. Try again later." with Retry;
  - `network(.blocked)`: "The SEC is limiting requests right now. Try again in a minute." with Retry;
  - other network errors: "Couldn't reach the SEC. Try again." with Retry;
  - `network(.offline)` during a build: the offline text.

**Copy table for the text cards.** The note follows the writer's availability at display time.

| State | Shown |
|---|---|
| `written(t, shortened)` | t, with the canvas note "Written by Apple Intelligence on this iPhone from the annual report. It can miss details.", plus ", then shortened to fit" when shortened |
| `notStated` | the canvas's two lines, word for word |
| `openingLines(t)` | t, with "The opening lines of the company's own description, from its annual report." and the availability note |
| `waitingForAppleIntelligence` | the availability note |
| `descriptionNotFound` | "The company's description could not be found in its annual report." |
| `failed` | "The summary couldn't be written for this report." |
| nil, while a build or a completion runs | "Writing…" |
| nil, offline with nothing running | "Not written yet. It is written the next time you open this company online." |

The availability notes:
- `deviceNotEligible`: "Written summaries need an iPhone that supports Apple Intelligence."
- `appleIntelligenceNotEnabled`: "Turn on Apple Intelligence in Settings for a written summary."
- `modelNotReady` and `other`: "Apple Intelligence is getting ready. The summary is written once it is."
- `available`: the completion runs, and the card shows "Writing…".

**Copy table for missing numbers.**
- A reported metric with no value, or a computed one with an input missing, is "Not reported".
- A computed one blocked by a zero divisor or negative equity is "Not available".

The reasons:
- `notInFiling`: "This filing doesn't report <label, lower case>."
- `otherCurrency(c)`: "The filing reports this in <c>, not US dollars."
- `inputMissing([...])`: "This filing doesn't report <inputs, lower case, joined with "or">, so <label, lower case> can't
  be computed. The app never estimates a missing number."
- `divisorZero(k)`: "The filing reports <label of k, lower case> as zero, so this can't be computed."
- `negativeEquity`: "Shareholders' equity is below zero, so this ratio has no meaning."

**Other cases:**
- **No prior value:** no pill, and the extra line reads "No 2024 value". Spoken: "…, no value for fiscal year 2024".
- **Neutral:** the arrow and the change text in the secondary label colour on a system fill, with no word. Spoken: "up 3.2
  percent".
- **Rounds to zero:** "0.0%", with no arrow. Spoken: "same as fiscal year 2024".
- **Key-card extra line:**
  - reported: "2024: $3.86B";
  - computed: "Computed · 2024: 1.12";
  - net income: "Margin 18.2% · computed".
- **More numbers:** computed rows have the subtitle "Computed by the app".
- **VoiceOver for a card:** "Revenue, 4.21 billion dollars, up 9.1 percent, better than fiscal year 2024". Computed values
  add ", computed". A missing value reads "<label>, not reported, <reason>".

**Canvas elements.**
- **Built word for word:** the Search caption, the empty hint and the no-results text; the offline alert; the notStated
  lines; the AI note; the edge state "No Apple Intelligence".
- **Changed:**
  - the Welcome privacy line (the old one said nothing is sent, which is false);
  - "FY" labels become plain years;
  - better/worse gets a visible word.
- **Dropped:**
  - "Open in the annual report" (the user);
  - the AI storage rows and note (Product 1);
  - the per-company sizes and the "NN MB" header (the files are kilobytes);
  - "Check for new reports" and the new-report badge (the user: no alerts);
  - Share (v2).

**Accessibility:**
- Dynamic Type everywhere, with no fixed sizes. At accessibility sizes (`dynamicTypeSize.isAccessibilitySize`) the key
  cards stack in one column. Pills size by padding, and every screen scrolls.
- VoiceOver strings as above; charts with audio-graph descriptors.
- Touch targets of at least 44 points.
- The contrast of D8, tested.

**Previews:** every view, with made-up data (the canvas's fictional company, through the content views), in light, dark and
`.accessibility5`. No preview touches the network.

## Tests (Swift Testing, `SnapshotTests`, on the simulator)

Each test uses made-up fixtures (`SnapshotTests/Fixtures/<Module>-<case>.json`) built in the SEC's formats, with no real
company name or number. CompanyStore and TickerDirectory tests use temporary directories.

- **SECClient** (fake transport, test clock):
  - the User-Agent and Accept-Encoding headers;
  - 404, 403 and 429, 500, and the offline codes;
  - a cancellation rethrown;
  - 5 concurrent calls at least 125 ms apart.
- **TickerDirectory:** a fresh cache; an 8-day-old cache online and offline; no cache offline; grouping by CIK.
- **Search:** the ranking order on the index; case, diacritics and punctuation; the limit; a multi-ticker CIK found by its
  second ticker, as one row.
- **Parsers:**
  - submissions: a 10-K; 10-K/A only; 10-KT and 10-KT/A; a 20-F before a 10-K; a fund; no annual report; an empty
    sicDescription;
  - company facts: integer and decimal `val`; malformed entries; no `us-gaap`; EPS units.
- **MetricEngine:**
  - periods: current, prior and history; ±3 days for the current (+3 kept, +4 not); the ±8-day windows;
  - years: 52 and 53-week years; a year end in early January; a missing middle year;
  - rule 1 (forms): an annual-length 10-Q, 8-K and S-1 entry ignored, even when filed later;
  - rule 2 (kinds): a quarter-long entry ignored; instants;
  - rule 3 (units): CAD-only gives `otherCurrency`; a `pure` unit is ignored;
  - rule 4 (tags): a chain switching tags across years (the live case); the current tag preferred for the prior year (the
    restated comparative wins); EPS kinds not mixed;
  - rule 6: a restatement, where the latest filed wins;
  - rule 7: the history link rule, with a reverse split and a discontinued-operations restatement;
  - magnitude signs;
  - total debt: each branch, and each commercial-paper case (equal → once; STB > CP → STB; STB absent → CP; STB < CP →
    both);
  - the fiscal-year labels, with comparatives carrying the filing's `fy`;
  - interest expense via `InterestExpenseOperating`;
  - cash preferring `Cash` over the restricted total.
- **MetricCalculator:** each formula; the missing reasons; history alignment; a zero-revenue year and a zero-interest year
  giving no point; every value finite; CompanyStore round-trips the result.
- **Presentation:**
  - `ChangeCalculator`: the percent, absolute, ratio and points changes; a prior value at or below zero; tones per direction;
    a change that rounds to zero;
  - money formatting: K, M, B, T, negative, EPS with 2 decimals;
  - the visible word;
  - the VoiceOver strings;
  - every `MissingReason` × metric giving a fixed, non-empty string;
  - every `SectionText` × availability giving its copy;
  - `SECDate` formatting in America/Los_Angeles ("Feb 24, 2026"), and the label fallback for a `reportDate` of 2023-01-01
    (2023);
  - the contrast of every `Theme` pair;
  - no advice words (buy, sell, invest in, recommend, undervalued, overvalued, cheap, expensive, strong buy) in any string of
    `Copy` or `Theme`, and no "nothing sent".
- **Text:**
  - `FilingText`: white space collapse; the split "Item\n1."; entities; `ix:header` dropped; cells; the 6 MB input timed;
  - `Item1Locator`:
    - the table of contents skipped; the split heading;
    - "Items 1. and 2. Business and Properties" (with U+00A0 runs); "Item 1. — Business"; "Item 1 -- Business"; "Item 1.
      Description of the Business";
    - "Item 10.", "Item 1A." and "Item 1. Business4" not matched;
    - the cross-reference-index fallback; "General" only gives nil; the fallback is not used when a heading gives 150
      words;
    - under 150 words; the 1,500-word cut at a sentence end;
  - `OpeningLines`: each skip pattern; the "(a) … ." subheading; a first sentence over 60 words gives nil.
- **SectionsComposer,** with a fake writer:
  - available;
  - each unavailable reason;
  - not stated (also followed by a newline);
  - cut;
  - long;
  - an error gives `failed`;
  - `.contextExceeded` on the first call, then the retry with half the words;
  - no description.
- **Prompts:** the SHA-256 of the four bundled files' bytes, concatenated in the order overview.instructions,
  overview.template, business.instructions, business.template, starts with `eb246e80bd26`.
- **CompanyStore:** the round trip; the order; delete; a corrupt file and a version-2 file beside a valid one; a save into a
  missing folder.
- **SnapshotBuilder** (fake SEC client):
  - each thrown case, including the fund, `numbersNotReady` (404, `isXBRL` false, no entry with the accession) and
    `foreignFiler`;
  - the document path;
  - parsing off the main thread.
- **BuildCoordinator** (fake builder, store and writer):
  - a new company saves the numbers before the texts;
  - leaving does not cancel;
  - a second request joins the first;
  - a cancel between saves leaves nil texts, not `failed`;
  - a delete during the texts leaves no file;
  - a saved copy with nil texts and a `businessText` is completed offline;
  - one with no `businessText` offline stays nil (the "Not written yet" copy);
  - texts waiting are rewritten once the writer becomes available;
  - a refresh whose document fails leaves the file byte-identical;
  - an offline refresh leaves it unchanged.
- **The view models:** the search states (loading, offline with no cache, failed and retry, no results); the snapshot states
  (loading stages, offline and not saved, each `BuildError`, the badge after a delete).
- **Tamper tests:** a temporary patch in a scratch worktree, never committed. For each patch the suite is run, and the number
  of failing tests is recorded in `Results/product-2-snapshot-v1.md`. One patch per rule, and each must make at least one
  test fail:
  - D3 rules 1 (forms), 4 (the ±3-day current), 5 (the tag per period), 6 (latest filed) and 7 (the history link);
  - the total-debt commercial-paper rule;
  - the longest-section rule of `Item1Locator` (the table of contents);
  - the finite-value guard.

`SectionLength` keeps its tests in `FinancialEdgeAITests`, and the research suite stays green (406 cases).

## Live check (on the simulator, counts only)

1. **The draw.** A script, whose rule and seed are committed before the draw, saves a copy of the company list with its
   SHA-256 and its Last-Modified date. It then picks:
   - from a fixed start index and step, skipping filers with no 10-K: 4 Nasdaq or NYSE filers and 2 OTC filers;
   - the first filer in list order with SIC 6021 or 6022 (a bank), and the first with SIC 6311 or 6331 (an insurer);
   - row 0;
   - the first filer in list order whose latest annual form is a 20-F;
   - the first 10-K in a fixed EDGAR full-text query for a combined "Items 1 and 2" heading, and the first for "Form 10-K
     Cross-Reference Index".

   The CIKs go to the git-ignored `RealSet/snapshot-live/draw.json`. Only the rule, the seed and the hash are committed.
2. **The run:** `TEST_RUNNER_SNAPSHOT_LIVE=1 xcodebuild test …`. The test fails, rather than skips, when it is enabled
   without a draw file.
3. **The record,** per company, as counts only:
   - the snapshot built, or the error;
   - each metric present;
   - Item 1 found by heading, by fallback, or not found, and its words;
   - whether the opening lines would be boilerplate;
   - the texts written.
4. **Re-checks** after fixes use the same draw.
5. **The adversarial number check:** agents compare, for at least 3 built companies, revenue, net income and diluted EPS
   with the income statement of the filing named in each metric's `MetricSource`. The result is reported as counts.

## Acceptance

1. **Build and tests:** the app target builds for the simulator with no warnings in `Snapshot/`. All `SnapshotTests` pass,
   and the research suite stays green.
2. **Tamper tests:** every patch listed under Tests makes at least one test fail.
3. **Screens:** every screen and state listed under UI and UX is built, and the dropped canvas elements are absent. Previews
   render in light, dark and `.accessibility5`. The main flow runs on the simulator: welcome, search, a live snapshot with
   numbers and texts, a number detail, Saved, and offline reading of a saved company.
4. **The live check** is reported as counts. In the adversarial check, no number shown differs from the filing named in its
   `MetricSource`. A difference is a bug, fixed before the merge.
5. **Privacy:** no company name from the private draw files and no report text is committed, and the branch is searched
   before the merge. The fixtures are made up.
6. **Wording:** no advice wording (the test), and every missing value shows a reason (the test).

## Risks

- **XBRL varies between filers:** custom tags, banks and insurers with other revenue concepts. Those show "Not reported"
  with a reason, which is honest but thinner. In the review, a bank had 6 of 12 reported metrics and an insurer 9; the live
  check counts this.
- **Cross-reference-index filers** have no Item 1 heading in the body. The fallback covers some of them; the others show
  `descriptionNotFound`.
- **The phone is not the simulator:** its context size (4,096 tokens by the docs), speed and memory are not measured.
  Before shipping, a phone run needs the user's approval.
- **The HTML Item 1 is not the PDF text of Product 1.** The texts may differ in quality. The live check reads a few by hand
  (counts only).
- **The SEC can block** a client that sends too many requests. There is one client, it spaces its requests, and the error
  has its own message.
- **The history link rule** shortens charts for filers with splits or restatements. This is deliberate: a shorter, true
  chart beats a long one on mixed bases.

## Steps (branch `feature/snapshot-v1`, each one commit or more)

1. **This spec,** reviewed adversarially, then approved under the delegation (`docs`).
2. **The targets, the contracts and the stubs** (`feat`):
   - `Snapshot` and `SnapshotTests`, the Models files, the stubs, the `SectionLength` symlink, the bundled prompts and their
     test, and a placeholder RootView;
   - the `git check-ignore` check.
3. **Wave A, in parallel,** each in its own worktree, with its own simulator and `-derivedDataPath`: Data, Metrics, Text,
   Store, Presentation (`feat`, `test`).
4. **Wave B:** Builder (SnapshotBuilder, BuildCoordinator, Library), AppEnvironment and the view models; then **wave C:**
   the Views, in two parallel parts.
5. **Integration** (`feat`, `fix`): the build, all tests, the previews rendered, the tamper patches.
6. **The live check and the adversarial number check** (`eval`, counts only), recorded in
   `Results/product-2-snapshot-v1.md`.
7. **Review** (a workflow: correctness, UX against the canvas, accessibility, privacy and advice wording), then the fixes
   (`fix`).
8. **The simulator run** (screenshots kept in the scratchpad, not committed), the record, the merge into `dev`.

**Open after v1 (each needs the user):**
- the phone run: the context size, the time, and the Apple Intelligence setting;
- the SEC contact address in the User-Agent;
- P/E;
- a PR to `main` for the v1 milestone.

## Review record (2026-12-16)

Four reviewers each read the draft spec and checked it against the live SEC data, Apple's documentation, the canvas and the
project. A skeptic per lens tried to refute each finding. No company name appears in the findings.

| Lens | Findings | Confirmed | Refuted |
|---|---|---|---|
| SEC data (a harness of D3 on 13 filers, 25 requests) | 13 | 12 | 1 (the User-Agent contact: already covered) |
| Text and Foundation Models (the locator on 8+ documents, the docs) | 10 | 8 | 2 (FilingText details already covered; the options initializer already right in Product 1) |
| UX against the canvas | 20 | 19 | 1 (the directions of equity and debt: a defensible convention) |
| Architecture and tests | 18 | 18 | 0 |

**The main changes from the draft:**
- the `Builder/` folder (`Build/` was ignored by git);
- Swift 6 for the new targets;
- total debt with no double-counted commercial paper;
- fiscal-year labels by period, never from `fy`;
- the history link rule, and the tag per period with the current tag first;
- the forms with 10-KT/A, units and currencies, and funds and filings not yet in XBRL;
- the Item 1 heading pattern, the cross-reference fallback, and an opening-lines rule that skips boilerplate;
- a 1,500-word cap, with a token guard;
- builds owned by an app-level coordinator, and the stored business text, so texts are completed after an interruption or
  once Apple Intelligence is on;
- refresh and delete rules;
- availability notes by reason;
- the copy tables, the visible Better/Worse word, one row per company in Search, and plain years;
- the contracts and stubs for parallel modules;
- UTC dates;
- finite values only;
- the SEC client spacing;
- tamper tests for every D3 rule;
- a reproducible live check.

## Amendment 1 (2026-12-21): after the live check

**What was seen first.** This amendment was written after the live check's two runs (12 drawn filers: 11 built, the
20-F filer refused as planned) and after the adversarial number check on 7 of the 11 built filers (the bank, the insurer,
the two OTC filers, the cross-reference-index filer, and two Nasdaq or NYSE filers chosen for their missing metrics). The
check compared 118 values with the filings' own statements:
- 92 matched, and 14 were lines the statements do not show;
- 8 were missing in the app although the filing shows them;
- 4 differed, from 2 causes (interest expense, and a prior-year total debt of 0).

The core numbers matched wherever the app had them: revenue, net income and diluted EPS. Counts only; the details are
in the git-ignored `RealSet/snapshot-live/`.

**The causes found:**
- **Total debt** is reported under tags outside the D4 chain: `LongTermDebtAndCapitalLeaseObligationsIncludingCurrentMaturities`,
  `LongTermDebtAndCapitalLeaseObligations` (+ `…Current`), `DebtAndCapitalLeaseObligations` and `NotesPayable`. Total debt
  was found under one of these in 4 of the 7 checked filers.
- **A zero hides the real value:** one bank tagged a hidden `LongTermDebt` of 0 for the prior year. Its borrowings line was
  tagged `FederalHomeLoanBankAdvancesLongTerm`, so the app showed a prior-year total debt of 0.
- **The wrong interest tag wins:** one filer carries `InterestExpense` for one kind of note only. The income statement's
  total is under `InterestExpenseNonoperating`, so interest expense and interest coverage were wrong.
- **Cash:** one bank tags its cash total `CashCashEquivalentsAndFederalFundsSold`.
- **Values only with a dimension:** the SEC's company facts drop them (two-class EPS; capital spending under a custom
  axis). The app cannot see these values, so "This filing doesn't report …" was untrue there.
- **Debt to equity reason:** with negative equity and no total debt, it gave "doesn't report total debt" instead of the
  negative-equity reason.
- **Item 1 not found:** the cross-reference-index filer heads its section "Business" deep in the document, and the
  fallback did not find it.

**The changes:**
1. **Total debt (D4)** is built in this order:
   1. The combined total: `DebtLongtermAndShorttermCombinedAmount`, else `DebtAndCapitalLeaseObligations`.
   2. Otherwise the long-term part: the first alternative in this order that has a nonzero value for the period:
      - `LongTermDebt`;
      - `LongTermDebtNoncurrent` (+ `LongTermDebtCurrent` when present);
      - `LongTermDebtAndCapitalLeaseObligationsIncludingCurrentMaturities`;
      - `LongTermDebtAndCapitalLeaseObligations` (+ `LongTermDebtAndCapitalLeaseObligationsCurrent` when present);
      - `NotesPayable`;
      - `FederalHomeLoanBankAdvancesLongTerm`.

      If every alternative that has a value is zero, the long-term part is zero. Rule 5 still orders the alternatives
      for periods 1 to 4: the current period's alternative comes first, then the order above. A zero moves on to the
      next alternative.
   3. Steps 3 and 4 (`ShortTermBorrowings`, `CommercialPaper`) are unchanged.
2. **Interest expense:** among the chain's tags that pass rules 1 to 4 and 6 for a period, the largest magnitude wins.
   Rule 5 does not apply here, because a chain tag can be a part of the statement's total but never more than it.
   Rule 7 still links the years.
3. **Cash:** the chain becomes `CashAndCashEquivalentsAtCarryingValue`, `Cash`, `CashCashEquivalentsAndFederalFundsSold`,
   then the restricted total.
4. **Debt to equity:** when shareholders' equity has a value of zero or below, the reason is `negativeEquity` (or
   `divisorZero` at exactly zero, as before), even when total debt is missing.
5. **The copy for missing numbers:**
   - `notInFiling`: "The SEC's data for this filing doesn't include <label, lower case>."
   - `inputMissing`: "The SEC's data for this filing doesn't include <inputs, lower case, joined with "or">, so <label,
     lower case> can't be computed. The app never estimates a missing number."
   - Both are true when a value is truly absent, when it sits under a tag the app does not read, and when it has a
     dimension.
6. **The Item 1 fallback** tries each standalone heading line that matches, in document order. The first whose section
   has at least 150 words wins (it no longer stops at the first match). The cause is checked on the live filer's
   document before the fix, and any further change is written here first.

**Not changed, recorded:**
- **Dimensional-only values** (two-class EPS, capital spending under a custom axis) stay missing, with the accurate copy
  above.
- **Net margin** can look high when net income includes a one-off gain from discontinued operations. It is correct by D4.
- **The texts:** the number check counted 5 claims that the business text does not support, in 12 written summaries
  (2 of 6 companies). Examples: a segment count, and the state of incorporation read as the headquarters. Product 1 had
  measured 0 invented items on its 21 texts. The note "It can miss details." does not say a summary can be wrong. That
  wording is the user's decision (open after v1).

**Tests and checks:** each change gets a test and a tamper patch, recorded with the others. The live check is run again
on the same draw, and the number check on the same 7 filers, after the fixes.

## Amendment 2 (2026-12-22): `NotesPayable` leaves the total-debt chain

**What was seen first.** This amendment was written after the second number check, on the same 7 filers: 129 values, of
which 110 matched and 2 differed. Both came from one filer. Its previous-year total debt was read from `NotesPayable`, a
tag that Amendment 1 had added because of this same filer's current year. In the previous year the filer also had
convertible notes under its own, company-specific tag. The SEC's company facts keep only the standard tags, so the app
could not see them, and it showed about one sixth of the debt. Debt to equity inherited the error.

**The decision (the user, 2026-12-22):** remove the tag. The other two options were to keep it with a note, and to keep it
for the current year only. The app shows exact numbers, and a missing number with its reason is better than a wrong one.

**The change:** in Amendment 1's change 1, step 2, the alternative `NotesPayable` is removed. The others keep their order:
`LongTermDebt`; `LongTermDebtNoncurrent` (+ `LongTermDebtCurrent`);
`LongTermDebtAndCapitalLeaseObligationsIncludingCurrentMaturities`; `LongTermDebtAndCapitalLeaseObligations` (+ `…Current`);
`FederalHomeLoanBankAdvancesLongTerm`. Nothing else changes.

**What it costs:** a filer that reports its debt only under `NotesPayable` shows total debt as missing, for every year,
even where the value would have been right. Of the 11 built filers, 1 is affected.

**The known limit that stays:** a debt line under a company-specific tag is invisible to the app whichever standard tag it
reads. This amendment removes the one case found, not the general risk.

**Tests and checks:** a test that the tag is not read, and a tamper patch that puts it back. The live check is run again on
the same draw, and that filer's total debt and debt to equity are checked again.
