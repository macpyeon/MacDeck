import DeckLink
import SwiftUI

enum MacApp {
    /// 맥 앱을 받는 곳. 손으로 칠 수도 있게 짧은 주소를 쓴다.
    static let url = URL(string: "https://github.com/macpyeon/MacDeck")!
    static let address = "github.com/macpyeon/MacDeck"
}

/// 등록된 맥이 없을 때 나오는 첫 화면. 맥 앱 설치부터 QR까지 순서대로 안내한다.
struct SetupGuide: View {
    @ObservedObject var client: DeckClient
    let scan: () -> Void
    @State private var helping = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("아이폰을 맥의 버튼판으로").font(.title.bold())
                    Text("처음 한 번만 연결하면, 다음부터는 앱을 열기만 하면 돼요.").foregroundStyle(.secondary)
                }
                step(1, "맥에 맥편해덱 설치", "버튼을 누르면 맥에서 대신 실행해 주는 작은 앱이에요. 무료예요.") {
                    ShareLink(item: MacApp.url) { Label("맥으로 주소 보내기", systemImage: "square.and.arrow.up") }
                        .buttonStyle(.bordered)
                    Text("AirDrop에서 내 맥을 고르면 맥에 받는 곳이 열려요. 맥에서 직접 열어도 돼요.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Text(MacApp.address).font(.footnote.monospaced()).textSelection(.enabled)
                }
                step(2, "맥에서 맥편해덱 열기", "처음 열면 QR 코드가 바로 나와요. 안 보이면 맥 화면 위쪽 메뉴 막대의 격자 아이콘을 누르고 ‘아이폰 연결하기’를 고르세요.") {}
                step(3, "QR 코드 찍기", "맥과 아이폰이 같은 Wi-Fi에 있어야 해요.") {}
                Button("연결이 안 되나요?") { helping = true }.font(.callout)
            }
            .padding(24)
            .frame(maxWidth: 520, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 12) {
                switch client.phase {
                case .connecting: ProgressView("맥에 연결하는 중")
                case .stopped(let reason): Text(reason).foregroundStyle(.orange).multilineTextAlignment(.center)
                default: EmptyView()
                }
                Button(action: scan) {
                    Label("QR 코드 찍기", systemImage: "qrcode.viewfinder").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
            }
            .padding(.horizontal, 24).padding(.vertical, 12)
            .frame(maxWidth: 520).frame(maxWidth: .infinity)
            .background(.bar)
        }
        .sheet(isPresented: $helping) { HelpSheet() }
    }

    private func step(_ number: Int, _ title: String, _ detail: String, @ViewBuilder _ more: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(number)").font(.headline).frame(width: 32, height: 32)
                .background(.tint, in: Circle()).foregroundStyle(.white).accessibilityLabel("\(number)단계")
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline).frame(minHeight: 32)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
                more()
            }
        }
    }
}

/// 설정 메뉴와 첫 화면에서 여는 도움말.
struct HelpSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("맥과 연결이 안 될 때") {
                    item("wifi", "같은 Wi-Fi인지 보기", "맥과 아이폰이 같은 공유기에 연결돼 있어야 해요. 회사나 카페 Wi-Fi는 기기끼리의 연결을 막기도 해요.")
                    item("menubar.rectangle", "맥에서 켜져 있는지 보기", "맥 화면 위쪽 메뉴 막대에 격자 아이콘이 있어야 해요. 없으면 응용 프로그램에서 맥편해덱을 여세요.")
                    item("network", "로컬 네트워크 허용", "아이폰 설정 › 맥편해덱에서 ‘로컬 네트워크’를 켜 주세요.")
                    Button("이 앱의 설정 열기") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
                    item("qrcode", "QR 코드 새로 만들기", "코드는 2분 동안 한 번만 쓸 수 있어요. 맥의 메뉴 막대 아이콘 › ‘아이폰 연결하기’에서 새로 나와요.")
                }
                Section("맥 앱") {
                    ShareLink(item: MacApp.url) { Label("맥으로 주소 보내기", systemImage: "square.and.arrow.up") }
                    item("questionmark.circle", "왜 맥에도 설치하나요?", "아이폰 앱만으로는 맥의 앱을 열거나 소리를 바꿀 수 없게 되어 있어요. 맥편해덱이 맥에서 버튼을 대신 눌러 줘요.")
                    item("power", "매번 켜야 하나요?", "맥의 메뉴 막대 아이콘에서 ‘로그인할 때 실행’을 켜 두면 맥을 켤 때 함께 켜져요.")
                }
                Section("버튼") {
                    item("hand.draw", "옮기기와 지우기", "꾹 눌러 끌면 자리를 옮기고, 연필을 누르면 지우거나 이름과 색을 바꿀 수 있어요.")
                    item("command", "단축키·문구·파일 버튼", "맥의 메뉴 막대 아이콘 › ‘버튼판 편집’에서 만들어요. 단축키와 문구는 맥에서 손쉬운 사용을 허용해야 해요.")
                    item("sun.max", "밝기 막대와 창 배치", "맥에 맥편해가 함께 설치돼 있으면 쓸 수 있어요.")
                }
            }
            .navigationTitle("도움말").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("완료") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
    }

    private func item(_ symbol: String, _ title: String, _ detail: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        } icon: { Image(systemName: symbol) }
        .accessibilityElement(children: .combine)
    }
}
