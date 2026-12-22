//
//  MetricCalculator.swift
//  Snapshot
//
//  The six computed metrics of spec D4, for the current year, the prior year and each history year. A value exists
//  only when every input exists, the divisor is not zero and, for debt to equity, equity is above zero. No value is
//  ever estimated, and none is non-finite.
//

import Foundation

nonisolated enum MetricCalculator {

    /// A formula's value, or why it has none.
    nonisolated enum Outcome: Equatable, Sendable {
        case value(Double)
        case missing(MissingReason)

        var value: Double? {
            if case .value(let value) = self { return value }
            return nil
        }

        var reason: MissingReason? {
            if case .missing(let reason) = self { return reason }
            return nil
        }
    }

    /// The six computed metrics, in `MetricKey.computed` order, from the reported results.
    static func results(from reported: [MetricResult]) -> [MetricResult] {
        var byKey: [MetricKey: MetricResult] = [:]
        for result in reported where byKey[result.key] == nil { byKey[result.key] = result }
        return MetricKey.computed.map { result(for: $0, inputs: byKey) }
    }

    /// One computed metric from its two inputs (`MetricKey.inputs`). A key with no inputs (a reported metric) gives
    /// no value rather than a crash.
    static func result(for key: MetricKey, inputs: [MetricKey: MetricResult]) -> MetricResult {
        let first = key.inputs.first.flatMap { inputs[$0] }
        let second = key.inputs.dropFirst().first.flatMap { inputs[$0] }
        let current = compute(key, first?.current, second?.current)
        let previous = compute(key, first?.previous, second?.previous)

        // A history point only where both inputs have a kept point for that fiscal year.
        var history: [AnnualPoint] = []
        if let first, let second {
            let secondByYear = Dictionary(second.history.map { ($0.fiscalYear, $0) }, uniquingKeysWith: { a, _ in a })
            for point in first.history.sorted(by: { $0.fiscalYear < $1.fiscalYear }) {
                guard let other = secondByYear[point.fiscalYear],
                      let value = compute(key, point.value, other.value).value
                else { continue }
                history.append(AnnualPoint(fiscalYear: point.fiscalYear, periodEnd: point.periodEnd, value: value))
            }
        }

        return MetricResult(
            key: key, current: current.value, previous: previous.value, missing: current.reason,
            previousMissing: current.value == nil ? nil : previous.reason,
            isComputed: true, isBasicEPS: false, includesRestrictedCash: false, source: nil,
            history: history,
            historyBroken: (first?.historyBroken ?? false) || (second?.historyBroken ?? false))
    }

    /// The formula of `key` on its two inputs, in `MetricKey.inputs` order.
    /// - Debt to equity with equity of zero or below gives `divisorZero` at exactly zero and `negativeEquity` below it,
    ///   even when total debt is missing (Amendment 1).
    /// - A missing (or non-finite) input gives `inputMissing` with every such input, in formula order.
    /// - A zero divisor gives `divisorZero`; debt to equity with equity below zero gives `negativeEquity`.
    /// - A result that is not finite (an overflow) gives `divisorZero` for a ratio and `inputMissing` for free cash
    ///   flow.
    static func compute(_ key: MetricKey, _ first: Double?, _ second: Double?) -> Outcome {
        if key == .debtToEquity, let equity = second.flatMap(MetricValue.finite), equity <= 0 {
            return .missing(equity == 0 ? .divisorZero(key.inputs[1]) : .negativeEquity)
        }
        let missing = zip(key.inputs, [first, second]).compactMap { input, value in
            value.flatMap(MetricValue.finite) == nil ? input : nil
        }
        guard missing.isEmpty, let a = first, let b = second else { return .missing(.inputMissing(missing)) }

        let raw: Double
        switch key {
        case .freeCashFlow:
            raw = a - b
        case .operatingMargin, .netMargin:
            guard b != 0 else { return .missing(.divisorZero(key.inputs[1])) }
            raw = a / b * 100
        case .debtToEquity:
            guard b != 0 else { return .missing(.divisorZero(key.inputs[1])) }
            guard b > 0 else { return .missing(.negativeEquity) }
            raw = a / b
        case .currentRatio, .interestCoverage:
            guard b != 0 else { return .missing(.divisorZero(key.inputs[1])) }
            raw = a / b
        default:
            return .missing(.inputMissing(key.inputs))
        }

        guard let value = MetricValue.finite(raw) else {
            return .missing(key == .freeCashFlow ? .inputMissing(key.inputs) : .divisorZero(key.inputs[1]))
        }
        return .value(value)
    }
}
