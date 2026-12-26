import AppKit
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
    @Published private(set) var service: XHomeService?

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

    func forget(_ id: UUID) {
        reset()
        do { try LoginStore(id:id).forget(); status = "Saved sign-in removed." }
        catch { status = "Could not remove the saved sign-in from Keychain." }
    }

    func disconnect() {
        task?.cancel()
        peer = nil
        busy = false
        status = "Choose a console."
    }

    func signIn(_ id: UUID, remember: Bool, resume: Bool = false) {
        reset()
        busy = true
        status = "Contacting Microsoft…"
        task = Task {
            do {
                let store = LoginStore(id:id)
                let saved = resume ? try store.read() : nil
                let save: @Sendable (String) throws -> Void = { token in try store.save(token) }
                let api = try await DeviceLogin(clientID:id).signIn(saved:saved, save:remember ? save : nil) { [weak self] value in
                    await self?.display(value)
                }
                try Task.checkCancellation()
                code = ""
                service = api
                await loadList(api)
            } catch {
                guard !Task.isCancelled else { return }
                code = ""
                if error is LoginStore.Failure {
                    status = "Keychain sign-in unavailable. Sign in with Microsoft to continue."
                } else if let failure = error as? XboxExchangeError {
                    status = "Xbox authorization failed (\(failure)). Check the application’s Xbox access."
                } else if let failure = error as? XHomeError {
                    status = "Could not initialize the Xbox region (\(failure))."
                } else if let failure = error as? LoginFailure {
                    status = "Microsoft sign-in failed (\(failure)). Check the registration and try again."
                } else { status = "Could not reach the sign-in service." }
            }
            busy = false
        }
    }
    func retry() {
        guard let service, !busy else { return }
        busy = true
        task = Task {
            await loadList(service)
            if !Task.isCancelled { busy = false }
        }
    }
    private func loadList(_ api: XHomeService) async {
        status = "Checking your consoles…"
        do {
            let list = try await api.discover()
            try Task.checkCancellation()
            consoles = list
            status = list.isEmpty ? "No consoles returned. Check Xbox remote features." : "Choose a console."
        } catch {
            guard !Task.isCancelled else { return }
            let detail = (error as? XHomeError).map { String(describing: $0) } ?? "network error"
            status = "Console lookup failed (\(detail)). Retry or sign out."
        }
    }
    private func display(_ value: String) {
        guard !Task.isCancelled else { return }
        code = value
        status = "Enter this code only on Microsoft’s device sign-in page. Check the app name before approving."
    }
    func play(_ console: XHomeConsole, retrying: Bool = false) {
        guard let service, !busy else { return }
        let receiver = MediaPeer()
        let log = SessionLog()
        receiver.report = log.write
        log.write("session started")
        receiver.onStats = { [weak self] summary in self?.status = summary }
        peer = receiver
        busy = true
        status = retrying ? "Reconnecting to \(console.name)…" : "Connecting to \(console.name)…"
        task = Task {
            do {
                try await service.play(consoleID: console.id,peer: receiver, report: log.write)
                guard !Task.isCancelled else { return }
                log.write("session ended")
                status = "Session ended."
            } catch {
                guard !Task.isCancelled else { return }
                log.write("session failed")
                if let failure = error as? XHomeError {
                    status = "Xbox session failed (\(failure))."
                } else if let failure = error as? ProvisionError {
                    status = "Console provisioning failed (\(failure))."
                } else if let failure = error as? MediaPeer.Failure {
                    if !retrying, failure == .disconnected || failure == .timeout {
                        log.write("retrying after media failure")
                        busy = false
                        peer = nil
                        play(console,retrying:true)
                        return
                    }
                    status = "Media connection failed (\(failure))."
                } else {
                    status = error is LoginFailure ? "Microsoft declined the console transfer request." : "Could not complete the console session."
                }
            }
            busy = false
            peer = nil
        }
    }
}

struct ConsolePlayer: View {
    @State private var fullscreen = false
    private var immersive: Bool { fullscreen && session.peer != nil }

