import Foundation

/// 막대를 밀어 조절하는 것. 값은 0...1.
public enum DeckLevel: String, Codable, CaseIterable, Sendable {
    case volume, brightness, micVolume

    public var title: String {
        switch self {
        case .volume: return "소리"
        case .brightness: return "밝기"
        case .micVolume: return "마이크 크기"
        }
    }

    public var symbol: String {
        switch self {
        case .volume: return "speaker.wave.2.fill"
        case .brightness: return "sun.max.fill"
        case .micVolume: return "mic.fill"
        }
    }

    public var button: DeckButton { DeckButton(title: title, symbol: symbol, action: .level(self)) }
}

extension Deck {
    /// 한 칸씩 올리고 내리던 옛 버튼을 조절 막대 하나로 바꾼다. 같은 막대가 이미 있으면 옛 버튼만 뺀다.
    public mutating func replaceStepButtons() {
        var present = Set(pages.flatMap(\.buttons).compactMap { button -> DeckLevel? in
            if case .level(let level) = button.action { return level } else { return nil }
        })
        for p in pages.indices {
            pages[p].buttons = pages[p].buttons.compactMap { button in
                let level: DeckLevel
                switch button.action {
                case .media(.volumeUp), .media(.volumeDown): level = .volume
                case .macPyeon(.brightnessUp), .macPyeon(.brightnessDown): level = .brightness
                default: return button
                }
                guard present.insert(level).inserted else { return nil }
                var new = level.button
                new.id = button.id
                new.color = button.color
                return new
            }
        }
    }
}
