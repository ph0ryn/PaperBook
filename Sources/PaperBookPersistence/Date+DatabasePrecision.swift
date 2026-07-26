import Foundation

extension Date {
    var databasePrecision: Date {
        let milliseconds = Int64(floor(timeIntervalSince1970 * 1000))
        return Date(timeIntervalSince1970: Double(milliseconds) / 1000)
    }
}
