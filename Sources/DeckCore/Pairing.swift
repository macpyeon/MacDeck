import CryptoKit
import Foundation

public enum Secret {
    public static func random() -> Data {
        SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
    }

    public static func proof(key: Data, nonce: Data) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: nonce, using: SymmetricKey(data: key)))
    }

    public static func verify(_ proof: Data, key: Data, nonce: Data) -> Bool {
        HMAC<SHA256>.isValidAuthenticationCode(proof, authenticating: nonce, using: SymmetricKey(data: key))
    }
}

/// QR에 담는 내용. 비밀값은 한 번만, 짧은 시간만 쓸 수 있다.
public struct PairingCode: Equatable, Sendable {
    public static let lifetime: TimeInterval = 120
    public var macID: String
    public var macName: String
    public var secret: Data

    public init(macID: String, macName: String, secret: Data = Secret.random()) {
        self.macID = macID
        self.macName = macName
        self.secret = secret
    }

    public var text: String {
        var c = URLComponents()
        c.scheme = "macpyeondeck"
        c.host = "pair"
        c.queryItems = [
            .init(name: "v", value: "1"),
            .init(name: "m", value: macID),
            .init(name: "n", value: macName),
            .init(name: "s", value: secret.map { String(format: "%02x", $0) }.joined()),
        ]
        return c.string ?? ""
    }

    public init?(text: String) {
        guard let c = URLComponents(string: text), c.scheme == "macpyeondeck", c.host == "pair" else { return nil }
        func value(_ name: String) -> String? { c.queryItems?.first { $0.name == name }?.value }
        guard value("v") == "1", let id = value("m"), !id.isEmpty, let name = value("n"),
              let hex = value("s"), hex.utf8.count == 64 else { return nil }
        var bytes = Data()
        var rest = Substring(hex)
        while !rest.isEmpty {
            guard let byte = UInt8(rest.prefix(2), radix: 16) else { return nil }
            bytes.append(byte)
            rest = rest.dropFirst(2)
        }
        self.init(macID: id, macName: name, secret: bytes)
    }
}

/// 맥이 기억하는 아이폰.
public struct PairedDevice: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var key: Data
    /// 이 아이폰의 구독이 끝나는 때.
    public var subscribedUntil: Date?

    /// 갱신된 날짜는 아이폰이 이어질 때 받으므로 며칠 여유를 둔다.
    public func isSubscribed(at now: Date = Date()) -> Bool {
        subscribedUntil.map { now < $0.addingTimeInterval(3 * 86_400) } ?? false
    }

    public init(id: UUID = UUID(), name: String, key: Data = Secret.random()) {
        self.id = id
        self.name = name
        self.key = key
    }
}

/// 아이폰이 기억하는 맥.
public struct PairedMac: Codable, Equatable, Sendable {
    public var macID: String
    public var name: String
    public var deviceID: UUID
    public var key: Data

    public init(macID: String, name: String, deviceID: UUID, key: Data) {
        self.macID = macID
        self.name = name
        self.deviceID = deviceID
        self.key = key
    }
}
