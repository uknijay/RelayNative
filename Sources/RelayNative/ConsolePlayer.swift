import SwiftUI
import WebKit
import RelayCore

private struct VideoSurface: NSViewRepresentable {
    let peer: MediaPeer
    func makeNSView(context: Context) -> WKWebView { peer.surface }
    func updateNSView(_ view: WKWebView, context: Context) {}
}

@MainActor
private final class ConsoleSession: ObservableObject {
    @Published var status = "Sign in to list consoles linked to your Xbox account."
    @Published var code = ""
    @Published var consoles: [XHomeConsole] = []
    @Published var peer: MediaPeer?
    @Published var busy = false
    private var task: Task<Void,Never>?
    private var service: XHomeService?

    func reset() {
        task?.cancel()
        task = nil
        busy = false
        consoles = []
        peer = nil
        service = nil
        code = ""
        status = "Signed out locally."
    }

    func signIn(_ id: UUID) {
        reset()
        busy = true
        status = "Contacting Microsoft…"
        task = Task {
            do {
                let api = try await DeviceLogin(clientID:id).signIn { [weak self] value in
                    await self?.display(value)
                }
                try Task.checkCancellation()
                code = ""
                status = "Checking your consoles…"
                let list = try await api.discover()
                try Task.checkCancellation()
                service = api
                consoles = list
                status = list.isEmpty ? "No consoles returned. Check Xbox remote features." : "Choose a console."
            } catch {
                guard !Task.isCancelled else { return }
                code = ""
                if let failure = error as? XboxExchangeError {
                    status = "Xbox authorization failed (\(failure)). Check the application’s Xbox access."
                } else if error is XHomeError {
                    status = "Xbox sign-in completed, but console discovery failed."
                } else if let failure = error as? LoginFailure {
                    status = "Microsoft sign-in failed (\(failure)). Check the registration and try again."
                } else { status = "Could not reach the sign-in service." }
            }
            busy = false
        }
    }
    private func display(_ value: String) {
        guard !Task.isCancelled else { return }
        code = value
        status = "Enter this code only on Microsoft’s device sign-in page. Check the app name before approving."
    }
    func play(_ console: XHomeConsole) {
        guard let service, !busy else { return }
        let receiver = MediaPeer()
        peer = receiver
        busy = true
        status = "Experimental session · \(console.name)"
        task = Task {
            do {
                try await service.play(consoleID: console.id,peer: receiver)
                guard !Task.isCancelled else { return }
                status = "Session ended."
            } catch {
                guard !Task.isCancelled else { return }
                status = error is LoginFailure ? "Microsoft declined the console transfer request." : "Could not complete the console session."
            }
            busy = false
            peer = nil
        }
    }
}

struct ConsolePlayer: View {
    @StateObject private var session = ConsoleSession()
    @State private var clientID = Bundle.main.object(forInfoDictionaryKey: "RelayClientID") as? String ?? ""
    var body: some View {
        VStack(spacing:18) {
            HStack {
                Label("Relay · Direct",systemImage:"gamecontroller.fill").font(.title2.bold())
                Spacer()
                if session.busy || !session.consoles.isEmpty {
                    Button(session.busy ? "Cancel and sign out" : "Sign out") { session.reset() }
                }
            }
            Text(session.status).foregroundStyle(.secondary)
            if let peer = session.peer {
                VideoSurface(peer:peer)
            } else if !session.code.isEmpty {
                Text(session.code).font(.largeTitle.monospaced()).textSelection(.enabled)
                Link("Open Microsoft device sign-in",destination:URL(string:"https://www.microsoft.com/devicelogin")!)
            } else if session.busy {
                ProgressView()
            } else if session.consoles.isEmpty {
                if Bundle.main.object(forInfoDictionaryKey: "RelayClientID") == nil {
                    TextField("Public application ID (UUID)",text:$clientID).frame(maxWidth:360)
                }
                Button("Sign in with Microsoft") {
                    if let id = UUID(uuidString:clientID) { session.signIn(id) }
                }.disabled(UUID(uuidString:clientID) == nil).buttonStyle(.borderedProminent)
                Text("Developer preview · Check that Microsoft shows the expected app before approving.").font(.caption)
            } else {
                ForEach(session.consoles) { console in
                    Button("Connect to " + console.name) { session.play(console) }
                }
            }
        }.padding(24).frame(minWidth:750,minHeight:450).onDisappear { session.reset() }
    }
}
