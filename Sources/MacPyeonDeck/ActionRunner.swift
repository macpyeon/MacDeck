import AppKit
import DeckCore

enum ActionRunner {
    static func run(_ action: DeckAction, done: @escaping (PressFailure?) -> Void) {
        if isScreenLocked { return done(.macLocked) }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        switch action {
        case .openApp(let bundleID):
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
                return done(.appNotFound)
            }
            NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
                DispatchQueue.main.async { done(error == nil ? nil : .failed) }
            }
        case .openURL(let url):
            NSWorkspace.shared.open(url, configuration: config) { _, error in
                DispatchQueue.main.async { done(error == nil ? nil : .failed) }
            }
        }
    }

    static var isScreenLocked: Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return session?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    /// 버튼에 넣을 앱 아이콘(128px PNG).
    static func iconPNG(for action: DeckAction) -> Data? {
        guard case .openApp(let bundleID) = action,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
              let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 128, pixelsHigh: 128, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSWorkspace.shared.icon(forFile: url.path).draw(in: NSRect(x: 0, y: 0, width: 128, height: 128))
        return rep.representation(using: .png, properties: [:])
    }
}
