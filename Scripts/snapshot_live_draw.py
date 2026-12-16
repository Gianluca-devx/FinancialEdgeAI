#!/usr/bin/env python3
"""Product 2, the Snapshot v1 live check: the draw (spec Specs/product-2-snapshot-v1.md, "Live check").

The rule and its constants are committed BEFORE the draw is run. The draw itself (the company list copy and the CIKs) goes
to the git-ignored RealSet/snapshot-live/, and only counts are printed: no company name, ticker or CIK.

The rule:
1. Save a copy of the SEC company list (company_tickers_exchange.json) with its SHA-256 and Last-Modified date.
2. Scan the list in file order from row 0 (one fetch of the submissions file per new CIK, at most SCAN_FROM_TOP fetches):
   - "row0": the CIK of row 0, whatever it files;
   - "20-F": the first filer whose latest annual form (first of the 10-K family, 20-F or 40-F in `recent`) is a 20-F;
   - "bank": the first filer with SIC 6021 or 6022 whose latest annual form is in the 10-K family;
   - "insurer": the first filer with SIC 6311 or 6331 whose latest annual form is in the 10-K family.
3. From row START, step STEP (wrapping), skipping CIKs already drawn and filers whose latest annual form is not in the
   10-K family, take 4 Nasdaq or NYSE filers ("nasdaq-nyse") and 2 OTC filers ("otc"), at most SCAN_STEPPED fetches.
4. Two structural cases from the SEC full-text search, forms 10-K, filed FROM_DATE to TO_DATE: the hits sorted by file
   date (newest first) then accession, the first main 10-K document whose CIK is not drawn yet:
   - "items-1-and-2": the phrase "Items 1 and 2";
   - "xref-index": the phrase "Form 10-K Cross-Reference Index".
"""

import gzip
import hashlib
import json
import pathlib
import sys
import time
import urllib.parse
import urllib.request

USER_AGENT = "SnapshotPrototype/0.1 (iOS app in development)"
TICKERS_URL = "https://www.sec.gov/files/company_tickers_exchange.json"
SUBMISSIONS_URL = "https://data.sec.gov/submissions/CIK{cik:010d}.json"
SEARCH_URL = "https://efts.sec.gov/LATEST/search-index"

# The constants of the rule (fixed before the draw).
START = 1000
STEP = 97
SCAN_FROM_TOP = 250
SCAN_STEPPED = 150
FROM_DATE = "2025-06-01"
TO_DATE = "2026-12-15"
PHRASES = {"items-1-and-2": '"Items 1 and 2"', "xref-index": '"Form 10-K Cross-Reference Index"'}
WANT_STEPPED = {"nasdaq-nyse": 4, "otc": 2}
MIN_INTERVAL = 0.2  # at most 5 requests per second (the SEC allows 10)

TEN_K_FAMILY = {"10-K", "10-K/A", "10-KT", "10-KT/A"}
FOREIGN = {"20-F", "20-F/A", "40-F", "40-F/A"}
BANK_SIC = {"6021", "6022"}
INSURER_SIC = {"6311", "6331"}

OUT = pathlib.Path(__file__).resolve().parent.parent / "RealSet" / "snapshot-live"


# ---- pure rules (tested in Scripts/tests/test_snapshot_live_draw.py) -----------------------------------------------

def latest_annual_form(submissions):
    """The first form of the 10-K family, 20-F or 40-F in `recent` (newest first), normalised; None when there is none."""
    for form in submissions.get("filings", {}).get("recent", {}).get("form", []):
        if form in TEN_K_FAMILY:
            return "10-K"
        if form in FOREIGN:
            return form.split("/")[0]
    return None


def classify_top(submissions):
    """The top-scan groups a filer can fill: a subset of {"20-F", "bank", "insurer"}."""
    groups = set()
    annual = latest_annual_form(submissions)
    sic = str(submissions.get("sic") or "")
    if annual == "20-F":
        groups.add("20-F")
    if annual == "10-K" and sic in BANK_SIC:
        groups.add("bank")
    if annual == "10-K" and sic in INSURER_SIC:
        groups.add("insurer")
    return groups


def stepped_group(exchange):
    """The stepped-scan group of a list row's exchange, or None."""
    if exchange in ("Nasdaq", "NYSE"):
        return "nasdaq-nyse"
    if exchange == "OTC":
        return "otc"
    return None


def stepped_rows(count, start=START, step=STEP):
    """Row indices from start by step, wrapping, each row once."""
    seen, index = set(), start % count
    while index not in seen:
        seen.add(index)
        yield index
        index = (index + step) % count


