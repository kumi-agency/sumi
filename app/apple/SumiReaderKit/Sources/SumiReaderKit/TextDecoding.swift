import Foundation

/// Turns the bytes of a Markdown file into text.
public enum TextDecoding {
    /// Decodes `data` as UTF-8, or as UTF-16 when it starts with a UTF-16
    /// byte order mark. A UTF-8 byte order mark is dropped. Bytes that are
    /// not valid UTF-8 are read as Windows-1252, which never fails, so an
    /// old Latin-1 file still opens.
    public static func string(from data: Data) -> String {
        let bytes = [UInt8](data.prefix(3))
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) {
            return decode(data.dropFirst(3))
        }
        if bytes.starts(with: [0xFF, 0xFE]) {
            return String(data: data.dropFirst(2), encoding: .utf16LittleEndian) ?? decode(data)
        }
        if bytes.starts(with: [0xFE, 0xFF]) {
            return String(data: data.dropFirst(2), encoding: .utf16BigEndian) ?? decode(data)
        }
        return decode(data)
    }

    private static func decode(_ data: Data) -> String {
        if let text = String(data: data, encoding: .utf8) { return text }
        if let text = String(data: data, encoding: .windowsCP1252) { return text }
        return String(decoding: data, as: UTF8.self)
    }
}