    private func togglePlayer() {
        guard let window = session.peer?.surface.window else { return }
        window.collectionBehavior.remove([.fullScreenNone, .fullScreenAuxiliary])
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.toggleFullScreen(nil)
    }

    @State private var remember = false
    @StateObject private var session = ConsoleSession()
    @State private var clientID = Bundle.main.object(forInfoDictionaryKey: "RelayClientID") as? String ?? ""
    var body: some View {
        VStack(spacing:18) {
            if !immersive {
            HStack {
                Image("Relay").resizable().frame(width:42,height:42).accessibilityHidden(true)
                Text("Relay Direct").font(.title2.bold())
                Spacer()
                if session.peer != nil {
                    Button {
                        togglePlayer()
                    } label: {
                        Label("Toggle Full Screen",systemImage:"arrow.up.left.and.arrow.down.right")
                            .labelStyle(.iconOnly)
                    }
                    .help("Enter or exit full screen")
                    Button("Disconnect") { session.disconnect() }
                } else if session.busy || session.service != nil {
                    Button(session.busy ? "Cancel" : "Sign out") {
                        if !session.busy, let id = UUID(uuidString:clientID) { session.forget(id) }
                        else { session.reset() }
                    }
                }
            }
            Text(session.status).monospacedDigit().foregroundStyle(.secondary)
            }
            if let peer = session.peer {
                VideoSurface(peer:peer).id(ObjectIdentifier(peer))
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                    .ignoresSafeArea(edges: immersive ? .all : [])
                    .onExitCommand { if immersive { togglePlayer() } }
            } else if !session.code.isEmpty {
                Text(session.code).font(.largeTitle.monospaced()).textSelection(.enabled)
                Link("Open Microsoft device sign-in",destination:URL(string:"https://www.microsoft.com/link")!)
            } else if session.busy {
                ProgressView()
            } else if session.service != nil && session.consoles.isEmpty {
                Button("Retry console lookup") { session.retry() }
            } else if session.consoles.isEmpty {
                if Bundle.main.object(forInfoDictionaryKey: "RelayClientID") == nil {
                    TextField("Public application ID (UUID)",text:$clientID).frame(maxWidth:360)
                }
                Toggle("Save sign-in in this Mac’s Keychain",isOn:$remember).fixedSize()
                if let id = UUID(uuidString:clientID) {
                    HStack {
                        Button("Use saved sign-in") { session.signIn(id,remember:true,resume:true) }
                        Button("Forget saved sign-in") { session.forget(id) }
                    }
                }
                Button("Sign in with Microsoft") {
                    if let id = UUID(uuidString:clientID) { session.signIn(id,remember:remember) }
                }.disabled(UUID(uuidString:clientID) == nil).buttonStyle(.borderedProminent)
                Text("Developer preview · Check that Microsoft shows the expected app before approving.").font(.caption)
            } else {
                ScrollView {
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:180),spacing:16)],spacing:16) {
                        ForEach(session.consoles) { console in
                            Button {
                                session.play(console)
                            } label: {
                                ConsoleTile(console:console)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Connect to " + console.name)
                            .help(console.name)
                        }
                    }.padding(4)
                }
            }
        }
        .padding(immersive ? 0 : 24)
        .frame(minWidth:750,minHeight:450)
        .background(immersive ? Color.black : Color.clear)
        .onReceive(NotificationCenter.default.publisher(for:NSWindow.didEnterFullScreenNotification)) { event in
            guard let window = event.object as? NSWindow, window === session.peer?.surface.window else { return }
            fullscreen = true
        }
        .onReceive(NotificationCenter.default.publisher(for:NSWindow.didExitFullScreenNotification)) { event in
            guard let window = event.object as? NSWindow, window === session.peer?.surface.window else { return }
            fullscreen = false
        }
        .onChange(of:session.peer) { peer in
            if peer == nil { fullscreen = false }
        }
        .onDisappear { session.reset() }
    }
}
