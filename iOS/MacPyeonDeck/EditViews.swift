import DeckCore
import DeckLink
import SwiftUI

/// 버튼판의 버튼 하나. 길게 눌러 끌면 언제나 자리를 옮긴다.
/// 편집 중에는 누르면 바꾸기 화면이 열리고, 왼쪽 위 −로 삭제한다.
struct KeyCell: View {
    let key: DeckKey
    let remove: () -> Void
    let drop: (UUID) -> Void
    @State private var targeted = false

    private var button: DeckLayout.Button { key.button }

    var body: some View {
        movable
            .overlay {
                if targeted { RoundedRectangle(cornerRadius: 18).strokeBorder(.tint, lineWidth: 3) }
            }
            .dropDestination(for: String.self) { items, _ in
                guard let id = items.first.flatMap(UUID.init(uuidString:)), id != button.id else { return false }
                drop(id)
                return true
            } isTargeted: { targeted = $0 }
            .overlay(alignment: .topLeading) {
                if key.editing {
                    Button(action: remove) {
                        Image(systemName: "minus.circle.fill").font(.title2)
                            .symbolRenderingMode(.palette).foregroundStyle(.white, .red)
                            .frame(width: 44, height: 44)
                    }
                    .offset(x: -12, y: -12)
                    .accessibilityLabel("\(button.title) 삭제")
                }
            }
    }

    /// '길게 눌러 실행' 버튼은 꾹 누르기가 실행이라, 편집 중에만 옮긴다.
    @ViewBuilder private var movable: some View {
        if button.hold == true && !key.editing { key } else { key.draggable(button.id.uuidString) }
    }
}

/// 맨 뒤에 늘 있는 추가 칸. 칸을 다 쓰면 자물쇠로 바뀐다.
struct AddKey: View {
    let layout: DeckLayout
    let add: () -> Void
    let drop: (UUID) -> Void
    @State private var targeted = false

    var body: some View {
        Button(action: add) {
            VStack(spacing: 8) {
                Image(systemName: layout.isFull ? "lock.fill" : "plus").font(.title)
                Text(layout.isFull ? "칸 늘리기" : "추가").font(.footnote.weight(.medium))
                if let slots = layout.slots {
                    Text("\(layout.buttonCount)/\(slots)").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 112)
            .background {
                RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(targeted ? AnyShapeStyle(.tint) : AnyShapeStyle(.white.opacity(0.35)),
                                  style: .init(lineWidth: 2, dash: [6]))
            }
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .dropDestination(for: String.self) { items, _ in
            guard let id = items.first.flatMap(UUID.init(uuidString:)) else { return false }
            drop(id)
            return true
        } isTargeted: { targeted = $0 }
        .accessibilityLabel(layout.isFull ? "칸 늘리기" : "버튼 추가")
        .accessibilityValue(layout.slots.map { "\($0)칸 중 \(layout.buttonCount)칸 사용 중" } ?? "")
    }
}

/// 칸을 다 썼을 때의 안내. 결제를 넣으면 구매 버튼이 들어갈 자리.
struct SlotsSheet: View {
    let layout: DeckLayout
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let slots = layout.slots ?? 0
        VStack(spacing: 14) {
            Image(systemName: "square.grid.3x2.fill").font(.system(size: 44)).foregroundStyle(.tint)
            Text("무료 \(slots)칸을 모두 썼어요").font(.title2.bold())
            Text(layout.buttonCount > slots
                 ? "지금 있는 버튼 \(layout.buttonCount)개는 그대로 쓸 수 있어요. 새로 추가하려면 \(slots)개보다 적어야 해요."
                 : "연필 버튼을 눌러 안 쓰는 버튼을 지우면 새로 추가할 수 있어요.")
            Text("칸 늘리기는 준비 중이에요.").foregroundStyle(.secondary)
            Button("확인") { dismiss() }.buttonStyle(.borderedProminent).controlSize(.large).padding(.top, 8)
        }
        .multilineTextAlignment(.center)
        .padding(28)
        .presentationDetents([.medium, .large])
    }
}

/// 이름, 색, 페이지, 삭제.
struct ButtonEditor: View {
    let button: DeckLayout.Button
    let layout: DeckLayout
    let edit: (DeckEdit) -> Void
    let openFolder: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var confirmDelete = false

    static let colors = ["C0392B", "D35400", "B7950B", "1E8449", "117A8B", "2459B3", "6C3FB5", "AD3C78"]

    private var pageID: UUID? { layout.pages.first { $0.buttons.contains { $0.id == button.id } }?.id }

