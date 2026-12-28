import Foundation
import Testing
@testable import DeckCore

struct CoreTests {
    @Test func pairingCodeRoundTrip() {
        let code = PairingCode(macID: "abc", macName: "내 맥 & 북=1")
        #expect(PairingCode(text: code.text) == code)
    }

    @Test func rejectsBadPairingText() {
        #expect(PairingCode(text: "https://example.com") == nil)
        #expect(PairingCode(text: "macpyeondeck://pair?v=1&m=a&n=b&s=zz") == nil)
        #expect(PairingCode(text: "macpyeondeck://pair?v=2&m=a&n=b&s=" + String(repeating: "00", count: 32)) == nil)
    }

    @Test func wireLengthLimits() throws {
        let data = try Wire.encode(.state(active: [], unavailable: nil, levels: nil))
        #expect(Wire.bodyLength(data.prefix(4)) == data.count - 4)
        #expect(Wire.bodyLength(Data([0, 0, 0, 0])) == nil)
        #expect(Wire.bodyLength(Data([255, 255, 255, 255])) == nil)
    }

    @Test func layoutHidesActions() throws {
        let deck = Deck(pages: [DeckPage(name: "업무", buttons: [
            DeckButton(title: "비밀", symbol: "link", action: .openURL(URL(string: "https://secret.example")!)),
        ])])
        let json = String(decoding: try Wire.encode(.layout(DeckLayout(deck: deck, icon: { _ in nil }))), as: UTF8.self)
        #expect(!json.contains("secret.example"))
    }

    @Test func recentRequestsRunOnce() {
        var recent = RecentRequests(limit: 2)
        let a = UUID()
        let results = [a, a, UUID(), UUID(), a].map { recent.insert($0) }
        #expect(results == [true, false, true, true, true])
    }
}
