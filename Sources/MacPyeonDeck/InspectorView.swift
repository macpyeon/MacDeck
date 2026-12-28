import AppKit
import Carbon
import DeckCore
import SwiftUI
import UniformTypeIdentifiers

struct InspectorView: View {
    @ObservedObject var model: DeckModel
    let button: DeckButton
    let test: (DeckButton, @escaping (PressFailure?) -> Void) -> Void
    @State private var result: String?
    @State private var trusted = AXIsProcessTrusted()
    @State private var showSymbols = false
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    private static let colors = ["C0392B", "D35400", "B7950B", "1E8449", "117A8B", "2459B3", "6C3FB5", "AD3C78"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack { Spacer(); KeyPreview(button: button); Spacer() }
                section("이름") {
                    CommitField(title: "이름", text: button.title) { new in
                        model.update(button.id, "이름 바꾸기") { $0.title = new }
                    }
                    .textFieldStyle(.roundedBorder)
                }
                section("동작") { action }
                section("아이콘") { icon }
                section("배경색") { colors }
                if !isLevel { Toggle("길게 눌러야 실행", isOn: Binding(
                    get: { button.hold == true },
                    set: { on in model.update(button.id) { $0.hold = on ? true : nil } }))
                    .help("실수로 누르면 곤란한 버튼에 쓰세요") }
                Divider()
                HStack {
                    if !isFolder && !isLevel {
                        Button("시험 실행") {
                            result = "실행 중…"
                            test(button) { result = $0?.text ?? "실행했어요" }
                        }
                    }
                    Spacer()
                    Button("삭제", role: .destructive) { model.edit("버튼 삭제") { $0.remove(button.id) } }
                }
                if let result { Text(result).font(.callout).foregroundStyle(.secondary) }
            }
            .padding(16)
        }
        .onReceive(timer) { _ in trusted = AXIsProcessTrusted() }
    }

    private var isLevel: Bool { if case .level = button.action { return true } else { return false } }
    private var isFolder: Bool { if case .folder = button.action { return true } else { return false } }

    private func section(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }

    // MARK: 동작

    @ViewBuilder private var action: some View {
        switch button.action {
        case .openApp(let id), .hideApp(let id), .quitApp(let id):
            Picker("", selection: Binding(
                get: { button.action },
                set: { new in
                    model.update(button.id) {
                        $0.action = new
                        // 종료는 실수로 누르기 쉬우니 처음에는 길게 누르기로 둔다.
                        if case .quitApp = new { $0.hold = true }
                    }
                })) {
                Text("앱 열기").tag(DeckAction.openApp(bundleID: id))
                Text("앱 숨기기").tag(DeckAction.hideApp(bundleID: id))
                Text("앱 종료").tag(DeckAction.quitApp(bundleID: id))
            }
            .labelsHidden()
        case .openURL(let url):
            CommitField(title: "주소", text: url.absoluteString) { text in
                guard let url = WebAddress.url(from: text) else { result = "주소를 확인해 주세요"; return }
                model.update(button.id) { $0.action = .openURL(url) }
            }
            .textFieldStyle(.roundedBorder)
        case .openFile(let path):
            Text((path as NSString).abbreviatingWithTildeInPath).font(.callout).textSelection(.enabled)
        case .hotkey(let key):
            HotkeyRecorder(key: key) { new in model.update(button.id, "단축키 바꾸기") {
                if $0.title == "단축키" || $0.title == key.label { $0.title = new.label }
                $0.action = .hotkey(new)
            } }
        case .text(let text):
            CommitField(title: "붙여넣을 문구", text: text, axis: .vertical, allowsEmpty: true) { new in
                model.update(button.id, "문구 바꾸기") { $0.action = .text(new) }
            }
            .lineLimit(3...8).textFieldStyle(.roundedBorder)
            Text("암호화하지 않고 저장돼요. 비밀번호는 넣지 마세요.").font(.caption).foregroundStyle(.secondary)
        case .media(let key): Text(key.title)
        case .level(let level):
            Text("아이폰에서 막대를 밀어 \(level.title)를 조절해요")
            if level == .brightness { Text("맥편해: \(MacPyeonLink.shared.status.text)").font(.caption).foregroundStyle(.secondary) }
        case .lockScreen: Text("맥 화면을 잠가요")
        case .shortcut(let name): Text("단축어 ‘\(name)’ 실행")
        case .macPyeon(let command):
            Text("맥편해: \(command.title)")
            Text(MacPyeonLink.shared.status.text).font(.caption).foregroundStyle(.secondary)
        case .folder(let id):
            Button("폴더 열기") { model.pageID = id; model.selection = nil }
        }
        if button.action.needsAccessibility && !trusted {
            VStack(alignment: .leading, spacing: 6) {
                Label("손쉬운 사용 권한이 필요해요", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Button("권한 허용하기") {
                    AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
                }
            }
            .font(.callout)
        }
    }

    // MARK: 꾸미기

    private var icon: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button("기호 고르기") { showSymbols = true }
                    .popover(isPresented: $showSymbols) {
                        SymbolPicker { name in
                            model.update(button.id, "아이콘 바꾸기") { $0.symbol = name; $0.prefersSymbol = true; $0.imagePNG = nil }
                            showSymbols = false
                        }
                    }
                Button("그림 넣기…", action: chooseImage)
            }
            if button.imagePNG != nil || button.prefersSymbol == true {
                Button("기본 아이콘으로") {
                    model.update(button.id, "아이콘 바꾸기") { $0.imagePNG = nil; $0.prefersSymbol = nil }
                }
                .buttonStyle(.link)
            }
        }
    }

    private func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let image = NSImage(contentsOf: url), let png = Icons.render(image) else {
            result = "그림을 읽지 못했어요"
            return
        }
        model.update(button.id, "아이콘 바꾸기") { $0.imagePNG = png }
    }

    private var colors: some View {
        HStack(spacing: 6) {
            swatch(nil)
            ForEach(Self.colors, id: \.self) { swatch($0) }
        }
    }

    private func swatch(_ hex: String?) -> some View {
        Button { model.update(button.id, "배경색 바꾸기") { $0.color = hex } } label: {
            Circle().fill(Color(hex: hex) ?? Color(white: 0.13)).frame(width: 20, height: 20)
                .overlay(Circle().strokeBorder(button.color == hex ? Color.accentColor : .gray.opacity(0.4),
                                               lineWidth: button.color == hex ? 3 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(hex.map { "배경색 \((Self.colors.firstIndex(of: $0) ?? 0) + 1)" } ?? "기본 배경색")
    }
}

private struct SymbolPicker: View {
    let pick: (String) -> Void
    private static let names = [
        "star.fill", "heart.fill", "bolt.fill", "flame.fill", "house.fill", "briefcase.fill", "folder.fill", "doc.fill",
        "envelope.fill", "message.fill", "phone.fill", "video.fill", "mic.fill", "mic.slash.fill", "camera.fill", "photo.fill",
        "calendar", "clock.fill", "bell.fill", "checkmark.circle.fill", "xmark.circle.fill", "plus.circle.fill", "magnifyingglass", "gearshape.fill",
        "globe", "link", "cloud.fill", "cart.fill", "creditcard.fill", "chart.bar.fill", "book.fill", "pencil",
        "terminal.fill", "chevron.left.forwardslash.chevron.right", "hammer.fill", "ladybug.fill", "play.fill", "stop.fill", "record.circle", "music.note",
        "speaker.wave.2.fill", "speaker.slash.fill", "display", "keyboard.fill", "command", "lock.fill", "power", "moon.fill",
        "sun.max.fill", "rectangle.lefthalf.filled", "rectangle.righthalf.filled", "macwindow", "arrow.up", "arrow.down", "arrow.left", "arrow.right",
    ]

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 4), count: 8), spacing: 4) {
            ForEach(Self.names, id: \.self) { name in
                Button { pick(name) } label: { Image(systemName: name).font(.title3).frame(width: 34, height: 34) }
                    .buttonStyle(.plain).accessibilityLabel(name)
            }
        }
        .padding(12)
    }
}

