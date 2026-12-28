import AppKit
import DeckCore

/// 아이폰에서 추가할 수 있는 항목 목록.
enum Catalog {
    static func load(_ done: @escaping ([CatalogItem]) -> Void) {
        let macPyeon = MacPyeonCommand.allCases.filter(MacPyeonLink.shared.supports).map {
            CatalogItem(id: "macpyeon:" + $0.rawValue, group: .macPyeon, title: $0.title, symbol: $0.symbol)
        }
        let system = MediaKey.allCases.map {
            CatalogItem(id: "media:" + $0.rawValue, group: .system, title: $0.title, symbol: $0.symbol)
        } + [CatalogItem(id: "lock", group: .system, title: "화면 잠금", symbol: "lock.fill")]
        // 아이콘을 그리는 데 시간이 걸려 뒤에서 만든다.
        DispatchQueue.global(qos: .userInitiated).async {
            let apps = InstalledApp.all().map { app in
                autoreleasepool {
                    CatalogItem(id: "app:" + app.id, group: .app, title: app.name, symbol: "app",
                                iconPNG: Icons.render(NSWorkspace.shared.icon(forFile: app.path), side: 64))
                }
            }
            DispatchQueue.main.async { done(apps + macPyeon + system) }
        }
    }

    /// 목록 번호를 버튼으로. 이 맥에 없는 앱이나 모르는 번호면 nil.
    static func button(_ id: String) -> DeckButton? {
        if id == "lock" { return DeckButton(title: "화면 잠금", symbol: "lock.fill", action: .lockScreen) }
        guard let colon = id.firstIndex(of: ":") else { return nil }
        let value = String(id[id.index(after: colon)...])
        switch id[..<colon] {
        case "app":
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: value),
                  let app = InstalledApp(path: url.path) else { return nil }
            return DeckModel.button(for: app)
        case "media":
            return MediaKey(rawValue: value).map { DeckButton(title: $0.title, symbol: $0.symbol, action: .media($0)) }
        case "macpyeon":
            return MacPyeonCommand(rawValue: value).map { DeckButton(title: $0.title, symbol: $0.symbol, action: .macPyeon($0)) }
        default: return nil
        }
    }
}
