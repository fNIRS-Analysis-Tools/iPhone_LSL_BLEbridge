import Foundation

enum MarkerFrames {
    static func encode(_ message: String, sequence: UInt8, maximumLength: Int) -> [Data]? {
        let bytes = Array(message.utf8)
        let chunkSize = maximumLength - 4
        guard !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              bytes.count <= maximumMarkerBytes, chunkSize > 0 else { return nil }
        let count = (bytes.count + chunkSize - 1) / chunkSize
        guard count <= 255 else { return nil }
        return (0..<count).map { index in
            let start = index * chunkSize
            return Data([0xA7, sequence, UInt8(index), UInt8(count)] +
                bytes[start..<min(start + chunkSize, bytes.count)])
        }
    }
}
