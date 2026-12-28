import AppKit
import DeckCore
import SwiftUI

struct EditorView: View {
    @ObservedObject var model: DeckModel
    /// 버튼을 지금 실행해 본다.
    let test: (DeckButton, @escaping (PressFailure?) -> Void) -> Void

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(model: model).frame(width: 180)
            Divider()
            VStack(spacing: 0) {
                BoardView(model: model)
                Divider()
                LibraryView(model: model)
            }
            .frame(minWidth: 440)
            Divider()
            Group {
                if let button = model.selected {
                    InspectorView(model: model, button: button, test: test).id(button.id)
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "cursorarrow.click").font(.largeTitle)
                        Text("버튼을 고르면 여기에서\n이름, 아이콘, 동작을 바꿀 수 있어요").multilineTextAlignment(.center)
                    }
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(width: 280)
        }
        .frame(minHeight: 560)
        .alert("빈 칸이 없어요", isPresented: $model.slotsFull) {} message: {
            Text("무료로는 버튼 \(model.slots ?? 0)개까지 쓸 수 있어요. 안 쓰는 버튼을 지우거나, 아이폰 앱에서 구독하면 더 추가할 수 있어요.")
        }
    }
}

// MARK: 페이지 목록

private struct Sidebar: View {
    @ObservedObject var model: DeckModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            List {
                Section("페이지") {
                    ForEach(model.deck.topPages) { row($0, icon: "square.grid.3x2") }
                        .onMove { from, to in
                            model.edit("페이지 순서") { deck in
                                var top = deck.topPages
                                top.move(fromOffsets: from, toOffset: to)
                                deck.pages = top + deck.pages.filter { $0.isFolder == true }
                            }
                        }
                }
                let folders = model.deck.pages.filter { $0.isFolder == true }
                if !folders.isEmpty {
                    Section("폴더") { ForEach(folders) { row($0, icon: "folder") } }
                }
            }
            .listStyle(.sidebar)
            Button { model.addPage() } label: { Label("페이지 추가", systemImage: "plus") }
                .buttonStyle(.borderless).padding(12)
        }
    }

    private func row(_ page: DeckPage, icon: String) -> some View {
        Button {
            model.pageID = page.id
            model.selection = nil
        } label: {
            Label(page.name, systemImage: icon).frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 3).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(RoundedRectangle(cornerRadius: 6)
            .fill(model.pageID == page.id ? Color.accentColor.opacity(0.25) : .clear).padding(.horizontal, 8))
        .onDrop(of: DeckModel.dropTypes, isTargeted: nil) { model.drop($0, before: nil, page: page.id) }
        .contextMenu {
            if page.isFolder != true {
                Button("페이지 삭제", role: .destructive) { model.edit("페이지 삭제") { $0.removePage(page.id) } }
                    .disabled(model.deck.topPages.count < 2)
            }
        }
        .accessibilityAddTraits(model.pageID == page.id ? .isSelected : [])
    }
}

// MARK: 버튼판

private struct BoardView: View {
    @ObservedObject var model: DeckModel
    @State private var target: UUID?
    @State private var overEnd = false

    var body: some View {
        VStack(spacing: 0) {
            if let page = model.page {
                CommitField(title: "페이지 이름", text: page.name, disabled: page.isFolder == true) { name in
                    model.edit("페이지 이름") { deck in
                        if let i = deck.pages.firstIndex(where: { $0.id == page.id }) { deck.pages[i].name = name }
                    }
                }
                .id(page.id).textFieldStyle(.plain).font(.title3.bold()).multilineTextAlignment(.center).padding(.top, 14)
                ScrollView {
                    // 아이폰 세로 화면과 같은 3열.
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(104), spacing: 12), count: 3), spacing: 12) {
                        ForEach(page.buttons) { cell($0) }
                        addCell
                    }
                    .padding(20)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(maxHeight: .infinity)
        .background(Color(nsColor: .underPageBackgroundColor))
        .onDrop(of: DeckModel.dropTypes, isTargeted: nil) { model.drop($0, before: nil) }
    }

