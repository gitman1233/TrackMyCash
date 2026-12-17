import Foundation

/// Работа с деньгами: суммы хранятся как Int64 в сотых долях (копейки/тиыны).
enum Money {
    static let scale: Int64 = 100

    /// "15000", "15 000", "149,9", "149.95" → минимальные единицы. Неверный ввод → nil.
    static func parse(_ text: String) -> Int64? {
        var s = text.filter { !$0.isWhitespace }
        s = s.replacingOccurrences(of: ",", with: ".")
        guard !s.isEmpty else { return nil }
        var negative = false
        if s.hasPrefix("-") || s.hasPrefix("−") {
            negative = true
            s.removeFirst()
        }
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 1 || parts.count == 2 else { return nil }
        let intPart = parts[0]
        let fracPart = parts.count == 2 ? parts[1] : Substring("")
        guard !(intPart.isEmpty && fracPart.isEmpty) else { return nil }
        guard intPart.count <= 13, fracPart.count <= 2 else { return nil }
        guard intPart.allSatisfy({ $0.isASCII && $0.isNumber }),
              fracPart.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        let major = Int64(intPart) ?? 0
        var minor: Int64 = 0
        if fracPart.count == 1 {
            minor = (Int64(fracPart) ?? 0) * 10
        } else if fracPart.count == 2 {
            minor = Int64(fracPart) ?? 0
        }
        let value = major * scale + minor
        return negative ? -value : value
    }

    /// 1_500_000 → "15 000 ₸", 14_990 → "149,90 ₸".
    static func format(_ minor: Int64, symbol: String) -> String {
        let magnitude = minor.magnitude
        let major = magnitude / UInt64(scale)
        let cents = magnitude % UInt64(scale)
        var result = grouped(major)
        if cents != 0 {
            result += "," + (cents < 10 ? "0\(cents)" : "\(cents)")
        }
        if minor < 0 { result = "−" + result }
        if !symbol.isEmpty { result += "\u{00A0}" + symbol }
        return result
    }

    /// Короткая запись для компактного островка: "45К", "1,2М".
    static func short(_ minor: Int64, symbol: String) -> String {
        let major = Double(minor) / Double(scale)
        let absolute = abs(major)
        let body: String
        if absolute >= 1_000_000 {
            body = oneDecimal(major / 1_000_000) + "М"
        } else if absolute >= 10_000 {
            body = oneDecimal(major / 1_000) + "К"
        } else {
            body = String(Int64(major.rounded()))
        }
        return symbol.isEmpty ? body : body + "\u{00A0}" + symbol
    }

    /// Строка для поля ввода: 1_500_000 → "15000", 14_990 → "149,90".
    static func inputString(_ minor: Int64) -> String {
        let magnitude = minor.magnitude
        var result = String(magnitude / UInt64(scale))
        let cents = magnitude % UInt64(scale)
        if cents != 0 {
            result += "," + (cents < 10 ? "0\(cents)" : "\(cents)")
        }
        return minor < 0 ? "-" + result : result
    }

    static func grouped(_ value: UInt64) -> String {
        let digits = Array(String(value))
        var out = ""
        for (index, character) in digits.enumerated() {
            if index > 0 && (digits.count - index) % 3 == 0 {
                out.append("\u{00A0}")
            }
            out.append(character)
        }
        return out
    }

    // MARK: - Скидки

    /// Цена после скидки в процентах (с округлением до копейки).
    static func applyPercent(_ base: Int64, percent: Double) -> Int64 {
        let p = min(max(percent, 0), 100)
        return Int64((Double(base) * (100 - p) / 100).rounded())
    }

    /// Какой процент скидки получился, если продали за `price` вместо `base`.
    static func percentOff(base: Int64, price: Int64) -> Double {
        guard base > 0 else { return 0 }
        return (1 - Double(price) / Double(base)) * 100
    }

    static func parsePercent(_ text: String) -> Double? {
        let s = text.filter { !$0.isWhitespace }
            .replacingOccurrences(of: ",", with: ".")
            .replacingOccurrences(of: "%", with: "")
        guard let value = Double(s), value >= 0, value <= 100 else { return nil }
        return value
    }

    /// 10 → "10", 12.5 → "12,5".
    static func percentString(_ percent: Double) -> String {
        oneDecimal(percent)
    }

    private static func oneDecimal(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        if rounded == rounded.rounded() {
            return String(Int64(rounded))
        }
        return String(format: "%.1f", rounded).replacingOccurrences(of: ".", with: ",")
    }
}
