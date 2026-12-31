import Foundation

/// Русские подписи. Собраны здесь, чтобы их можно было проверить тестами.
public enum Phrases {
    /// 48 МБ, 1,2 ГБ, 640 КБ. Считаем по 1000, как сама iOS.
    public static func size(_ bytes: Int64) -> String {
        let value = Double(max(bytes, 0))
        if value >= 1e9 {
            let gigabytes = value / 1e9
            return gigabytes >= 10 ? "\(Int(gigabytes.rounded())) ГБ" : "\(decimal(gigabytes)) ГБ"
        }
        if value >= 999_500 { return "\(max(1, Int((value / 1e6).rounded()))) МБ" }
        return "\(max(1, Int((value / 1e3).rounded()))) КБ"
    }

    /// «31 из 48 МБ»: единица одна на оба числа.
    public static func progress(_ received: Int64, of total: Int64) -> String {
        let done = Double(min(max(received, 0), total))
        if total >= 1_000_000_000 { return "\(decimal(done / 1e9)) из \(size(total))" }
        if total >= 999_500 { return "\(Int((done / 1e6).rounded(.down))) из \(size(total))" }
        return "\(Int((done / 1e3).rounded(.down))) из \(size(total))"
    }

    private static func decimal(_ value: Double) -> String {
        let tenths = Int((value * 10).rounded())
        return tenths % 10 == 0 ? "\(tenths / 10)" : "\(tenths / 10),\(tenths % 10)"
    }

    public static func plural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        let tens = n % 100, units = n % 10
        if (11...14).contains(tens) { return many }
        return units == 1 ? one : (2...4).contains(units) ? few : many
    }

    /// Подпись под названием последней игры.
    public static func lastPlayed(_ record: PlayRecord?, now: Date = .now, calendar: Calendar = .current) -> String {
        guard let record else { return "Ещё не запускали" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: record.lastPlayed), to: calendar.startOfDay(for: now)).day ?? 0
        let when = switch days {
        case ...0: "Играли сегодня"
        case 1: "Играли вчера"
        case 2...30: "Играли \(days) \(plural(days, "день", "дня", "дней")) назад"
        default: "Давно не играли"
        }
        let minutes = Int(record.seconds / 60)
        if minutes < 1 { return when }
        return minutes < 60 ? "\(when), всего \(minutes) мин" : "\(when), всего \(minutes / 60) ч"
    }
}