    private func cell(_ button: DeckButton) -> some View {
        KeyPreview(button: button, selected: model.selection == button.id, targeted: target == button.id,
                   locked: model.deck.locked(slots: model.slots).contains(button.id))
            .onTapGesture(count: 2) { if case .folder(let id) = button.action { model.pageID = id; model.selection = nil } }
            .simultaneousGesture(TapGesture().onEnded { model.selection = button.id })
            .onDrag { NSItemProvider(object: (DeckModel.dragPrefix + button.id.uuidString) as NSString) }
            .onDrop(of: DeckModel.dropTypes, isTargeted: Binding(
                get: { target == button.id },
                set: { on in if on { target = button.id } else if target == button.id { target = nil } }
            )) { model.drop($0, before: button.id) }
            .contextMenu {
                if case .folder(let id) = button.action { Button("폴더 열기") { model.pageID = id; model.selection = nil } }
                Button("삭제", role: .destructive) { model.edit("버튼 삭제") { $0.remove(button.id) } }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(button.title)
            .accessibilityAddTraits(model.selection == button.id ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { model.selection = button.id }
    }

    private var addCell: some View {
        VStack(spacing: 6) {
            Image(systemName: "plus").font(.title2)
            Text("여기에 끌어다\n놓으세요").font(.caption).multilineTextAlignment(.center)
        }
        .foregroundStyle(.secondary)
        .frame(width: 104, height: 104)
        .background(RoundedRectangle(cornerRadius: 16)
            .strokeBorder(overEnd ? Color.accentColor : .secondary.opacity(0.4), style: .init(lineWidth: 1.5, dash: [5])))
        .contentShape(Rectangle())
        .onDrop(of: DeckModel.dropTypes, isTargeted: $overEnd) { model.drop($0, before: nil) }
    }
}

struct KeyPreview: View {
    let button: DeckButton
    var selected = false
    var targeted = false
    /// 구독해야 쓸 수 있는 칸.
    var locked = false

    var body: some View {
        VStack(spacing: 6) {
            Group {
                if let data = Icons.png(for: button), let image = NSImage(data: data) {
                    Image(nsImage: image).resizable().scaledToFit()
                } else {
                    Image(systemName: button.symbol).font(.system(size: 28))
                }
            }
            .frame(width: 46, height: 46)
            Text(button.title).font(.caption.weight(.medium)).lineLimit(1).padding(.horizontal, 6)
            if case .level = button.action {
                Capsule().fill(.white.opacity(0.25)).frame(width: 64, height: 5)
                    .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: 36) }
            }
        }
        .foregroundStyle(.white)
        .frame(width: 104, height: 104)
        .background(Color(hex: button.color) ?? Color(white: 0.13), in: RoundedRectangle(cornerRadius: 16))
        .opacity(locked ? 0.4 : 1)
        .overlay(alignment: .topTrailing) {
            if locked {
                Image(systemName: "lock.fill").font(.caption).foregroundStyle(.white).padding(8)
            } else if button.hold == true {
                Image(systemName: "hand.tap.fill").font(.caption2).foregroundStyle(.white.opacity(0.7)).padding(8)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 16)
            .strokeBorder(selected || targeted ? Color.accentColor : .white.opacity(0.1), lineWidth: selected || targeted ? 3 : 1))
        .contentShape(Rectangle())
    }
}

