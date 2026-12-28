import DeckCore
import Foundation
import Network
import Security

enum Transport {
    static let serviceType = "_macpyeondeck._tcp"
    static let pairingIdentity = "pair"
    /// TLS_ECDHE_PSK_WITH_CHACHA20_POLY1305_SHA256
    static let cipherSuite: UInt16 = 0xCCAC

    /// 미리 나눈 키(PSK)를 아는 기기끼리만 이어지는 TLS 연결 설정.
    static func parameters(keys: [(identity: String, key: Data)], peerToPeer: Bool = true) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let sec = tls.securityProtocolOptions
        for item in keys {
            sec_protocol_options_add_pre_shared_key(sec, dispatchData(item.key), dispatchData(Data(item.identity.utf8)))
        }
        // ECDHE라서 나중에 키나 QR이 새도 그전에 녹화해 둔 통신은 풀 수 없다.
        sec_protocol_options_append_tls_ciphersuite(sec, tls_ciphersuite_t(rawValue: cipherSuite)!)
        sec_protocol_options_set_min_tls_protocol_version(sec, .TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(sec, .TLSv12)

        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 5
        tcp.keepaliveInterval = 3
        tcp.keepaliveCount = 3

        let p = NWParameters(tls: tls, tcp: tcp)
        // 공유기가 기기끼리의 통신을 막아도 직접 이어질 수 있게.
        p.includePeerToPeer = peerToPeer
        // 막대를 미는 동안 무선에서 다른 통신보다 먼저 보낸다.
        p.serviceClass = .interactiveVideo
        return p
    }

    private static func dispatchData(_ data: Data) -> dispatch_data_t {
        data.withUnsafeBytes { DispatchData(bytes: $0) } as dispatch_data_t
    }
}

/// 메시지 단위로 주고받는 연결. 모든 호출과 콜백은 메인 큐에서 한다.
final class Channel {
    let connection: NWConnection
    var onReady: (() -> Void)?
    var onMessage: ((Message) -> Void)?
    /// 한 번만 불린다.
    var onClose: ((Error?) -> Void)?
    private var closed = false

    init(_ connection: NWConnection) { self.connection = connection }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.onReady?()
                self.receive()
            case .failed(let error): self.close(error)
            // 키가 맞지 않으면 기다려도 소용없다.
            case .waiting(let error): if case .tls = error { self.close(error) }
            case .cancelled: self.close(nil)
            default: break
            }
        }
        connection.start(queue: .main)
    }

    func send(_ message: Message, thenClose: Bool = false) {
        guard !closed, let data = try? Wire.encode(message) else { return }
        connection.send(content: data, completion: .contentProcessed { [weak self] error in
            if error != nil || thenClose { self?.close(error) }
        })
    }

    func close(_ error: Error? = nil) {
        guard !closed else { return }
        closed = true
        connection.cancel()
        let callback = onClose
        onClose = nil
        onMessage = nil
        onReady = nil
        callback?(error)
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] header, _, _, error in
            guard let self, !self.closed else { return }
            guard error == nil, let header, let length = Wire.bodyLength(header) else { return self.close(error) }
            self.connection.receive(minimumIncompleteLength: length, maximumLength: length) { [weak self] body, _, _, error in
                guard let self, !self.closed else { return }
                guard error == nil, let body, body.count == length, let message = try? Wire.decode(body) else {
                    return self.close(error)
                }
                self.onMessage?(message)
                if !self.closed { self.receive() }
            }
        }
    }
}