def first_search_hit(hits, drawn):
    """The first main 10-K document of the full-text search hits, newest file date first, whose CIK is not drawn."""
    def key(hit):
        source = hit.get("_source", {})
        return (source.get("file_date", ""), source.get("adsh", ""))
    for hit in sorted(hits, key=key, reverse=True):
        source = hit.get("_source", {})
        if source.get("form") != "10-K" or source.get("file_type") != "10-K":
            continue
        ciks = [int(c) for c in source.get("ciks", []) if str(c).isdigit()]
        if ciks and ciks[0] not in drawn:
            return ciks[0]
    return None


# ---- network ----------------------------------------------------------------------------------------------------------

class Client:
    def __init__(self):
        self.last = 0.0
        self.requests = 0

    def get(self, url):
        wait = self.last + MIN_INTERVAL - time.monotonic()
        if wait > 0:
            time.sleep(wait)
        self.last = time.monotonic()
        self.requests += 1
        request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept-Encoding": "gzip, deflate"})
        with urllib.request.urlopen(request, timeout=60) as response:
            body = response.read()
            if response.headers.get("Content-Encoding") == "gzip":
                body = gzip.decompress(body)
            return body, response.headers

    def json(self, url):
        return json.loads(self.get(url)[0])


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    if (OUT / "draw.json").exists():
        sys.exit("A draw exists already (RealSet/snapshot-live/draw.json): re-checks use the same draw.")
    client = Client()

    body, headers = client.get(TICKERS_URL)
    (OUT / "tickers.json").write_bytes(body)
    tickers = json.loads(body)
    fields = tickers["fields"]
    rows = [dict(zip(fields, row)) for row in tickers["data"]]
    record = {"tickersSha256": hashlib.sha256(body).hexdigest(), "tickersLastModified": headers.get("Last-Modified"),
              "rows": len(rows), "rule": {"START": START, "STEP": STEP, "SCAN_FROM_TOP": SCAN_FROM_TOP,
                                          "SCAN_STEPPED": SCAN_STEPPED, "FROM_DATE": FROM_DATE, "TO_DATE": TO_DATE}}
    drawn = {}      # cik -> [groups] (row 0 can also fill a top-scan group)
    cache = {}      # cik -> submissions

    def submissions(cik):
        if cik not in cache:
            cache[cik] = client.json(SUBMISSIONS_URL.format(cik=cik))
        return cache[cik]

    # Step 2: the top scan.
    wanted_top = {"20-F", "bank", "insurer"}
    fetches = 0
    for index, row in enumerate(rows):
        cik = int(row["cik"])
        if index == 0:
            drawn.setdefault(cik, []).append("row0")
        if not wanted_top or fetches >= SCAN_FROM_TOP:
            break
        if cik in cache:
            continue
        fetches += 1
        groups = sorted(classify_top(submissions(cik)) & wanted_top)
        if groups:
            wanted_top.discard(groups[0])
            drawn.setdefault(cik, []).append(groups[0])
    record["topScanFetches"] = fetches
    record["topScanMissing"] = sorted(wanted_top)

    # Step 3: the stepped scan.
    counts = {group: 0 for group in WANT_STEPPED}
    fetches = 0
    for index in stepped_rows(len(rows)):
        if all(counts[g] >= n for g, n in WANT_STEPPED.items()) or fetches >= SCAN_STEPPED:
            break
        row = rows[index]
        cik, group = int(row["cik"]), stepped_group(row.get("exchange"))
        if group is None or counts[group] >= WANT_STEPPED[group] or cik in drawn:
            continue
        fetches += 1
        if latest_annual_form(submissions(cik)) != "10-K":
            continue
        drawn[cik] = [group]
        counts[group] += 1
    record["steppedScanFetches"] = fetches
    record["steppedCounts"] = counts

    # Step 4: the structural cases.
    for group, phrase in PHRASES.items():
        query = urllib.parse.urlencode({"q": phrase, "forms": "10-K", "dateRange": "custom",
                                        "startdt": FROM_DATE, "enddt": TO_DATE})
        hits = client.json(f"{SEARCH_URL}?{query}").get("hits", {}).get("hits", [])
        cik = first_search_hit(hits, drawn)
        if cik is not None:
            drawn[cik] = [group]
        record[f"search-{group}-hits"] = len(hits)

    record["draw"] = [{"cik": cik, "groups": groups} for cik, groups in drawn.items()]
    record["requests"] = client.requests
    (OUT / "draw.json").write_text(json.dumps(record, indent=1))

    by_group = {}
    for groups in drawn.values():
        for group in groups:
            by_group[group] = by_group.get(group, 0) + 1
    print(f"draw saved: {len(drawn)} filers {dict(sorted(by_group.items()))}; list rows {len(rows)}, "
          f"sha256 {record['tickersSha256'][:12]}; requests {client.requests}; top-scan missing {record['topScanMissing']}")


if __name__ == "__main__":
    main()
