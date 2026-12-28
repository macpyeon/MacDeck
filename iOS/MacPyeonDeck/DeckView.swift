import DeckCore
import DeckLink
import StoreKit
import SwiftUI

struct DeckView: View {
    @ObservedObject var session: Session
    @ObservedObject var client: DeckClient
    let layout: DeckLayout
    let rescan: () -> Void
    @AppStorage("keepAwake") private var keepAwake = true
    @State private var confirmForget = false
    @Environment(\.verticalSizeClass) private var height

    @State private var page: UUID?
    /// 열어 둔 폴더들. 맥에서 지운 폴더는 건너뛴다.
    @State private var path: [UUID] = []
    @State private var editing = false
    @State private var selected: UUID?
    @State private var adding = false
    @State private var showingSlots = false
    @State private var managing = false
    @State private var helping = false
    @State private var naming: Naming?
    @State private var name = ""
    @State private var deletingFolder: DeckLayout.Button?
    @State private var deletingPage: UUID?

    private enum Naming { case newPage, page }
    private var currentPage: DeckLayout.Page? {
        openFolder ?? topPages.first { $0.id == page } ?? topPages.first
    }

    private var topPages: [DeckLayout.Page] { layout.pages.filter { $0.isFolder != true } }
    private var openFolder: DeckLayout.Page? { path.last.flatMap { id in layout.pages.first { $0.id == id } } }
    private var connected: Bool { client.phase == .connected }

