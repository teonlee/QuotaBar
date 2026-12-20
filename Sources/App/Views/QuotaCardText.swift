import Foundation
import Domain

/// The words on a quota card. An outlined theme (Pop) prints them its own
/// way: a short "left"/"used" beside the number, and the reset line's time
/// picked out in bold.
enum QuotaCardText {
    /// The word beside a quota's percentage.
    static func caption(mode: UsageDisplayMode, isOutlined: Bool) -> String {
        guard isOutlined else { return mode.displayLabel }
        return mode == .used ? "used" : "left"
    }

    /// The big number an outlined theme prints on a quota card, and the
    /// short words beside it. A balance and a capped spend print the same
    /// way a percentage does, so every headline reads as one font (#499).
    struct Headline: Equatable {
        let number: String
        let caption: String
    }

    static func headline(for quota: UsageQuota, mode: UsageDisplayMode) -> Headline {
        if let used = quota.formattedDollarUsed, let cap = quota.formattedDollarCap {
            return Headline(number: used, caption: "of \(cap)")
        }
        if let balance = quota.formattedDollarRemaining {
            return Headline(number: balance, caption: "left")
        }
        return Headline(
            number: "\(Int(quota.displayPercent(mode: mode)))%",
            caption: caption(mode: mode, isOutlined: true)
        )
    }

    /// The label over a budget card's amount: extra usage is billed by the
    /// month, an API cost is just what was spent.
    static func spentLabel(for kind: CostUsage.Kind) -> String {
        switch kind {
        case .extraUsage: "SPENT THIS MONTH"
        case .apiCost: "SPENT"
        }
    }

    /// The forecast line under a quota's *Resets in…*: *Runs out in 38m —
    /// 34m before it resets*, or *Lasts until it resets*. `nil` — no line —
    /// when the quota has no forecast (CANONICAL_MODEL §5).
    static func forecastLine(for quota: UsageQuota, at now: Date = Date()) -> String? {
        switch quota.forecast(at: now) {
        case nil: nil
        case .lastsUntilReset: "Lasts until it resets"
        case .runsOut(let runsOutIn, let beforeReset):
            "Runs out in \(duration(runsOutIn)) — \(duration(beforeReset)) before it resets"
        }
    }

    /// The tooltip every forecast line carries: it is the window's average,
    /// not a promise about the next burst.
    static let forecastQualifier = "at this pace"

    /// fork: the forecast as one verdict, its time on the same clock as the
    /// reset line: "Lasts until reset", "Runs out ~Wed 02:00, 1d 15h early".
    struct Verdict: Equatable {
        let text: String
        let runsOut: Bool
    }

    static func verdict(for quota: UsageQuota, at now: Date = Date(), calendar: Calendar = .current,
                        locale: Locale = .current) -> Verdict? {
        switch quota.forecast(at: now) {
        case nil: return nil
        case .lastsUntilReset: return Verdict(text: "Lasts until reset", runsOut: false)
        case .runsOut(let runsOutIn, let beforeReset):
            let empty = now.addingTimeInterval(runsOutIn / .seconds(1))
            return Verdict(text: "Runs out ~\(resetDay(empty, now: now, calendar: calendar, locale: locale)), \(duration(beforeReset)) early",
                           runsOut: true)
        }
    }

    /// fork: a countdown without seconds, for the reset line and the accounts
    /// table: "2d 9h", "5h 10m", "45m", "<1m".
    static func countdown(_ seconds: TimeInterval) -> String {
        seconds < 60 ? "<1m" : duration(.seconds(seconds))
    }

    /// fork: when a reset lands, on the clock: "18:00" today, "tomorrow 09:00",
    /// "Thu 18:00" within the week, "3 Jan 18:00" further out.
    static func resetDay(_ date: Date, now: Date = Date(), calendar: Calendar = .current,
                         locale: Locale = .current) -> String {
        func format(_ template: String) -> String {
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.setLocalizedDateFormatFromTemplate(template)
            return formatter.string(from: date)
        }
        let clock = format("jmm")
        if calendar.isDate(date, inSameDayAs: now) { return clock }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return "tomorrow \(clock)"
        }
        let startOfToday = calendar.startOfDay(for: now)
        if let days = calendar.dateComponents([.day], from: startOfToday, to: calendar.startOfDay(for: date)).day,
           days < 7 {
            return "\(format("EEE")) \(clock)"
        }
        return "\(format("dMMM")) \(clock)"
    }

    /// A compact duration: *42s*, *38m*, *3h*, *1h 12m*, *2d 5h*.
    static func duration(_ duration: Duration) -> String {
        let total = max(0, Int((duration / .seconds(1)).rounded()))
        if total < 60 { return "\(total)s" }

        let minutes = total / 60
        if minutes < 60 { return "\(minutes)m" }

        let hours = minutes / 60
        if hours < 24 {
            let remainder = minutes % 60
            return remainder == 0 ? "\(hours)h" : "\(hours)h \(remainder)m"
        }

        let days = hours / 24
        let remainder = hours % 24
        return remainder == 0 ? "\(days)d" : "\(days)d \(remainder)h"
    }

    /// A budget's status as a phrase under its amount ("On track"), not a badge.
    static func budgetPhrase(_ status: BudgetStatus) -> String {
        let words = status.badgeText.lowercased()
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    /// A reset line split into its lead ("Resets in") and its time
    /// ("2h 4m"), which an outlined theme sets in bold.
    struct ResetLine: Equatable {
        let lead: String
        let time: String?

        init(_ text: String) {
            for lead in ["Resets in ", "Resets "] where text.hasPrefix(lead) {
                self.lead = String(lead.dropLast())
                self.time = String(text.dropFirst(lead.count))
                return
            }
            self.lead = text
            self.time = nil
        }

        /// The time alone, for a card too narrow for its lead.
        init(time: String) {
            self.lead = ""
            self.time = time
        }
    }
}

/// The words a quota line prints — the ring card's rows under the ring and
/// the *Bars* page's lines, which used to keep a copy each.
enum QuotaLineText {
    /// The quota's word: its compact title, or its type's name — with the
    /// login's name first when several logins need telling apart.
    static func title(_ quota: UsageQuota, login: String? = nil, shown: (String) -> String = { $0 }) -> String {
        let name = QuotaLabel(quota).name
        return login.map { "\(shown($0)) · \(name)" } ?? name
    }

    /// A percentage in the person's display mode; a balance as its amount.
    static func value(_ quota: UsageQuota, mode: UsageDisplayMode) -> String {
        if quota.isBalance, let dollars = quota.formattedDollarRemaining { return dollars }
        return "\(Int(quota.displayPercent(mode: mode)))%"
    }
}