extension Color {
    init?(hex: String?) {
        guard let hex, hex.count == 6, let v = UInt32(hex, radix: 16) else { return nil }
        self.init(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }
}

/// 입력을 마쳤을 때(Return, 다른 곳 선택)만 반영하는 글자 칸.
struct CommitField: View {
    let title: String
    let text: String
    var axis: Axis = .horizontal
    var disabled = false
    var allowsEmpty = false
    let commit: (String) -> Void
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(title, text: $draft, axis: axis)
            .focused($focused)
            .disabled(disabled)
            .onAppear { draft = text }
            .onChange(of: text) { draft = $0 }
            .onChange(of: focused) { if !$0 { save() } }
            .onSubmit(save)
            .onDisappear(perform: save)
    }

    private func save() {
        if draft.isEmpty && !allowsEmpty { draft = text }
        if draft != text { commit(draft) }
    }
}

// MARK: 동작 목록

private struct LibraryView: View {
    @ObservedObject var model: DeckModel
    @ObservedObject private var link = MacPyeonLink.shared
    @State private var picker: Picker?

    enum Picker: String, Identifiable { case app, web, shortcut; var id: String { rawValue } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("버튼 추가").font(.headline)
                if let slots = model.slots {
                    Text("\(model.deck.buttonCount)/\(slots)칸 사용 중").font(.caption).foregroundStyle(.secondary)
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 98), spacing: 8)], spacing: 8) {
                item("앱", "app.badge") { picker = .app }
                item("웹사이트", "globe") { picker = .web }
                item("파일·폴더", "doc") { chooseFile() }
                item("단축키", "command") {
                    model.add(DeckButton(title: "단축키", symbol: "command", action: .hotkey(Hotkey(keyCode: 0, flags: 0, label: ""))))
                }
                item("문구", "text.quote") { model.add(DeckButton(title: "문구", symbol: "text.quote", action: .text(""))) }
                item("단축어", "square.2.layers.3d") { picker = .shortcut }
                item("폴더", "folder") { model.addFolder() }
                item("화면 잠금", "lock") { model.add(DeckButton(title: "화면 잠금", symbol: "lock.fill", action: .lockScreen)) }
                ForEach(DeckLevel.allCases, id: \.self) { level in
                    item(level.title + " 막대", level.symbol) { model.add(level.button) }
                }
                ForEach(MediaKey.buttons, id: \.self) { key in
                    item(key.title, key.symbol) { model.add(DeckButton(title: key.title, symbol: key.symbol, action: .media(key))) }
                }
            }
            HStack {
                Text("맥편해").font(.headline)
                Text(link.status.text).font(.caption).foregroundStyle(.secondary)
                Spacer()
                if link.status == .notInstalled {
                    Link("맥편해 알아보기", destination: URL(string: "https://github.com/macpyeon/EasyMacKR")!).font(.caption)
                }
                Menu("맥편해 기능 추가") {
                    ForEach(MacPyeonCommand.groups, id: \.title) { group in
                        Menu(group.title) {
                            ForEach(group.commands, id: \.self) { command in
                                Button { model.add(command.button) } label: { Label(command.title, systemImage: command.symbol) }
                                    .disabled(link.status == .connected && !link.supports(command))
                            }
                        }
                    }
                }
                .fixedSize()
                .disabled(link.status == .notInstalled)
            }
            Text("Finder의 앱·파일이나 브라우저의 주소를 위 버튼판에 끌어다 놓아도 돼요.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .sheet(item: $picker) { which in
            switch which {
            case .app: AppPicker { model.add(DeckModel.button(for: $0)) }
            case .web: WebPicker { model.add(DeckModel.button(for: $0)) }
            case .shortcut: ShortcutPicker {
                model.add(DeckButton(title: $0, symbol: "square.2.layers.3d", action: .shortcut(name: $0)))
            }
            }
        }
    }

    private func item(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        }
        .controlSize(.large)
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "추가"
        if panel.runModal() == .OK { panel.urls.forEach { model.add(DeckModel.button(forFile: $0)) } }
    }
}

