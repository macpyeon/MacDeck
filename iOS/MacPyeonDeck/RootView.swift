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
                SetupGuide(client: client) { scanning = true }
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
}
