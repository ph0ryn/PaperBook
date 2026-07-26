import Foundation

public enum CanonicalJSON {
    public static func encode(_ value: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(millisecondsSince1970(date))
        }
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.nonConformingFloatEncodingStrategy = .throw
        return try encoder.encode(value)
    }

    public static func decode<T: Decodable>(
        _ type: T.Type,
        from data: Data,
    ) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let milliseconds = try container.decode(Int64.self)
            return Date(timeIntervalSince1970: Double(milliseconds) / 1000)
        }
        decoder.nonConformingFloatDecodingStrategy = .throw
        return try decoder.decode(type, from: data)
    }

    static func dateWithContractPrecision(_ date: Date) -> Date {
        Date(
            timeIntervalSince1970: Double(millisecondsSince1970(date)) / 1000,
        )
    }

    private static func millisecondsSince1970(_ date: Date) -> Int64 {
        Int64(floor(date.timeIntervalSince1970 * 1000))
    }
}
