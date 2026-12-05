import AppKit
import Combine
import Foundation

enum ReminderKind: String, CaseIterable, Codable {
    case water, eyes, ticket, takeout, offWork, outing, custom
}

enum Cadence: String, CaseIterable, Codable {
    case interval, once, daily
}

enum DrinkKind: String, CaseIterable, Codable {
    case water, coffee, milk, tea, juice, other
}

// Read only while migrating preferences from versions with timed quiet/focus modes.
private enum LegacyQuietPeriod: Codable {
    case focusUntil(Date), until(Date), untilReturn
}

struct Reminder: Identifiable, Codable {
    var id = UUID()
    var title: String
    var kind: ReminderKind
    var cadence: Cadence
    var intervalSeconds: Int
    var scheduledAt: Date
    var nextFire: Date
    var enabled = true
    var sound = true
    var sticker = "auto"
    var message: String
    var waterML = 250
    var cupSizeML = 250
    var usesCups = false
    var drink = DrinkKind.water
    var weekdays: Set<Int>?
    var startMinute: Int?
    var endMinute: Int?
    var link: String?
    var advanceMinutes: Int?
    var soundName: String?
    var soundVolume: Double?
    var pendingSince: Date?
    var completedAt: Date?
    var advanceSentAt: Date?
    var manualPending: Bool?
    var advanceSuppressed: Bool?

    var effectiveSoundVolume: Double { ChimeTone.volume(for: soundVolume) }

    var advanceDate: Date? {
        guard enabled, kind == .ticket, cadence == .once, advanceSentAt == nil,
              pendingSince == nil, completedAt == nil, advanceSuppressed != true, nextFire == scheduledAt,
              let minutes = advanceMinutes, minutes > 0 else { return nil }
        return scheduledAt.addingTimeInterval(-TimeInterval(minutes) * 60)
    }

    static func draft(_ kind: ReminderKind) -> Reminder {
        draft(kind, at: Date())
    }

    fileprivate static func draft(_ kind: ReminderKind, at now: Date) -> Reminder {
        let title: String
        let message: String
        let cadence: Cadence
        var seconds = 30 * 60
        var dailyTime: DateComponents?
        var weekdays: Set<Int>?
        switch kind {
        case .water:
            title = "喝一杯水"
            message = "给自己倒杯水，慢慢喝几口。"
            cadence = .interval
        case .eyes:
            title = "让眼睛休息一下"
            message = "抬头看看远处，让眼睛歇一会儿。"
            cadence = .interval
            seconds = 20 * 60
        case .ticket:
            title = "演唱会开票"
            message = "开票时间到啦，去看看心仪的场次吧。"
            cadence = .once
            seconds = 60 * 60
        case .takeout:
            title = "点份外卖"
            message = "到点啦，选份喜欢的午餐吧。"
            cadence = .daily
            dailyTime = DateComponents(hour: 11, minute: 30, second: 0)
        case .offWork:
            title = "下班啦"
            message = "把手上的事收个尾，准备下班吧。"
            cadence = .daily
            dailyTime = DateComponents(hour: 18, minute: 0, second: 0)
            weekdays = Set(2...6)
        case .outing:
            title = "该出门啦"
            message = "带好钥匙和手机，准备出发吧。"
            cadence = .once
            seconds = 60 * 60
        case .custom:
            title = "自定义提醒"
            message = "你安排的提醒时间到了。"
            cadence = .interval
        }
        var date = now.addingTimeInterval(TimeInterval(seconds))
        if let dailyTime,
           let time = Calendar.autoupdatingCurrent.nextDate(after: now, matching: dailyTime,
                                                           matchingPolicy: .nextTimePreservingSmallerComponents) {
            date = time
        }
        var item = Reminder(title: title, kind: kind, cadence: cadence, intervalSeconds: seconds,
                        scheduledAt: date, nextFire: date, message: message,
                        weekdays: weekdays,
                        advanceMinutes: kind == .ticket ? 10 : nil, soundName: ChimeTone.softDrop.rawValue)
        if weekdays != nil {
            item.nextFire = ReminderSchedule(item).nextDaily(after: now)
            item.scheduledAt = item.nextFire
        }
        return item
    }
}

