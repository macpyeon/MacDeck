import AppKit
import DeckCore

/// 아이폰과 편집 창에 보여 줄 128px PNG.
enum Icons {
    private static var cache: [String: Data] = [:]

    static func png(for button: DeckButton) -> Data? {
        if let image = button.imagePNG { return image }
        if button.prefersSymbol == true { return nil }
        let path: String?
        switch button.action {
        case .openApp(let id), .hideApp(let id), .quitApp(let id):
            path = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.path
        case .openFile(let file):
            path = FileManager.default.fileExists(atPath: file) ? file : nil
        default: path = nil
        }
        guard let path else { return nil }
        if let hit = cache[path] { return hit }
        let data = render(NSWorkspace.shared.icon(forFile: path))
        cache[path] = data
        return data
    }

    /// 가운데를 기준으로 정사각형 안에 맞춘다.
    static func render(_ image: NSImage, side: Int = 128) -> Data? {
        guard image.size.width > 0, image.size.height > 0, let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        let scale = CGFloat(side) / max(image.size.width, image.size.height)
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        let origin = NSPoint(x: (CGFloat(side) - size.width) / 2, y: (CGFloat(side) - size.height) / 2)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: origin, size: size))
        return rep.representation(using: .png, properties: [:])
    }
}

struct InstalledApp: Identifiable, Hashable {
    let id: String
    let name: String
    let path: String

    static func all() -> [InstalledApp] {
        let roots = ["/Applications", "/System/Applications", "/System/Applications/Utilities",
                     "/System/Cryptexes/App/System/Applications", NSHomeDirectory() + "/Applications"]
        var found: [String: InstalledApp] = [:]
        func scan(_ folder: String, depth: Int) {
            for item in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] {
                let path = folder + "/" + item
                if item.hasSuffix(".app") {
                    if let app = InstalledApp(path: path), found[app.id] == nil { found[app.id] = app }
                } else if depth > 0, !item.hasPrefix("."), !item.contains(".") {
                    scan(path, depth: depth - 1)
                }
            }
        }
        roots.forEach { scan($0, depth: 1) }
        if let finder = InstalledApp(path: "/System/Library/CoreServices/Finder.app") { found[finder.id] = finder }
        return found.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    init?(path: String) {
        guard let id = Bundle(path: path)?.bundleIdentifier else { return nil }
        self.id = id
        self.path = path
        let shown = FileManager.default.displayName(atPath: path)
        name = shown.hasSuffix(".app") ? String(shown.dropLast(4)) : shown
    }
}
