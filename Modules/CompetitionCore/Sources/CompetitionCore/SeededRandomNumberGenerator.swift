import CryptoKit
import Foundation

struct SplitMix64: Sendable {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }

    mutating func next(upperBound: UInt64) -> UInt64 {
        precondition(upperBound > 0)
        let rejectionThreshold = (0 &- upperBound) % upperBound
        while true {
            let candidate = next()
            if candidate >= rejectionThreshold {
                return candidate % upperBound
            }
        }
    }
}

enum SHA256Digest {
    static func digest(_ data: Data) -> [UInt8] { Array(SHA256.hash(data: data)) }

    static func hexDigest(_ data: Data) -> String {
        let alphabet = Array("0123456789abcdef".utf8)
        return String(decoding: SHA256.hash(data: data).flatMap { [alphabet[Int($0 >> 4)], alphabet[Int($0 & 0x0F)]] }, as: UTF8.self)
    }

    static func isHexDigest(_ text: String) -> Bool {
        text.utf8.count == 64 && text.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}
