import AppKit
import CoreImage.CIFilterBuiltins
import DeckCore
import SwiftUI

final class PairingModel: ObservableObject {
    enum Step: Equatable { case code(String), connected(String), expired }
    @Published var step: Step = .expired
    var renew: () -> Void = {}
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
            case .connected(let name):
                Image(systemName: "checkmark.circle.fill").font(.system(size: 56)).foregroundStyle(.green)
                Text("\(name) 연결 완료").font(.headline)
            case .expired:
                Image(systemName: "clock.arrow.circlepath").font(.system(size: 56)).foregroundStyle(.secondary)
                Text("코드가 만료됐어요").font(.headline)
                Button("새 코드 만들기") { model.renew() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
        .frame(width: 360, height: 400)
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