struct WaterEntry: Identifiable, Codable {
    var id = UUID()
    var date: Date
    var milliliters: Int
    var drink: DrinkKind = .water
    var cupSizeML: Int? = nil
}

private struct ReminderSnapshot: Codable {
    var reminders: [Reminder]
    var accentHex: String
    var waterEntries: [WaterEntry]
    var completedToday: Int
    var day: Date
    var timeZoneID: String
    var remindersEnabled: Bool?
    var defaultSoundName: String?
    var quietUntil: Date?
    var quietPeriod: LegacyQuietPeriod?
}

/// All mutations and banner callbacks run on the main run loop.
final class ReminderStore: ObservableObject {
    @Published private(set) var reminders: [Reminder]
    @Published var accentHex: String {
        didSet { persist() }
    }
    @Published var now: Date
    @Published private(set) var completedToday: Int
    @Published private(set) var waterTodayML: Int
    @Published private(set) var waterEntries: [WaterEntry]
    @Published private(set) var remindersEnabled: Bool

    var onFire: ((Reminder) -> Void)?
    var onAdvance: ((Reminder) -> Void)?
    var onInvalidate: ((UUID) -> Void)?

    private let defaults: UserDefaults
    private let clock: () -> Date
    private let storageKey = "mellow.reminders.v1"
    private var day: Date
    private var timeZoneID: String
    private var awaitingResponse = Set<UUID>()
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?