// MARK: 단축키 입력

private struct HotkeyRecorder: View {
    let key: Hotkey
    let save: (Hotkey) -> Void
    @State private var monitor: Any?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { monitor == nil ? start() : stop() } label: {
                Text(monitor != nil ? "단축키를 누르세요…" : (key.label.isEmpty ? "눌러서 단축키 지정" : key.label))
                    .font(.title3).frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            Text("누른 뒤 원하는 키를 그대로 입력하세요. 취소는 이 버튼을 다시 누르면 돼요.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onDisappear(perform: stop)
    }

    private func start() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift, .function])
            save(Hotkey(keyCode: event.keyCode, flags: UInt64(flags.rawValue), label: KeyNames.label(event.keyCode, flags)))
            stop()
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

enum KeyNames {
    private static let special: [UInt16: String] = [
        36: "↩", 48: "⇥", 49: "스페이스", 51: "⌫", 53: "esc", 76: "⌤", 115: "↖", 116: "⇞", 117: "⌦", 119: "↘", 121: "⇟",
        123: "←", 124: "→", 125: "↓", 126: "↑",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10",
        103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19",
    ]

    static func label(_ code: UInt16, _ flags: NSEvent.ModifierFlags) -> String {
        var text = ""
        if flags.contains(.control) { text += "⌃" }
        if flags.contains(.option) { text += "⌥" }
        if flags.contains(.shift) { text += "⇧" }
        if flags.contains(.command) { text += "⌘" }
        return text + (special[code] ?? letter(code) ?? "키 \(code)")
    }

    /// 한글 입력 중에도 영문 자판 글자로 보여 준다.
    private static func letter(_ code: UInt16) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var dead: UInt32 = 0, length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { bytes in
            UCKeyTranslate(bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress!, code, UInt16(kUCKeyActionDisplay), 0,
                           UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &length, &chars)
        }
        let text = String(utf16CodeUnits: chars, count: length).uppercased().trimmingCharacters(in: .controlCharacters)
        return status == noErr && !text.isEmpty ? text : nil
    }
}
