import AppKit
import CoreImage.CIFilterBuiltins
import DeckCore
import ServiceManagement
import SwiftUI

final class PairingModel: ObservableObject {
    enum Step: Equatable { case code(String), setup(String?), expired }
    @Published var step: Step = .expired
    var renew: () -> Void = {}
    var close: () -> Void = {}
}

struct PairingView: View {
    @ObservedObject var model: PairingModel

    var body: some View {
        VStack(spacing: 16) {
            switch model.step {
            case .code(let text):
                Text("아이폰에서 맥편해덱을 열고 이 코드를 찍어 주세요").font(.headline)
                if let image = Self.qr(text) {
                    Image(nsImage: image).interpolation(.none).resizable()
                        .frame(width: 240, height: 240)
                        .padding(12).background(.white, in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityLabel("연결용 QR 코드")
                }
                Text("2분 동안 한 번만 쓸 수 있어요. 맥과 아이폰을 같은 Wi-Fi에 연결해 주세요.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            case .setup(let name):
                SetupView(newDevice: name, close: { model.close() })
            case .expired:
                Image(systemName: "clock.arrow.circlepath").font(.system(size: 56)).foregroundStyle(.secondary)
                Text("코드가 만료됐어요").font(.headline)
                Button("새 코드 만들기") { model.renew() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
        .frame(width: 420, height: 440)
    }

    private static func qr(_ text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let rep = NSCIImageRep(ciImage: output)
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }
}

/// 처음 연결한 뒤 필요한 것을 한 화면에서 끝낸다. 허용하면 바로 초록색으로 바뀐다.
private struct SetupView: View {
    let newDevice: String?
    let close: () -> Void
    @ObservedObject private var link = MacPyeonLink.shared
    @State private var trusted = AXIsProcessTrusted()
    @State private var login = SMAppService.mainApp.status == .enabled
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(newDevice.map { "\($0) 연결 완료" } ?? "설정 확인").font(.title2.bold())
            row(done: trusted, "손쉬운 사용", trusted ? "단축키와 문구 버튼을 쓸 수 있어요"
                : "단축키와 문구 버튼에만 필요해요. 열린 설정에서 맥편해덱을 켜 주세요.") {
                if !trusted { Button("허용하기", action: Self.askAccessibility) }
            }
            row(done: link.status == .connected, "맥편해 (선택)", link.status.text) {
                if link.status == .notInstalled {
                    Link("알아보기", destination: URL(string: "https://github.com/macpyeon/EasyMacKR")!)
                }
            }
            row(done: login, "로그인할 때 자동 실행", "맥을 켜면 아이폰이 바로 연결돼요") {
                Toggle("로그인할 때 자동 실행", isOn: Binding(get: { login }, set: setLogin)).labelsHidden().toggleStyle(.switch)
            }
            Spacer(minLength: 0)
            HStack {
                Text("볼륨, 재생, 앱 열기는 권한 없이도 돼요.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("완료", action: close).keyboardShortcut(.defaultAction)
            }
        }
        .onReceive(tick) { _ in trusted = AXIsProcessTrusted() }
        .onAppear {
            // 처음 연결했을 때는 누르지 않아도 바로 허용 창을 띄운다.
            if newDevice != nil && !trusted { Self.askAccessibility() }
        }
    }

    private func row(done: Bool, _ title: String, _ detail: String, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.title2)
                .foregroundStyle(done ? .green : .secondary).accessibilityLabel(done ? "완료" : "아직")
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            control()
        }
    }

    /// 시스템 허용 창을 띄운다. 이미 한 번 떴으면 다시 안 뜨므로 설정 화면도 연다.
    private static func askAccessibility() {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    private func setLogin(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {
            NSAlert(error: error).runModal()
        }
        login = SMAppService.mainApp.status == .enabled
    }
}
