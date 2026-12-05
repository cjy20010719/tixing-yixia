import Foundation

/// For an overnight interval, the weekdays belong to the day the window opens.
struct ReminderSchedule {
    let item: Reminder
    let calendar: Calendar

    init(_ item: Reminder, calendar: Calendar = .autoupdatingCurrent) {
        self.item = item
        self.calendar = calendar
    }

    private var restricted: Bool {
        item.weekdays != nil || (item.startMinute != nil && item.endMinute != nil)
    }

    private var period: TimeInterval { TimeInterval(max(1, item.intervalSeconds)) }

    private func allowsDay(_ date: Date) -> Bool {
        item.weekdays?.contains(calendar.component(.weekday, from: date)) ?? true
    }

    private func wallTime(_ minute: Int, on day: Date) -> Date {
        calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day,
                      matchingPolicy: .nextTimePreservingSmallerComponents,
                      repeatedTimePolicy: .first) ?? day
    }

    private func windowStarting(on day: Date) -> DateInterval? {
        guard allowsDay(day), let tomorrow = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
        guard let start = item.startMinute, let end = item.endMinute, start != end,
              (0..<1440).contains(start), (0..<1440).contains(end) else {
            return DateInterval(start: day, end: tomorrow)
        }
        let opens = wallTime(start, on: day)
        let closes = wallTime(end, on: start < end ? day : tomorrow)
        guard closes > opens else { return nil }
        return DateInterval(start: opens, end: closes)
    }

    private func containingWindow(_ instant: Date) -> DateInterval? {
        let today = calendar.startOfDay(for: instant)
        // Check yesterday as well for the tail of an overnight window.
        for offset in [0, -1] {
            if let day = calendar.date(byAdding: .day, value: offset, to: today),
               let window = windowStarting(on: day), instant >= window.start, instant < window.end {
                return window
            }
        }
        return nil
    }

    func allowedIntervalDate(atOrAfter instant: Date) -> Date {
        guard restricted, containingWindow(instant) == nil else { return instant }
        let today = calendar.startOfDay(for: instant)
        for offset in 0...7 {
            if let day = calendar.date(byAdding: .day, value: offset, to: today),
               let window = windowStarting(on: day), window.start >= instant {
                return window.start
            }
        }
        return .distantFuture
    }

    func nextDaily(after instant: Date) -> Date {
        let time = calendar.dateComponents([.hour, .minute], from: item.scheduledAt)
        let minute = (time.hour ?? 0) * 60 + (time.minute ?? 0)
        let today = calendar.startOfDay(for: instant)
        for offset in 0...7 {
            if let day = calendar.date(byAdding: .day, value: offset, to: today), allowsDay(day) {
                let candidate = wallTime(minute, on: day)
                if candidate > instant { return candidate }
            }
        }
        return .distantFuture
    }

    func first(after instant: Date) -> Date {
        switch item.cadence {
        case .once: return item.scheduledAt
        case .daily: return nextDaily(after: instant)
        case .interval: return allowedIntervalDate(atOrAfter: instant.addingTimeInterval(period))
        }
    }

    func snoozed(until date: Date) -> Date {
        switch item.cadence {
        case .once: return date
        case .daily: return allowsDay(date) ? date : nextDaily(after: date)
        case .interval: return allowedIntervalDate(atOrAfter: date)
        }
    }

    /// Advance an overdue recurring schedule arithmetically within each active window.
    /// The optional delivery is at most one occurrence, from the current active window.
    func catchUp(from due: Date, through instant: Date) -> (next: Date, deliver: Bool) {
        guard due <= instant else { return (due, false) }
        if item.cadence == .daily {
            let local = calendar.dateComponents([.hour, .minute], from: item.scheduledAt)
            let today = calendar.startOfDay(for: instant)
            let todayDue = wallTime((local.hour ?? 0) * 60 + (local.minute ?? 0), on: today)
            let shouldDeliver = allowsDay(instant) && (calendar.isDate(due, inSameDayAs: instant) || todayDue <= instant)
            return (nextDaily(after: instant), shouldDeliver)
        }
        if !restricted {
            let steps = floor(instant.timeIntervalSince(due) / period) + 1
            return (due.addingTimeInterval(steps * period), true)
        }
        var cursor = allowedIntervalDate(atOrAfter: due)
        var lastWindow: DateInterval?
        // Weekly opening hours repeat exactly between time-zone transitions. Skip whole
        // repetitions when recovering after a long absence.
        let week: TimeInterval = 7 * 86_400
        let maySkipWeeks = instant.timeIntervalSince(cursor) > 3 * week
        var seen = [TimeInterval: Date]()
        let zone = calendar.timeZone
        var transition = maySkipWeeks ? zone.nextDaylightSavingTimeTransition(after: cursor) : nil
        while cursor <= instant, let window = containingWindow(cursor) {
            if maySkipWeeks {
                if let boundary = transition, cursor >= boundary {
                    seen.removeAll(keepingCapacity: true)
                    transition = zone.nextDaylightSavingTimeTransition(after: cursor)
                }
                let phase = cursor.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: week)
                if let previous = seen[phase], cursor > previous {
                    let cycle = cursor.timeIntervalSince(previous)
                    let limit = min(instant.timeIntervalSinceReferenceDate,
                                    transition?.timeIntervalSinceReferenceDate.nextDown ?? .infinity)
                    let repetitions = floor((limit - cursor.timeIntervalSinceReferenceDate) / cycle)
                    if repetitions >= 1 {
                        cursor = cursor.addingTimeInterval(repetitions * cycle)
                        continue
                    }
                } else {
                    seen[phase] = cursor
                }
            }
            lastWindow = window
            let steps: Double
            if instant < window.end {
                steps = floor(instant.timeIntervalSince(cursor) / period) + 1
            } else {
                steps = ceil(window.end.timeIntervalSince(cursor) / period)
            }
            cursor = allowedIntervalDate(atOrAfter: cursor.addingTimeInterval(max(1, steps) * period))
        }
        let deliver = lastWindow.map { $0.start <= instant && instant < $0.end } ?? false
        return (cursor, deliver)
    }
}
