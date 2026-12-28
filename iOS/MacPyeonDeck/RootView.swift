import DeckCore
import DeckLink
import SwiftUI

struct RootView: View {
    @ObservedObject var session: Session
    @ObservedObject var client: DeckClient
    @State private var scanning = false

    var body: some View {
        Group {
            if client.mac != nil, let layout = client.layout {
                DeckView(session: session, client: client, layout: layout, rescan: { scanning = true })
            } else {
                welcome
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $scanning) {
            ScanView { code in
                scanning = false
                client.pair(code, deviceName: UIDevice.current.name)
            }
        }
    }

    private var welcome: some View {
        VStack(spacing: 20) {
            Image(systemName: "square.grid.3x2.fill").font(.system(size: 64)).foregroundStyle(.tint)
            Text("아이폰을 맥의 버튼판으로").font(.title2.bold())
            Text("맥에서 맥편해덱을 열고 ‘아이폰 연결하기’에 나온 QR 코드를 찍어 주세요.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
            switch client.phase {
            case .connecting: ProgressView("맥에 연결하는 중")
            case .stopped(let reason): Text(reason).foregroundStyle(.orange).multilineTextAlignment(.center)
            default: EmptyView()
            }
            Button { scanning = true } label: {
                Label("QR 코드 찍기", systemImage: "qrcode.viewfinder").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
        }
        .padding(32)
        .frame(maxWidth: 460)
    }
}