    var body: some View {
        NavigationStack {
            Form {
                Section("이름") {
                    TextField("이름", text: $title).submitLabel(.done).onSubmit(saveTitle)
                }
                Section("배경색") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))], spacing: 8) {
                        swatch(nil)
                        ForEach(Self.colors, id: \.self) { swatch($0) }
                    }
                }
                Section {
                    if let folder = button.opens {
                        Button("폴더 열기", systemImage: "folder") { close(); openFolder(folder) }
                    }
                    Menu {
                        ForEach(layout.pages.filter { $0.id != pageID && $0.id != button.opens }) { page in
                            Button(page.name, systemImage: page.isFolder == true ? "folder" : "square.grid.3x2") {
                                edit(.move(button: button.id, page: page.id, target: nil))
                                dismiss()
                            }
                        }
                    } label: {
                        Label("다른 페이지나 폴더로 옮기기", systemImage: "arrow.right.square")
                    }
                    .disabled(layout.pages.count < 2)
                    Button("삭제", systemImage: "trash", role: .destructive) {
                        if button.opens != nil { confirmDelete = true } else { delete() }
                    }
                    .foregroundStyle(.red)
                } footer: {
                    Text("아이콘과 동작 내용(단축키·문구·주소)은 맥에서 바꿀 수 있어요.")
                }
            }
            .navigationTitle("버튼 바꾸기").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("완료", action: close) } }
            .confirmationDialog("폴더 안의 버튼도 모두 삭제돼요", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("폴더 삭제", role: .destructive, action: delete)
            }
        }
        .onAppear { title = button.title }
        .presentationDetents([.medium, .large])
    }

    private func saveTitle() {
        let new = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if new.isEmpty { title = button.title } else if new != button.title { edit(.rename(button: button.id, title: new)) }
    }

    private func close() { saveTitle(); dismiss() }
    private func delete() { edit(.remove(button: button.id)); dismiss() }

    private func swatch(_ hex: String?) -> some View {
        Button { edit(.recolor(button: button.id, color: hex)) } label: {
            Circle().fill(Color(hex: hex) ?? Color(white: 0.13)).frame(width: 34, height: 34)
                .overlay { Circle().strokeBorder(.white, lineWidth: button.color == hex ? 3 : 0.5) }
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(hex.flatMap { Self.colors.firstIndex(of: $0) }.map { "배경색 \($0 + 1)" } ?? "기본 배경색")
        .accessibilityAddTraits(button.color == hex ? .isSelected : [])
    }
}

/// 추가할 항목 고르기.
struct AddSheet: View {
    @ObservedObject var client: DeckClient
    let page: UUID
    let edit: (DeckEdit) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var address = ""
    @State private var folder = ""

    var body: some View {
        NavigationStack {
            List {
                if query.isEmpty {
                    Section("웹사이트") {
                        entry("주소 (예: naver.com)", text: $address, valid: WebAddress.url(from: address) != nil) {
                            .addWeb(address: address, page: page)
                        }
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                    Section("폴더") {
                        entry("새 폴더 이름", text: $folder, valid: !folder.trimmingCharacters(in: .whitespaces).isEmpty) {
                            .addFolder(name: folder, page: page)
                        }
                    }
                }
                if let catalog = client.catalog {
                    group("맥편해", .macPyeon, catalog)
                    group("맥 조작", .system, catalog)
                    group("앱", .app, catalog)
                } else {
                    HStack { Spacer(); ProgressView("맥의 앱 목록을 받는 중"); Spacer() }
                }
                Section {} footer: { Text("단축키, 문구, 파일, 단축어 버튼은 맥의 ‘버튼판 편집’에서 추가할 수 있어요.") }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "앱이나 기능 검색")
            .navigationTitle("버튼 추가").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } } }
        }
        .onAppear { client.loadCatalog() }
    }

    private func entry(_ prompt: String, text: Binding<String>, valid: Bool, _ change: @escaping () -> DeckEdit) -> some View {
        HStack {
            TextField(prompt, text: text).submitLabel(.done).onSubmit { if valid { finish(change()) } }
            Button("추가") { finish(change()) }.disabled(!valid)
        }
    }

    @ViewBuilder
    private func group(_ title: String, _ group: CatalogItem.Group, _ catalog: [CatalogItem]) -> some View {
        let items = catalog.filter { $0.group == group && (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)) }
        if !items.isEmpty {
            Section(title) {
                ForEach(items) { item in
                    Button { finish(.add(item: item.id, page: page)) } label: {
                        HStack(spacing: 12) {
                            Group {
                                if let data = item.iconPNG, let image = UIImage(data: data) {
                                    Image(uiImage: image).resizable().scaledToFit()
                                } else {
                                    Image(systemName: item.symbol)
                                }
                            }
                            .frame(width: 32, height: 32)
                            Text(item.title).foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "plus.circle.fill").foregroundStyle(.tint)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func finish(_ change: DeckEdit) {
        edit(change)
        dismiss()
    }
}

extension Color {
    init?(hex: String?) {
        guard let hex, hex.count == 6, let v = UInt32(hex, radix: 16) else { return nil }
        self.init(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }
}
