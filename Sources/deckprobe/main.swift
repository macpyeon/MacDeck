// 개발용: 아이폰 대신 맥 앱에 붙어 본다.
//   deckprobe '<QR 내용>' <누를 버튼 이름>
//   deckprobe serve   → 저장하지 않는 시험용 버튼판을 열고 QR 내용을 출력한다(아이폰 화면 테스트용).
// 실제 아이폰과 같은 DeckClient와 Bonjour 찾기를 쓴다.
import DeckCore
import DeckLink
import Foundation

let args = CommandLine.arguments
if args.count >= 2, args[1] == "serve" { serve(full: args.contains("full")) }
guard args.count == 3, let code = PairingCode(text: args[1]) else {
    print("사용법: deckprobe '<QR 내용>' <버튼 이름>")
    exit(2)
}

let client = DeckClient()
let started = Date()
var pressedAt: Date?
client.onLayout = { layout in
    guard pressedAt == nil else { return }
    let buttons = layout.pages.flatMap(\.buttons)
    print(String(format: "연결까지 %.0fms", Date().timeIntervalSince(started) * 1000))
    print("버튼:", buttons.map { "\($0.title)(\($0.iconPNG?.count ?? 0)B)" }.joined(separator: ", "))
    guard let target = buttons.first(where: { $0.title == args[2] }) else { print("버튼 없음"); exit(1) }
    pressedAt = Date()
    client.press(target.id)
}
client.onResult = { _, failure in
    print(String(format: "결과 %@ · 왕복 %.0fms", failure?.rawValue ?? "성공", Date().timeIntervalSince(pressedAt!) * 1000))
    // 실행 상태가 돌아오는 것까지 잠깐 본다.
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
        let names = client.layout?.pages.flatMap(\.buttons).filter { client.active.contains($0.id) }.map(\.title) ?? []
        print("실행 중:", names.joined(separator: ", "))
        exit(failure == nil ? 0 : 1)
    }
}
client.pair(code, deviceName: "deckprobe")
DispatchQueue.main.asyncAfter(deadline: .now() + 20) { print("시간 초과: \(client.phase)"); exit(1) }
dispatchMain()
