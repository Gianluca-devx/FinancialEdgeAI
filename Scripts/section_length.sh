#!/bin/sh
# Product 1, Amendment 1 (Specs/product-1-apple-models.md, L5): builds the Mac driver of the length safeguard from the app's
# own source file (FinancialEdgeAI/Services/SectionLength.swift, the same file the app compiles) and runs it from the
# repository root.
#
#   Scripts/section_length.sh --answers RealSet/sections/heldout/answers.A.jsonl --out RealSet/sections/heldout/answers.A.short.jsonl
#
# Then score with the Phase 3 checker, unchanged:  python3 Scripts/sections.py check --answers <the --out file> ...
set -e
ROOT=$(cd "$(dirname "$0")/.." && pwd)
BIN="${TMPDIR:-/tmp}/financialedgeai-section-length"
swiftc -O -swift-version 5 -o "$BIN" "$ROOT/FinancialEdgeAI/Services/SectionLength.swift" "$ROOT/Scripts/section_length/main.swift"
cd "$ROOT"
exec "$BIN" "$@"