    init(defaults: UserDefaults = .standard, clock: @escaping () -> Date = Date.init,
         startTimer: Bool = true) {
        self.defaults = defaults
        self.clock = clock
        let instant = clock()
        now = instant
        let snapshot = defaults.data(forKey: storageKey).flatMap {
            try? JSONDecoder().decode(ReminderSnapshot.self, from: $0)
        }
        var migrationCutoff: Date?
        if let snapshot {
            reminders = snapshot.reminders
            accentHex = snapshot.accentHex
            waterEntries = snapshot.waterEntries
            completedToday = snapshot.completedToday
            day = snapshot.day
            timeZoneID = snapshot.timeZoneID
            if let enabled = snapshot.remindersEnabled {
                remindersEnabled = enabled
            } else {
                let legacy = snapshot.quietPeriod ?? snapshot.quietUntil.map(LegacyQuietPeriod.until)
                switch legacy {
                case .untilReturn:
                    remindersEnabled = false
                    migrationCutoff = instant
                case .until(let end), .focusUntil(let end):
                    remindersEnabled = true
                    migrationCutoff = min(end, instant)
                case nil:
                    remindersEnabled = true
                }
            }
        } else {
            var water = Reminder.draft(.water, at: instant)
            water.nextFire = instant.addingTimeInterval(15 * 60)
            reminders = [water, Reminder.draft(.eyes, at: instant)]
            accentHex = "#83B5E5"
            waterEntries = []
            completedToday = 0
            day = instant
            timeZoneID = TimeZone.current.identifier
            remindersEnabled = true
        }
        waterTodayML = 0
        if let snapshot {
            for index in reminders.indices {
                let name = reminders[index].soundName
                let currentTone = ChimeTone(storedName: name)
                guard currentTone.rawValue != name else { continue }
                // After softDrop became the default, a nil tone meant an explicit system Pop at 40%.
                let usedSystemPop = name == "original" || (name == nil && snapshot.defaultSoundName != nil)
                if usedSystemPop && reminders[index].soundVolume == nil {
                    reminders[index].soundVolume = 0.4
                }
                reminders[index].soundName = currentTone.rawValue
            }
        }
        refreshWaterTotal(at: instant)
        _ = reconcileCalendar(at: instant)
        if let migrationCutoff { _ = skipNotifications(through: migrationCutoff) }
        persist()

        if startTimer {
            let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.checkDue() }
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
            ) { [weak self] _ in self?.checkDue() }
        }
    }

    deinit {
        timer?.invalidate()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
    }

    func save(_ item: Reminder) {
        let instant = clock()
        var updated = item
        updated.soundName = ChimeTone(storedName: item.soundName).rawValue
        if updated.soundVolume != nil { updated.soundVolume = item.effectiveSoundVolume }
        updated.intervalSeconds = max(1, item.intervalSeconds)
        updated.waterML = max(1, item.waterML)
        updated.cupSizeML = max(1, item.cupSizeML)
        if updated.cadence == .once { updated.weekdays = nil }
        if updated.cadence != .interval { updated.startMinute = nil; updated.endMinute = nil }
        if updated.kind != .ticket || updated.cadence != .once { updated.advanceMinutes = nil }
        if let index = reminders.firstIndex(where: { $0.id == item.id }) {
            let previous = reminders[index]
            let changedSchedule = previous.cadence != updated.cadence
                || (updated.cadence == .interval && previous.intervalSeconds != updated.intervalSeconds)
                || (updated.cadence != .interval && previous.scheduledAt != updated.scheduledAt)
                || previous.weekdays != updated.weekdays
                || previous.startMinute != updated.startMinute || previous.endMinute != updated.endMinute
            if changedSchedule || previous.enabled != updated.enabled || previous.kind != updated.kind {
                updated.pendingSince = nil
                updated.completedAt = nil
                let sameOneShot = !changedSchedule && previous.kind == updated.kind && updated.cadence == .once
                let sameAdvance = sameOneShot && previous.advanceMinutes == updated.advanceMinutes
                updated.advanceSentAt = sameAdvance ? previous.advanceSentAt : nil
                updated.advanceSuppressed = sameAdvance ? previous.advanceSuppressed : nil
                updated.manualPending = sameOneShot ? previous.manualPending : nil
                updated.nextFire = sameOneShot ? previous.nextFire : ReminderSchedule(updated).first(after: instant)
                awaitingResponse.remove(item.id)
                onInvalidate?(item.id)
            } else {
                // An editor can remain open while the scheduler or a banner changes state.
                updated.nextFire = previous.nextFire
                updated.pendingSince = previous.pendingSince
                updated.completedAt = previous.completedAt
                updated.advanceSentAt = previous.advanceSentAt
                updated.advanceSuppressed = previous.advanceSuppressed
                updated.manualPending = previous.manualPending
                if previous.advanceMinutes != updated.advanceMinutes {
                    updated.advanceSentAt = nil
                    updated.advanceSuppressed = nil
                    if previous.pendingSince == nil { onInvalidate?(item.id) }
                }
            }
            reminders[index] = updated
        } else {
            updated.nextFire = ReminderSchedule(updated).first(after: instant)
            updated.pendingSince = nil
            updated.completedAt = nil
            updated.manualPending = nil
            updated.advanceSuppressed = nil
            updated.advanceSentAt = nil
            reminders.append(updated)
        }
        persist()
    }

    func remove(_ id: UUID) {
        reminders.removeAll { $0.id == id }
        awaitingResponse.remove(id)
        onInvalidate?(id)
        persist()
    }

    func toggle(_ id: UUID) {
        guard let index = reminders.firstIndex(where: { $0.id == id }) else { return }
        var item = reminders[index]
        item.enabled.toggle()
        item.pendingSince = nil
        item.completedAt = nil
        if item.enabled && item.cadence != .once {
            item.nextFire = ReminderSchedule(item).first(after: clock())
        }
        reminders[index] = item
        awaitingResponse.remove(id)
        onInvalidate?(id)
        persist()
    }

    func complete(_ id: UUID, waterML: Int? = nil, drink: DrinkKind? = nil, cupSizeML: Int? = nil) {
        guard let index = reminders.firstIndex(where: { $0.id == id }) else { return }
        var item = reminders[index]
        let wasShown = awaitingResponse.remove(id) != nil
        guard wasShown || item.pendingSince != nil else { return }
        let instant = clock()
        _ = reconcileCalendar(at: instant)
        completedToday += 1
        if item.cadence == .once {
            item.pendingSince = nil
            item.enabled = false
            item.completedAt = instant
            reminders[index] = item
        }
        if item.kind == .water {
            let amount = waterML ?? item.waterML
            if amount > 0 {
                appendWater(amount, drink: drink ?? item.drink, cupSizeML: cupSizeML, at: instant)
            }
        }
        persist()
        onInvalidate?(id)
    }

    func snooze(_ id: UUID) {
        guard let index = reminders.firstIndex(where: { $0.id == id }) else { return }
        var item = reminders[index]
        let wasShown = awaitingResponse.remove(id) != nil
        guard wasShown || item.pendingSince != nil else { return }
        item.enabled = true
        item.pendingSince = nil
        item.manualPending = nil
        item.nextFire = ReminderSchedule(item).snoozed(until: clock().addingTimeInterval(5 * 60))
        reminders[index] = item
        persist()
        onInvalidate?(id)
    }

    func logWater(_ milliliters: Int, drink: DrinkKind = .water, cupSizeML: Int? = nil, at date: Date? = nil) {
        let instant = clock()
        let consumedAt = date ?? instant
        guard milliliters > 0, consumedAt <= instant else { return }
        _ = reconcileCalendar(at: instant)
        appendWater(milliliters, drink: drink, cupSizeML: cupSizeML, at: consumedAt)
        persist()
    }

    @discardableResult
    func updateWaterEntry(_ id: UUID, milliliters: Int, drink: DrinkKind, cupSizeML: Int?, at date: Date) -> Bool {
        let instant = clock()
        guard milliliters > 0, date <= instant,
              let index = waterEntries.firstIndex(where: { $0.id == id }) else { return false }
        _ = reconcileCalendar(at: instant)
        waterEntries[index] = WaterEntry(id: id, date: date, milliliters: milliliters, drink: drink, cupSizeML: cupSizeML)
        waterEntries.sort { $0.date > $1.date }
        refreshWaterTotal(at: instant)
        persist()
        return true
    }

    func removeWaterEntry(_ id: UUID) {
        waterEntries.removeAll { $0.id == id }
        let instant = clock()
        _ = reconcileCalendar(at: instant)
        refreshWaterTotal(at: instant)
        persist()
    }

    private func appendWater(_ amount: Int, drink: DrinkKind, cupSizeML: Int?, at date: Date) {
        let index = waterEntries.firstIndex { $0.date <= date } ?? waterEntries.endIndex
        waterEntries.insert(WaterEntry(date: date, milliliters: amount, drink: drink, cupSizeML: cupSizeML), at: index)
        refreshWaterTotal(at: clock())
    }

    private func refreshWaterTotal(at instant: Date) {
        let calendar = Calendar.autoupdatingCurrent
        waterTodayML = waterEntries.lazy.filter { calendar.isDate($0.date, inSameDayAs: instant) }
            .reduce(0) { total, entry in
                let sum = total.addingReportingOverflow(entry.milliliters)
                return sum.overflow ? Int.max : sum.partialValue
            }
    }

    func setRemindersEnabled(_ enabled: Bool) {
        guard remindersEnabled != enabled else { return }
        let instant = clock()
        now = instant
        _ = reconcileCalendar(at: instant)
        // Also drain elapsed occurrences if the Mac slept through the entire disabled period.
        _ = skipNotifications(through: instant)
        if !enabled { awaitingResponse.removeAll() }
        remindersEnabled = enabled
        persist()
    }

    func upcomingTime(for item: Reminder) -> Date? {
        guard remindersEnabled, item.enabled, item.pendingSince == nil else { return nil }
        if let advance = item.advanceDate, item.nextFire > now { return advance }
        return item.nextFire
    }

    private var upcoming: (item: Reminder, date: Date)? {
        reminders.compactMap { item in
            upcomingTime(for: item).map { (item: item, date: $0) }
        }.min { $0.date < $1.date }
    }

    var upcomingReminder: Reminder? { upcoming?.item }
    var upcomingDate: Date? { upcoming?.date }

    /// Advance the schedule without replaying these occurrences on re-enable or relaunch.
    /// A missed one-shot stays available for explicit completion or snooze from the list.
    private func skipNotifications(through cutoff: Date) -> Bool {
        var changed = false
        for index in reminders.indices {
            var item = reminders[index]
            guard item.enabled else { continue }
            if item.cadence == .once {
                if item.nextFire <= cutoff {
                    guard item.pendingSince == nil || item.manualPending != true else { continue }
                    item.pendingSince = item.pendingSince ?? item.nextFire
                    item.manualPending = true
                } else if let advance = item.advanceDate, advance <= cutoff {
                    item.advanceSuppressed = true
                } else {
                    continue
                }
            } else {
                guard item.nextFire <= cutoff else { continue }
                item.nextFire = ReminderSchedule(item).catchUp(from: item.nextFire, through: cutoff).next
            }
            reminders[index] = item
            changed = true
        }
        return changed
    }

    func checkDue() {
        let instant = clock()
        now = instant
        var changed = reconcileCalendar(at: instant)
        guard remindersEnabled else {
            if skipNotifications(through: instant) || changed { persist() }
            return
        }
        var due: [Reminder] = []
        var advance: [Reminder] = []
        for index in reminders.indices {
            var item = reminders[index]
            guard item.enabled else { continue }
            if item.cadence == .once {
                if item.pendingSince == nil && item.nextFire <= instant {
                    item.pendingSince = item.nextFire
                    reminders[index] = item
                    changed = true
                }
                if item.pendingSince != nil {
                    if item.manualPending != true && onFire != nil && awaitingResponse.insert(item.id).inserted {
                        due.append(item)
                    }
                } else if let when = item.advanceDate, when <= instant, onAdvance != nil {
                    item.advanceSentAt = instant
                    reminders[index] = item
                    changed = true
                    advance.append(item)
                }
                continue
            }
            guard item.nextFire <= instant else { continue }
            let result = ReminderSchedule(item).catchUp(from: item.nextFire, through: instant)
            if result.deliver {
                guard onFire != nil else { continue }
                due.append(item)
                awaitingResponse.insert(item.id)
            }
            item.nextFire = result.next
            reminders[index] = item
            changed = true
        }
        if changed { persist() }
        for item in advance where remindersEnabled { onAdvance?(item) }
        for item in due where remindersEnabled { onFire?(item) }
    }

    /// Preserve daily wall-clock times when the Mac changes time zone.
    private func reconcileCalendar(at instant: Date) -> Bool {
        var changed = false
        let calendar = Calendar.autoupdatingCurrent
        let currentZoneID = calendar.timeZone.identifier
        if timeZoneID != currentZoneID {
            var previousCalendar = calendar
            if let previousZone = TimeZone(identifier: timeZoneID) {
                previousCalendar.timeZone = previousZone
                for index in reminders.indices where reminders[index].cadence == .interval {
                    var item = reminders[index]
                    item.nextFire = ReminderSchedule(item).allowedIntervalDate(atOrAfter: item.nextFire)
                    reminders[index] = item
                }
                for index in reminders.indices where reminders[index].cadence == .daily {
                    var item = reminders[index]
                    let previousTime = previousCalendar.dateComponents([.hour, .minute], from: item.scheduledAt)
                    if let next = calendar.nextDate(after: instant, matching: previousTime,
                                                   matchingPolicy: .nextTimePreservingSmallerComponents) {
                        item.scheduledAt = next
                        item.nextFire = ReminderSchedule(item).nextDaily(after: instant)
                        reminders[index] = item
                    }
                }
            }
            timeZoneID = currentZoneID
            refreshWaterTotal(at: instant)
            changed = true
        }
        if !calendar.isDate(day, inSameDayAs: instant) {
            day = instant
            completedToday = 0
            refreshWaterTotal(at: instant)
            changed = true
        }
        return changed
    }

    private func persist() {
        let snapshot = ReminderSnapshot(reminders: reminders, accentHex: accentHex,
                                        waterEntries: waterEntries, completedToday: completedToday,
                                        day: day, timeZoneID: timeZoneID, remindersEnabled: remindersEnabled,
                                        defaultSoundName: ChimeTone.softDrop.rawValue)
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: storageKey)
        }
    }
}
