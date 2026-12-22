//
//  CompanyFactsParser.swift
//  Snapshot
//
//  Reads the companyfacts file, leniently, keeping only us-gaap (spec Logic). The file is up to about 7 MB: it is
//  decoded once into lenient Decodable structs (only `us-gaap` is decoded), then the dates are parsed with a cache,
//  since the same few hundred dates repeat across thousands of entries. The caller runs it off the main actor.
//

import Foundation

nonisolated enum CompanyFactsParser {

    /// Throws `SECError.badData` when the file is not a companyfacts file (not a JSON object with a `facts` object).
    /// No `us-gaap` gives an empty map. Every unit is kept, in file order. An entry is skipped when it lacks `end`,
    /// `val`, `accn`, `form` or `filed`, when a date is not "yyyy-MM-dd", or when `val` is not a finite number.
    static func parse(_ data: Data) throws -> CompanyFacts {
        let raw: RawFile
        do {
            raw = try JSONDecoder().decode(RawFile.self, from: data)
        } catch {
            throw SECError.badData
        }

        var dates: [String: Date] = [:]
        func date(_ string: String) -> Date? {
            if let cached = dates[string] { return cached }
            let parsed = SECDate.parse(string)
            if let parsed { dates[string] = parsed }
            return parsed
        }

        var usGaap: [String: [String: [FactEntry]]] = [:]
        usGaap.reserveCapacity(raw.facts.usGaap.count)
        for (tag, concept) in raw.facts.usGaap {
            var units: [String: [FactEntry]] = [:]
            for (unit, list) in concept.units {
                var entries: [FactEntry] = []
                entries.reserveCapacity(list.entries.count)
                for case let entry? in list.entries {
                    guard let end = date(entry.end), let filed = date(entry.filed) else { continue }
                    var start: Date?
                    if let startString = entry.start {
                        guard let parsed = date(startString) else { continue }
                        start = parsed
                    }
                    entries.append(FactEntry(start: start, end: end, value: entry.val, accession: entry.accn,
                                             fiscalYear: entry.fy, fiscalPeriod: entry.fp, form: entry.form,
                                             filed: filed))
                }
                if !entries.isEmpty { units[unit] = entries }
            }
            if !units.isEmpty { usGaap[tag] = units }
        }
        return CompanyFacts(entityName: raw.entityName, usGaap: usGaap)
    }

    // MARK: - The file's shape (only the fields used)

    private nonisolated struct RawFile: Decodable {
        let entityName: String
        let facts: RawFacts

        private enum CodingKeys: String, CodingKey { case entityName, facts }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            entityName = (try? container.decodeIfPresent(String.self, forKey: .entityName)) ?? ""
            facts = try container.decode(RawFacts.self, forKey: .facts)
        }
    }

    /// Only `us-gaap` is decoded; `dei`, `ifrs-full` and the others are skipped.
    private nonisolated struct RawFacts: Decodable {
        let usGaap: [String: RawConcept]

        private enum CodingKeys: String, CodingKey { case usGaap = "us-gaap" }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            usGaap = (try? container.decodeIfPresent([String: RawConcept].self, forKey: .usGaap)) ?? [:]
        }
    }

    /// A tag: its entries by unit. A tag or unit of the wrong shape gives nothing, not an error.
    private nonisolated struct RawConcept: Decodable {
        let units: [String: RawEntryList]

        private enum CodingKeys: String, CodingKey { case units }

        init(from decoder: any Decoder) throws {
            let container = try? decoder.container(keyedBy: CodingKeys.self)
            units = (try? container?.decodeIfPresent([String: RawEntryList].self, forKey: .units)) ?? [:]
        }
    }

    private nonisolated struct RawEntryList: Decodable {
        /// Nil where an entry is malformed.
        let entries: [RawEntry?]

        init(from decoder: any Decoder) throws {
            entries = (try? decoder.singleValueContainer().decode([LenientEntry].self).map(\.entry)) ?? []
        }
    }

    private nonisolated struct LenientEntry: Decodable {
        let entry: RawEntry?

        init(from decoder: any Decoder) throws {
            entry = try? RawEntry(from: decoder)
        }
    }

    /// One entry with its dates still as strings. `val` decodes from a JSON integer or decimal.
    private nonisolated struct RawEntry: Decodable {
        let start: String?
        let end: String
        let val: Double
        let accn: String
        let fy: Int?
        let fp: String?
        let form: String
        let filed: String

        private enum CodingKeys: String, CodingKey { case start, end, val, accn, fy, fp, form, filed }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            start = try container.decodeIfPresent(String.self, forKey: .start)
            end = try container.decode(String.self, forKey: .end)
            val = try container.decode(Double.self, forKey: .val)
            guard val.isFinite else {
                throw DecodingError.dataCorruptedError(forKey: .val, in: container, debugDescription: "not finite")
            }
            accn = try container.decode(String.self, forKey: .accn)
            fy = try? container.decodeIfPresent(Int.self, forKey: .fy)
            fp = try? container.decodeIfPresent(String.self, forKey: .fp)
            form = try container.decode(String.self, forKey: .form)
            filed = try container.decode(String.self, forKey: .filed)
        }
    }
}
