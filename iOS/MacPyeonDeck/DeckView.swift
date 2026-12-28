import DeckCore
import DeckLink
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

    private var topPages: [DeckLayout.Page] { layout.pages.filter { $0.isFolder != true } }
    private var openFolder: DeckLayout.Page? { path.last.flatMap { id in layout.pages.first { $0.id == id } } }
    private var connected: Bool { client.phase == .connected }

    var body: some View {
        VStack(spacing: 8) {
            header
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
        .onChange(of: layout) { _, new in
            let ids = Set(new.pages.map(\.id))
            path.removeAll { !ids.contains($0) }
            if let page, !ids.contains(page) { self.page = topPages.first?.id }
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .confirmationDialog("이 맥의 등록을 지울까요?", isPresented: $confirmForget, titleVisibility: .visible) {
            Button("등록 지우기", role: .destructive) { session.forgetMac() }
        } message: {
            Text("다시 쓰려면 QR 코드를 새로 찍어야 해요.")
        }
    }

    private func grid(_ page: DeckLayout.Page) -> some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: height == .compact ? 5 : 3),
                      spacing: 14) {
                ForEach(page.buttons) { button in
                    DeckKey(button: button, active: client.active.contains(button.id),
                            dimmed: client.unavailable.contains(button.id),
                            failed: session.failedButton == button.id) {
                        if let folder = button.opens { path.append(folder) } else { session.press(button.id) }
                    }
                }
            }
            .padding(16)
            if page.buttons.isEmpty {
                Text("맥의 ‘버튼판 편집’에서 버튼을 추가해 주세요").foregroundStyle(.secondary).padding(.top, 60)
            }
        }
        .accessibilityLabel(page.name)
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
            Menu {
                Toggle("화면 켜 두기", isOn: $keepAwake)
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
        return "맥을 찾는 중 · 같은 Wi-Fi인지 확인해 주세요"
    }
}

struct DeckKey: View {
    let button: DeckLayout.Button
    let active: Bool
    let dimmed: Bool
    let failed: Bool
    let press: () -> Void

    @State private var holding = false

    var body: some View {
        if button.hold == true {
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
                .accessibilityHint(button.opens == nil ? "" : "폴더 열기")
        }
    }

    /// 맥에서 상태를 받은 동안에만 보여 준다.
    private var state: String? {
        guard !dimmed, let labels = button.stateLabels, labels.count == 2 else { return nil }
        return labels[active ? 1 : 0]
    }
    private var alerting: Bool { active && button.alertWhenOn == true }
    private var spoken: String { dimmed ? "지금은 쓸 수 없음" : state ?? (active ? "실행 중" : "") }

    private func face(pressed: Bool) -> some View {
        VStack(spacing: 8) {
            icon.frame(width: 52, height: 52)
            if let state { Text(state).font(.caption2.weight(.bold)).opacity(0.85) }
            Text(button.title).font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity).padding(.vertical, 16)
        .opacity(dimmed ? 0.35 : 1)
        .background(alerting ? Color(red: 0.7, green: 0.13, blue: 0.13) : Color(hex: button.color) ?? Color(white: 0.13), in: RoundedRectangle(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(failed ? Color.red : Color.white.opacity(0.08), lineWidth: failed ? 3 : 1)
        }
        .overlay(alignment: .topTrailing) {
            if failed {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red).padding(8)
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

private extension Color {
    init?(hex: String?) {
        guard let hex, hex.count == 6, let v = UInt32(hex, radix: 16) else { return nil }
        self.init(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }
}
