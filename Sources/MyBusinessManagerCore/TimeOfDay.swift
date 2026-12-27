// A time of day: read however it was written, shown one way. The minutes keep "10:05 AM" in their files (the web
// version's way) and a calendar event keeps "14:30"; both are chosen with the same clock and shown the same.
import Foundation

/// A time of day as it is kept in the files: "10:05 AM".
public enum TimeOfDay {
    /// Reads a time. The app writes "10:05 AM"; a file written by hand or by another program may say
    /// "10:05AM", "10:05 a.m.", "10 AM" or, with no AM or PM, "14:30" (a 24-hour clock). Anything else is not
    /// a time the app knows, and is then left exactly as it is until the person chooses another.
    public static func parts(_ time: String) -> (hour: Int, minute: Int, pm: Bool)? {
        var rest = time.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().replacingOccurrences(of: ".", with: "")
        var half: Bool?
        for (mark, pm) in [("AM", false), ("PM", true)] where rest.hasSuffix(mark) {
            half = pm
            rest = String(rest.dropLast(2)).trimmingCharacters(in: .whitespaces)
        }
        let pieces = rest.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard (1...2).contains(pieces.count), pieces.allSatisfy({ !$0.isEmpty && $0.count <= 2 && $0.allSatisfy { $0.isASCII && $0.isNumber } }),
              let h = Int(pieces[0]) else { return nil }
        let m = pieces.count == 2 ? (Int(pieces[1]) ?? -1) : 0
        guard (0...59).contains(m) else { return nil }
        if let half {
            guard (1...12).contains(h) else { return nil }
            return (h, m, half)
        }
        // no AM or PM: only a full 24-hour time ("14:30", "09:05"); a bare "10" could be either half of the day
        guard pieces.count == 2, (0...23).contains(h) else { return nil }
        return (h % 12 == 0 ? 12 : h % 12, m, h >= 12)
    }
    public static func text(hour: Int, minute: Int, pm: Bool) -> String { String(format: "%d:%02d %@", hour, minute, pm ? "PM" : "AM") }

    /// The time on the clock now.
    public static func now(_ date: Date = Clock.now()) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        let h24 = c.hour ?? 0
        return text(hour: h24 % 12 == 0 ? 12 : h24 % 12, minute: c.minute ?? 0, pm: h24 >= 12)
    }

    /// A few minutes earlier or later, going round midnight and noon as a clock does.
    public static func moved(_ time: String, by minutes: Int) -> String {
        guard let p = parts(time) else { return time }
        var total = ((p.hour % 12) + (p.pm ? 12 : 0)) * 60 + p.minute + minutes
        total = ((total % 1440) + 1440) % 1440
        let h24 = total / 60
        return text(hour: h24 % 12 == 0 ? 12 : h24 % 12, minute: total % 60, pm: h24 >= 12)
    }

    /// The same time as an event keeps it: "14:30", on a 24-hour clock. Nothing for what is not a time.
    public static func clock24(_ time: String) -> String? {
        guard let p = parts(time) else { return nil }
        return String(format: "%02d:%02d", (p.hour % 12) + (p.pm ? 12 : 0), p.minute)
    }

    /// A time as the app shows it everywhere ("2:30 PM"), however the file has it; what can't be read is shown as it is.
    public static func shown(_ time: String) -> String {
        parts(time).map { text(hour: $0.hour, minute: $0.minute, pm: $0.pm) } ?? time
    }
}
