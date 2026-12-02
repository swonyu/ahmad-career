import Foundation

/// Saved follow-up days are Gregorian civil dates. A Saudi device whose calendar is
/// Umm al-Qura must not reinterpret those numbers, and same-day jobs share one 9 AM reminder.
@main struct FollowUpReminderCheck {
    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments.count == 2 ? CommandLine.arguments[1] : ".", isDirectory: true)
        let riyadh = TimeZone(identifier: "Asia/Riyadh")!
        try persisted(zone: riyadh)
        try scheduled(zone: riyadh)
        try notificationCopy(root)
        print("PASS follow-up reminders stay on the Gregorian civil day at 9 AM local, with one reminder per day and no count")
    }

    private static func persisted(zone: TimeZone) throws {
        precondition(!PhoneRecordDay.valid("2026-02-30") && PhoneRecordDay.valid("2024-02-29"))
        for day in ["2024-02-29", "2026-06-15", "2026-11-20"] {
            let instant = try require(PhoneRecordDay.date(day, zone: zone), day)
            precondition(PhoneRecordDay.string(instant, zone: zone) == day, "Saved day \(day) changed")
            precondition(PhoneRecordDay.string(instant, zone: TimeZone(secondsFromGMT: 0)!) == day, "UTC shifted \(day)")
            for identifier in [Calendar.Identifier.islamicUmmAlQura, .islamic] {
                var hijri = Calendar(identifier: identifier)
                hijri.timeZone = zone
                let parts = hijri.dateComponents([.year, .month, .day], from: instant)
                let hijriDay = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
                precondition(hijriDay != day, "\(String(describing: identifier)) unexpectedly matches the stored civil day \(day)")
            }
        }
        let sample = try require(PhoneRecordDay.date("2026-11-20", zone: zone), "sample")
        var saudiLocale = Calendar(identifier: .gregorian)
        saudiLocale.locale = Locale(identifier: "ar_SA@calendar=islamic-umalqura")
        saudiLocale.timeZone = zone
        let parts = saudiLocale.dateComponents([.year, .month, .day], from: sample)
        precondition(saudiLocale.identifier == .gregorian && parts.year == 2026 && parts.month == 11 && parts.day == 20,
                     "A Gregorian calendar kept the Umm al-Qura locale's numbering")
    }

    private static func scheduled(zone: TimeZone) throws {
        let now = try require(PhoneRecordDay.calendar(zone: zone).date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 8)), "now")
        let days = ["2026-06-15", "2026-06-15", "bad", "2026-06-16"]
        let plan = FollowUpSchedule.upcoming(days, now: now, zone: zone, limit: 10)
        precondition(plan.map(\.id) == ["career.followup.2026-06-15", "career.followup.2026-06-16"],
                     "Same-day follow-ups must share one reminder date")
        let device = TimeZone.current
        var deviceCalendar = Calendar(identifier: .gregorian)
        deviceCalendar.timeZone = device
        for (offset, item) in plan.enumerated() {
            let time = item.time
            let day = ["2026-06-15", "2026-06-16"][offset]
            let parts = day.split(separator: "-").compactMap { Int($0) }
            precondition(time.calendar?.identifier == .gregorian, "Reminder calendar is not Gregorian")
            precondition(time.year == parts[0] && time.month == parts[1] && time.day == parts[2] && time.hour == 9 && time.minute == 0,
                         "Reminder components are not 9 AM on \(day)")
            precondition(time.timeZone == nil || time.timeZone == .autoupdatingCurrent, "Reminder time zone is fixed")
            precondition(time.calendar?.timeZone == .autoupdatingCurrent, "Reminder does not follow the device time zone")
            let fired = try require(time.calendar?.date(from: time), "fire")
            let localNine = try require(deviceCalendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 9)), "local")
            precondition(fired == localNine, "Reminder does not fire at 9 AM in the device zone")
            if device.identifier != zone.identifier {
                let pinned = try require(PhoneRecordDay.calendar(zone: zone).date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 9)), "pinned")
                precondition(fired != pinned, "Reminder stayed at 9 AM in the zone where it was scheduled")
            }
            var hijri = Calendar(identifier: .islamicUmmAlQura)
            hijri.timeZone = device
            precondition(hijri.dateComponents([.year], from: fired).year != parts[0], "Fire instant was read as a Hijri year")
        }
        precondition(FollowUpSchedule.upcoming(days, now: now, zone: zone, limit: 1).map(\.id) == ["career.followup.2026-06-15"])
        let schedule = FollowUpSchedule(enabled: true, days: days + days, locale: Locale(identifier: "ar_SA"))
        precondition(FollowUpSchedule.obsoleteDelivered(
            ["career.followup.2026-06-15", "career.followup.2026-06-14", "career.search.2026-06-15"],
            schedule: schedule, allowed: true) == ["career.followup.2026-06-14"])
    }

    private static func notificationCopy(_ root: URL) throws {
        let source = try String(contentsOf: root.appendingPathComponent("AhmadCareer/FollowUpReminders.swift"), encoding: .utf8)
        let title = "Job follow-up"
        let body = "Open your saved follow-ups for today."
        precondition(source.contains("content.title = copy(\"\(title)\")"))
        precondition(source.contains("content.body = copy(\"\(body)\")"))
        for language in ["en", "ar"] {
            let file = root.appendingPathComponent("AhmadCareer/\(language).lproj/Localizable.strings")
            let translated = try catalog(file, key: body)
            precondition(translated.range(of: #"\d"#, options: .regularExpression) == nil, "\(language) reminder copy contains a count")
            precondition(!translated.contains("{"), "\(language) reminder copy is a format")
        }
    }

    private static func catalog(_ file: URL, key: String) throws -> String {
        let text = try String(contentsOf: file, encoding: .utf8)
        let marker = "\"\(key)\" = \""
        guard let start = text.range(of: marker) else { throw CheckError("Missing reminder copy in \(file.lastPathComponent)") }
        let rest = text[start.upperBound...]
        guard let end = rest.range(of: "\";") else { throw CheckError("Unterminated reminder copy") }
        return String(rest[..<end.lowerBound])
    }

    private static func require<T>(_ value: T?, _ label: String) throws -> T {
        guard let value else { throw CheckError("Missing \(label)") }
        return value
    }
}

private struct CheckError: LocalizedError {
    let errorDescription: String?
    init(_ description: String) { errorDescription = description }
}
