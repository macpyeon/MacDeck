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

    private var connected: Bool { client.phase == .connected }

    var body: some View {
        VStack(spacing: 8) {
            header
            TabView {
                ForEach(layout.pages) { page in
                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14),
                                                 count: height == .compact ? 5 : 3), spacing: 14) {
                            ForEach(page.buttons) { button in
                                DeckKey(button: button, active: client.active.contains(button.id),
                                        failed: session.failedButton == button.id) { session.press(button.id) }
                            }
                        }
                        .padding(16)
                    }
                    .accessibilityLabel(page.name)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: layout.pages.count > 1 ? .always : .never))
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
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .confirmationDialog("이 맥의 등록을 지울까요?", isPresented: $confirmForget, titleVisibility: .visible) {
            Button("등록 지우기", role: .destructive) { session.forgetMac() }
        } message: {
            Text("다시 쓰려면 QR 코드를 새로 찍어야 해요.")
        }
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
    let failed: Bool
    let press: () -> Void

    var body: some View {
        Button(action: press) {
            VStack(spacing: 8) {
                icon.frame(width: 52, height: 52)
                Text(button.title).font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 16)
            .background(Color(white: 0.13), in: RoundedRectangle(cornerRadius: 18))
            .overlay {
                RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(failed ? Color.red : Color.white.opacity(0.08), lineWidth: failed ? 3 : 1)
            }
            .overlay(alignment: .topTrailing) {
                if failed {
                    Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red).padding(8)
                } else if active {
                    Circle().fill(.green).frame(width: 8, height: 8).padding(10)
                }
            }
        }
        .buttonStyle(KeyStyle())
        .accessibilityLabel(button.title)
        .accessibilityValue(active ? "실행 중" : "")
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