extension MacPyeonCommand {
    static let groups: [(title: String, commands: [MacPyeonCommand])] = [
        ("창 배치", [.windowLeft, .windowRight, .windowTop, .windowBottom, .windowMaximize, .windowCenter, .windowRestore,
                  .windowNextDisplay, .windowPreviousDisplay]),
        ("화면", [.displaySleep, .darkMode, .desktopIcons]),
        ("소리·입력", [.micMute, .nextInput, .nextOutput, .inputToggle]),
        ("클립보드·도구", [.clipboardHistory, .pastePlain, .copyScreenText, .pickColor]),
        ("파일", [.newTextFile, .terminalHere, .normalizeNames, .zipForWindows, .unzip, .ejectAll, .emptyTrash]),
        ("시스템", [.taskManager, .activityMonitor, .ports, .dashboard, .keepAwake, .cleaning, .quitOthers, .quitAll]),
    ]

    /// 잘못 누르면 곤란한 동작은 길게 눌러야 실행되게 만든다.
    var button: DeckButton {
        DeckButton(title: title, symbol: symbol, action: .macPyeon(self), hold: [.quitOthers, .quitAll].contains(self) ? true : nil)
    }

    var title: String {
        switch self {
        case .windowLeft: return "창 왼쪽 절반"
        case .windowRight: return "창 오른쪽 절반"
        case .windowTop: return "창 위쪽 절반"
        case .windowBottom: return "창 아래쪽 절반"
        case .windowMaximize: return "창 최대화"
        case .windowCenter: return "창 가운데"
        case .windowRestore: return "창 원래대로"
        case .windowNextDisplay: return "다음 모니터로"
        case .windowPreviousDisplay: return "이전 모니터로"
        case .micMute: return "마이크 음소거"
        case .inputToggle: return "한/영 전환"
        case .clipboardHistory: return "클립보드 기록"
        case .pastePlain: return "서식 없이 붙여넣기"
        case .copyScreenText: return "화면 글자 복사"
        case .pickColor: return "색상 추출"
        case .brightnessUp: return "화면 밝게"
        case .brightnessDown: return "화면 어둡게"
        case .displaySleep: return "화면 끄기"
        case .darkMode: return "다크 모드"
        case .desktopIcons: return "바탕화면 아이콘 숨기기"
        case .nextOutput: return "소리 출력 바꾸기"
        case .nextInput: return "마이크 바꾸기"
        case .taskManager: return "작업 관리자"
        case .activityMonitor: return "활동 모니터"
        case .ports: return "포트 관리"
        case .dashboard: return "맥편해 대시보드"
        case .keepAwake: return "잠자기 방지"
        case .cleaning: return "청소 모드"
        case .quitOthers: return "다른 앱 모두 종료"
        case .quitAll: return "모든 앱 종료"
        case .newTextFile: return "새 텍스트 문서"
        case .terminalHere: return "여기서 터미널 열기"
        case .normalizeNames: return "한글 파일명 정리"
        case .zipForWindows: return "윈도우용 압축"
        case .unzip: return "zip 풀기 (한글)"
        case .ejectAll: return "디스크 모두 꺼내기"
        case .emptyTrash: return "휴지통 비우기"
        }
    }

