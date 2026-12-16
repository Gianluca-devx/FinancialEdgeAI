//
//  SECDate.swift
//  Snapshot
//
//  SEC dates are calendar days. They are parsed and shown in UTC, so a US user never sees a date a day early
//  (spec D3 rule 10). Only `savedAt` is shown in the device's time zone.
//

import Foundation

nonisolated enum SECDate {

    /// Gregorian, UTC.
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// "yyyy-MM-dd" to UTC midnight; nil for anything else.
    static func parse(_ string: String) -> Date? {
        let parts = string.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1...12).contains(month), (1...31).contains(day)
        else { return nil }
        let components = DateComponents(year: year, month: month, day: day)
        guard let date = calendar.date(from: components),
              calendar.component(.day, from: date) == day  // rejects 2026-02-31
        else { return nil }
        return date
    }

    /// "Feb 24, 2026", in UTC and English.
    static func format(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: Locale(identifier: "en_US"),
                                        calendar: calendar, timeZone: calendar.timeZone))
    }

    /// The year of a date in UTC.
    static func year(of date: Date) -> Int { calendar.component(.year, from: date) }

    /// Whole days from `a` to `b` (negative when `b` is earlier).
    static func days(from a: Date, to b: Date) -> Int {
        calendar.dateComponents([.day], from: a, to: b).day ?? 0
    }
}