    var body: some View {
        VStack(spacing: 8) {
            if editing { editBar } else { header }
            Group {
                if let folder = openFolder {
                    VStack(spacing: 0) {
                        Button { path.removeLast() } label: {
                            Label(folder.name, systemImage: "chevron.left").font(.headline)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
                        .accessibilityLabel("\(folder.name) 폴더 닫기")
                        .padding(.horizontal, 16)
                        grid(folder)
                    }
                } else {
                    TabView(selection: $page) {
                        ForEach(topPages) { grid($0).tag(Optional($0.id)) }
                    }
                    .tabViewStyle(.page(indexDisplayMode: topPages.count > 1 ? .always : .never))
                }
            }
            .opacity(connected ? 1 : 0.45)
        }
        .overlay(alignment: .bottom) {
            if let notice = session.notice {
                Text(notice).padding(.horizontal, 18).padding(.vertical, 12)
                    .background(.red.opacity(0.9), in: Capsule()).padding(.bottom, 24)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .onAppear { UIApplication.shared.isIdleTimerDisabled = keepAwake }
        .onChange(of: keepAwake) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
        .onChange(of: layout) { old, new in
            let ids = Set(new.pages.map(\.id))
            path.removeAll { !ids.contains($0) }
            if let page, !ids.contains(page) { self.page = topPages.first?.id }
            // 방금 만든 페이지로 옮겨 간다.
            if naming == nil, editing, let made = new.pages.last(where: { p in
                p.isFolder != true && !old.pages.contains { $0.id == p.id }
            }) { path = []; page = made.id }
        }
        .onChange(of: connected) { _, on in if !on { editing = false; adding = false; selected = nil } }
        .sheet(isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } })) {
            if let button = layout.pages.flatMap(\.buttons).first(where: { $0.id == selected }) {
                ButtonEditor(button: button, layout: layout, edit: session.edit) { path.append($0) }
            }
        }
        .sheet(isPresented: $adding) {
            if let page = currentPage { AddSheet(client: client, page: page.id, edit: session.edit) }
        }
        .sheet(isPresented: $showingSlots) { SubscribeSheet(store: session.store, layout: layout) }
        .sheet(isPresented: $helping) { HelpSheet() }
        .manageSubscriptionsSheet(isPresented: $managing)
        .alert(naming == .newPage ? "새 페이지" : "페이지 이름", isPresented: Binding(
            get: { naming != nil }, set: { if !$0 { naming = nil } })) {
            TextField("이름", text: $name)
            Button("취소", role: .cancel) {}
            Button("확인", action: submitName).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .alert("폴더 안의 버튼도 모두 삭제돼요", isPresented: Binding(
            get: { deletingFolder != nil }, set: { if !$0 { deletingFolder = nil } }), presenting: deletingFolder) { folder in
            Button("취소", role: .cancel) {}
            Button("삭제", role: .destructive) { session.edit(.remove(button: folder.id)) }
        }
        .alert("이 페이지와 안의 버튼을 모두 삭제할까요?", isPresented: Binding(
            get: { deletingPage != nil }, set: { if !$0 { deletingPage = nil } }), presenting: deletingPage) { id in
            Button("취소", role: .cancel) {}
            Button("삭제", role: .destructive) { session.edit(.removePage(page: id)) }
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .confirmationDialog("이 맥의 등록을 지울까요?", isPresented: $confirmForget, titleVisibility: .visible) {
            Button("등록 지우기", role: .destructive) { session.forgetMac() }
        } message: {
            Text("다시 쓰려면 QR 코드를 새로 찍어야 해요.")
        }
    }

    /// 막대는 한 줄을 다 쓰므로, 막대 앞뒤로 나눠서 놓는다.
    private enum Block: Identifiable {
        case keys([DeckLayout.Button])
        case bar(DeckLayout.Button)
        var id: String {
            switch self {
            case .keys(let buttons): return "keys-" + (buttons.first?.id.uuidString ?? "")
            case .bar(let button): return button.id.uuidString
            }
        }
    }

    private func blocks(_ page: DeckLayout.Page) -> [Block] {
        var result: [Block] = [], keys: [DeckLayout.Button] = []
        for button in page.buttons {
            guard button.slider == true else { keys.append(button); continue }
            if !keys.isEmpty { result.append(.keys(keys)); keys = [] }
            result.append(.bar(button))
        }
        return result + [.keys(keys)] // 맨 뒤에는 늘 추가 칸이 있다.
    }

    private func grid(_ page: DeckLayout.Page) -> some View {
        let blocks = blocks(page)
        return ScrollView {
            VStack(spacing: 14) {
                ForEach(blocks) { block in
                    switch block {
                    case .bar(let button): cell(button, page)
                    case .keys(let buttons):
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: height == .compact ? 5 : 3),
                                  spacing: 14) {
                            ForEach(buttons) { cell($0, page) }
                            if block.id == blocks.last?.id {
                                AddKey(layout: layout, add: { if layout.isFull { showingSlots = true } else { adding = true } }) {
                                    session.edit(.move(button: $0, page: page.id, target: nil))
                                }
                                .disabled(!connected)
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .accessibilityLabel(page.name)
    }

    private func cell(_ button: DeckLayout.Button, _ page: DeckLayout.Page) -> some View {
        KeyCell(button: button, editing: editing, remove: { remove(button) }) {
            session.edit(.move(button: $0, page: page.id, target: button.id))
        } content: {
            if button.slider == true {
                SliderBar(button: button, value: client.levels[button.id], failed: session.failedButton == button.id, editing: editing) {
                    client.slide(button.id, to: $0)
                } tap: {
                    if editing { selected = button.id } else { showingSlots = true }
                }
            } else { key(button) }
        }
    }

    private func key(_ button: DeckLayout.Button) -> DeckKey {
        DeckKey(button: button, active: !editing && client.active.contains(button.id),
                dimmed: !editing && client.unavailable.contains(button.id),
                failed: session.failedButton == button.id, editing: editing) {
            if editing { selected = button.id }
            else if button.locked == true { showingSlots = true }
            else if let folder = button.opens { path.append(folder) }
            else { session.press(button.id) }
        }
    }

    private func remove(_ button: DeckLayout.Button) {
        // 폴더는 안의 버튼까지 사라지므로 한 번 묻는다. 나머지는 되돌리기로 살릴 수 있다.
        if button.opens != nil { deletingFolder = button } else { session.edit(.remove(button: button.id)) }
    }

    private func submitName() {
        switch naming {
        case .newPage: session.edit(.addPage(name: name))
        case .page: if let id = currentPage?.id { session.edit(.renamePage(page: id, name: name)) }
        case nil: break
        }
    }

    private var editBar: some View {
        HStack(spacing: 4) {
            Button { session.edit(.undo) } label: {
                Image(systemName: "arrow.uturn.backward").frame(width: 44, height: 44)
            }
            .accessibilityLabel("마지막 변경 되돌리기")
            Menu {
                Button("새 페이지", systemImage: "plus.square") { name = ""; naming = .newPage }
                if openFolder == nil {
                    Button("페이지 이름 바꾸기", systemImage: "pencil") { name = currentPage?.name ?? ""; naming = .page }
                    Button("이 페이지 삭제", systemImage: "trash", role: .destructive) { deletingPage = currentPage?.id }
                        .disabled(topPages.count < 2)
                }
            } label: {
                Label(currentPage?.name ?? "", systemImage: "square.grid.3x2").lineLimit(1).frame(minHeight: 44)
            }
            Spacer()
            Button("완료") { editing = false }.font(.headline).frame(minHeight: 44)
        }
        .padding(.horizontal, 16)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: connected ? "checkmark.circle.fill" : "wifi.exclamationmark")
                .foregroundStyle(connected ? .green : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(client.mac?.name ?? "").font(.headline).lineLimit(1)
                if !connected { Text(status).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Button { editing = true } label: {
                Image(systemName: "pencil").font(.title3).frame(width: 44, height: 44)
            }
            .disabled(!connected)
            .accessibilityLabel("버튼판 편집")
            Menu {
                Toggle("화면 켜 두기", isOn: $keepAwake)
                if layout.isFull { Button("칸 늘리기", systemImage: "square.grid.3x2") { showingSlots = true } }
                Button("구독 관리", systemImage: "creditcard") { managing = true }
                Button("도움말", systemImage: "questionmark.circle") { helping = true }
                Button("QR 다시 찍기", systemImage: "qrcode.viewfinder", action: rescan)
                Button("이 맥 등록 지우기", systemImage: "trash", role: .destructive) { confirmForget = true }
            } label: {
                Image(systemName: "gearshape").font(.title3).frame(width: 44, height: 44)
            }
            .accessibilityLabel("설정")
        }
        .padding(.horizontal, 16)
    }

    private var status: String {
        if case .stopped(let reason) = client.phase { return reason }
        if client.refused { return "맥에서 연결이 해제됐을 수 있어요. 설정에서 QR을 다시 찍어 주세요" }
        return "맥을 찾는 중 · 같은 Wi-Fi인지 확인해 주세요"
    }
}

struct DeckKey: View {
    let button: DeckLayout.Button
    let active: Bool
    let dimmed: Bool
    let failed: Bool
    var editing = false
    let press: () -> Void

    @State private var holding = false

    var body: some View {
        if button.hold == true && !editing && button.locked != true {
            // 0.6초 동안 테두리가 차오르면 실행한다.
            face(pressed: holding)
                .overlay {
                    RoundedRectangle(cornerRadius: 18).trim(from: 0, to: holding ? 1 : 0)
                        .stroke(.white, lineWidth: 3)
                        .animation(holding ? .linear(duration: 0.6) : .easeOut(duration: 0.15), value: holding)
                }
                .onLongPressGesture(minimumDuration: 0.6, perform: press) { holding = $0 }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(button.title)
                .accessibilityValue(spoken)
                .accessibilityHint("길게 눌러 실행")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(.default, press)
        } else {
            Button(action: press) { face(pressed: false) }
                .buttonStyle(KeyStyle())
                .accessibilityLabel(button.title)
                .accessibilityValue(spoken)
                .accessibilityHint(editing ? "이름과 색 바꾸기" : button.opens == nil ? "" : "폴더 열기")
        }
    }

    /// 맥에서 상태를 받은 동안에만 보여 준다.
    private var state: String? {
        guard !dimmed, !editing, let labels = button.stateLabels, labels.count == 2 else { return nil }
        return labels[active ? 1 : 0]
    }
    private var alerting: Bool { active && button.alertWhenOn == true }
    private var spoken: String { button.locked == true ? "구독하면 쓸 수 있는 칸" : dimmed ? "지금은 쓸 수 없음" : state ?? (active ? "실행 중" : "") }

    private func face(pressed: Bool) -> some View {
        VStack(spacing: 8) {
            icon.frame(width: 52, height: 52)
            if let state { Text(state).font(.caption2.weight(.bold)).opacity(0.85) }
            Text(button.title).font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity).padding(.vertical, 16)
        .opacity(dimmed || button.locked == true ? 0.35 : 1)
        .background(alerting ? Color(red: 0.7, green: 0.13, blue: 0.13) : Color(hex: button.color) ?? Color(white: 0.13), in: RoundedRectangle(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(failed ? Color.red : Color.white.opacity(0.08), lineWidth: failed ? 3 : 1)
        }
        .overlay(alignment: .topTrailing) {
            if failed {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red).padding(8)
            } else if button.locked == true {
                Image(systemName: "lock.fill").font(.caption).padding(10)
            } else if active && button.stateLabels == nil {
                Circle().fill(.green).frame(width: 8, height: 8).padding(10)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 18))
        .scaleEffect(pressed ? 0.95 : 1)
    }

    @ViewBuilder private var icon: some View {
        if let data = button.iconPNG, let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFit()
        } else {
            Image(systemName: button.symbol).font(.system(size: 32))
        }
    }
}

private struct KeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .brightness(configuration.isPressed ? 0.12 : 0)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}