    var symbol: String {
        switch self {
        case .windowLeft: return "rectangle.lefthalf.filled"
        case .windowRight: return "rectangle.righthalf.filled"
        case .windowTop: return "rectangle.tophalf.filled"
        case .windowBottom: return "rectangle.bottomhalf.filled"
        case .windowMaximize: return "rectangle.fill"
        case .windowCenter: return "rectangle.center.inset.filled"
        case .windowRestore: return "arrow.uturn.backward"
        case .windowNextDisplay: return "arrow.right.square"
        case .windowPreviousDisplay: return "arrow.left.square"
        case .micMute: return "mic.fill"
        case .inputToggle: return "keyboard"
        case .clipboardHistory: return "doc.on.clipboard"
        case .pastePlain: return "textformat"
        case .copyScreenText: return "text.viewfinder"
        case .pickColor: return "eyedropper"
        case .brightnessUp: return "sun.max.fill"
        case .brightnessDown: return "sun.min.fill"
        case .displaySleep: return "moon.zzz.fill"
        case .darkMode: return "circle.lefthalf.filled"
        case .desktopIcons: return "eye.slash"
        case .nextOutput: return "hifispeaker.fill"
        case .nextInput: return "mic.badge.plus"
        case .taskManager: return "list.bullet.rectangle"
        case .activityMonitor: return "waveform.path.ecg"
        case .ports: return "network"
        case .dashboard: return "gauge.with.dots.needle.33percent"
        case .keepAwake: return "cup.and.saucer.fill"
        case .cleaning: return "sparkles"
        case .quitOthers: return "xmark.circle"
        case .quitAll: return "xmark.circle.fill"
        case .newTextFile: return "doc.badge.plus"
        case .terminalHere: return "terminal"
        case .normalizeNames: return "character.textbox"
        case .zipForWindows: return "doc.zipper"
        case .unzip: return "archivebox"
        case .ejectAll: return "eject.fill"
        case .emptyTrash: return "trash"
        }
    }
}

extension MediaKey {
    var title: String {
        switch self {
        case .volumeUp: return "볼륨 올리기"
        case .volumeDown: return "볼륨 내리기"
        case .mute: return "소리 끄기"
        case .playPause: return "재생/정지"
        case .next: return "다음 곡"
        case .previous: return "이전 곡"
        }
    }

    var symbol: String {
        switch self {
        case .volumeUp: return "speaker.wave.3.fill"
        case .volumeDown: return "speaker.wave.1.fill"
        case .mute: return "speaker.slash.fill"
        case .playPause: return "playpause.fill"
        case .next: return "forward.fill"
        case .previous: return "backward.fill"
        }
    }
}

private struct AppPicker: View {
    let pick: (InstalledApp) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var apps: [InstalledApp] = []
    @State private var query = ""

    var body: some View {
        VStack(spacing: 0) {
            TextField("앱 이름 검색", text: $query).textFieldStyle(.roundedBorder).padding(12)
            List(apps.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.id.localizedCaseInsensitiveContains(query) }) { app in
                Button { pick(app); dismiss() } label: {
                    HStack {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 28, height: 28)
                        Text(app.name)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            HStack { Spacer(); Button("취소") { dismiss() }.keyboardShortcut(.cancelAction) }.padding(12)
        }
        .frame(width: 360, height: 460)
        .task { apps = await Task.detached { InstalledApp.all() }.value }
    }
}

private struct WebPicker: View {
    let pick: (URL) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("웹사이트 주소").font(.headline)
            TextField("예: naver.com", text: $text).textFieldStyle(.roundedBorder).onSubmit(add)
            HStack {
                Spacer()
                Button("취소") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("추가", action: add).keyboardShortcut(.defaultAction).disabled(WebAddress.url(from: text) == nil)
            }
        }
        .padding(20).frame(width: 380)
    }

    private func add() {
        guard let url = WebAddress.url(from: text) else { return }
        pick(url)
        dismiss()
    }
}

private struct ShortcutPicker: View {
    let pick: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var names: [String]?

    var body: some View {
        VStack(spacing: 0) {
            Text("macOS 단축어").font(.headline).padding(12)
            if let names, !names.isEmpty {
                List(names, id: \.self) { name in
                    Button { pick(name); dismiss() } label: {
                        Text(name).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Text(names == nil ? "불러오는 중…" : "단축어 앱에서 만든 단축어가 없어요")
                    .foregroundStyle(.secondary).frame(maxHeight: .infinity)
            }
            HStack { Spacer(); Button("취소") { dismiss() }.keyboardShortcut(.cancelAction) }.padding(12)
        }
        .frame(width: 340, height: 420)
        .onAppear { Shortcuts.list { names = $0 } }
    }
}
