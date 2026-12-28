// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MacPyeonDeck",
    platforms: [.macOS(.v13), .iOS(.v17)],
    products: [
        .library(name: "DeckLink", targets: ["DeckCore", "DeckLink"]),
    ],
    targets: [
        // 버튼판·메시지 형식과 순수 규칙. UI·네트워크 없음.
        .target(name: "DeckCore"),
        // 아이폰과 맥이 함께 쓰는 암호화 연결.
        .target(name: "DeckLink", dependencies: ["DeckCore"]),
        // 맥 메뉴 막대 앱.
        .executableTarget(name: "MacPyeonDeck", dependencies: ["DeckCore", "DeckLink"]),
        // 아이폰 없이 연결을 시험하는 개발용 도구.
        .executableTarget(name: "deckprobe", dependencies: ["DeckCore", "DeckLink"]),
        .testTarget(name: "DeckTests", dependencies: ["DeckCore", "DeckLink"]),
    ]
)
