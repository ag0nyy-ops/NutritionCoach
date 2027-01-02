import Foundation

/// Barcode arithmetic shared by scanning and the food index (the same rules as tools/fooddb/fooddb/gtin.py, which builds the database).
public enum GTIN {
    /// Only the digits of a scanned or typed code.
    public static func digits(_ code: String) -> String { String(code.filter(\.isASCII).filter(\.isNumber)) }

    /// The GS1 check digit for the digits before it (weights 3 and 1 from the right).
    public static func checkDigit(_ body: String) -> Int? {
        let d = body.compactMap(\.wholeNumberValue)
        guard d.count == body.count, !d.isEmpty else { return nil }
        let sum = d.reversed().enumerated().reduce(0) { $0 + $1.element * ($1.offset % 2 == 0 ? 3 : 1) }
        return (10 - sum % 10) % 10
    }

    /// An 8, 12, 13 or 14 digit code whose last digit checks out.
    public static func isValid(_ code: String) -> Bool {
        let c = digits(code)
        guard [8, 12, 13, 14].contains(c.count), let last = c.last?.wholeNumberValue else { return false }
        return checkDigit(String(c.dropLast())) == last
    }

    /// The UPC-A a zero-suppressed UPC-E stands for ("04252614" → "042100005264"), or nil when the code isn't a valid UPC-E.
    public static func upcEToUPCA(_ code: String) -> String? {
        let c = Array(digits(code))
        guard c.count == 8, c[0] == "0" || c[0] == "1" else { return nil }
        let m = String(c[1...6]), m0 = Array(m), last = m0[5]
        let mfr: String
        switch last {
        case "0", "1", "2": mfr = String(m0[0...1]) + String(last) + "0000" + String(m0[2...4])
        case "3": mfr = String(m0[0...2]) + "00000" + String(m0[3...4])
        case "4": mfr = String(m0[0...3]) + "00000" + String(m0[4])
        default: mfr = String(m0[0...4]) + "0000" + String(last)
        }
        let body = String(c[0]) + mfr
        guard let check = checkDigit(body), String(check) == String(c[7]) else { return nil }
        return body + String(check)
    }

    /// The codes to look a scan up by, leading zeros dropped: the code itself, then the UPC-A of a UPC-E.
    public static func lookupKeys(_ code: String) -> [String] {
        let c = digits(code)
        var out: [String] = []
        for k in [c, upcEToUPCA(c) ?? ""] {
            let trimmed = String(k.drop { $0 == "0" })
            if !trimmed.isEmpty, !out.contains(trimmed) { out.append(trimmed) }
        }
        return out
    }
}
