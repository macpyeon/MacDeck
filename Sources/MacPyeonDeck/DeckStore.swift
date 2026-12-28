import AppKit
import DeckCore

/// 버튼판 원본을 ~/Library/Application Support/MacPyeonDeck/deck.json 에 저장한다.
enum DeckStore {
    private static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MacPyeonDeck", isDirectory: true)
    }

    /// 파일이 있는데 읽지 못했다. 덮어쓰지 않게 이번 실행에서는 저장하지 않는다.
    private(set) static var unreadable = false

    static func load() -> Deck {
        let file = folder.appendingPathComponent("deck.json")
        if FileManager.default.fileExists(atPath: file.path) {
            guard let data = try? Data(contentsOf: file) else {
                unreadable = true
                return starter()
            }
            if var deck = try? JSONDecoder().decode(Deck.self, from: data), deck.format == Deck.currentFormat {
                let old = deck
                deck.replaceStepButtons()
                if deck != old { deck.revision += 1; save(deck) }
                return deck
            }
            // 읽을 수 없는 파일은 덮어쓰지 않고 옆에 남겨 둔다.
            let stamp = Int(Date().timeIntervalSince1970)
            try? FileManager.default.moveItem(at: file, to: folder.appendingPathComponent("deck-unreadable-\(stamp).json"))
        }
        let deck = starter()
        save(deck)
        return deck
    }

    @discardableResult
    static func save(_ deck: Deck) -> Bool {
        guard !unreadable else { return false }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appendingPathComponent("deck.json")
            // 직전 내용을 하나 남겨 둔다.
            if let old = try? Data(contentsOf: file) {
                try? old.write(to: folder.appendingPathComponent("deck.previous.json"), options: .atomic)
            }
            try encoder.encode(deck).write(to: file, options: .atomic)
            return true
        } catch {
            NSLog("버튼판 저장 실패: \(error.localizedDescription)")
            return false
        }
    }

    /// 첫 버튼판. 이 맥에 있는 앱만, 직접 추가해 볼 칸을 남기고 넣는다.
    private static func starter() -> Deck {
        let apps: [(String, String, String)] = [
            ("Safari", "safari", "com.apple.Safari"),
            ("Chrome", "globe", "com.google.Chrome"),
            ("카카오톡", "message", "com.kakao.KakaoTalkMac"),
            ("Slack", "number", "com.tinyspeck.slackmacgap"),
            ("메일", "envelope", "com.apple.mail"),
            ("캘린더", "calendar", "com.apple.iCal"),
            ("메모", "note.text", "com.apple.Notes"),
            ("Finder", "folder", "com.apple.finder"),
            ("터미널", "terminal", "com.apple.Terminal"),
        ]
        let buttons = Array(apps
            .filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.2) != nil }
            .map { DeckButton(title: $0.0, symbol: $0.1, action: .openApp(bundleID: $0.2)) }
            .prefix(3))
        return Deck(pages: [DeckPage(name: "기본", buttons: buttons)])
    }
}
