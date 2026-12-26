import SwiftUI
import Charts
import RelayCore

@main
struct RelayNativeApp: App {
    var body: some Scene {
        Window("Relay Native", id: "main") {
            Lab().frame(minWidth: 690, minHeight: 520)
        }.defaultSize(width: 800, height: 580).windowStyle(.hiddenTitleBar)
        Window("Relay Direct", id: "direct") {
            ConsolePlayer()
        }.defaultSize(width: 1100, height: 680)
        Window("Xbox Remote Play", id: "play") {
            RemotePlay()
        }.defaultSize(width: 1200, height: 780)
    }
}

struct Lab: View {
    @Environment(\.openWindow) private var openWindow
    @AppStorage("didShowEthernetGuide") private var didShowGuide = false
    @State private var showGuide = false
    @State private var ip = ""
    @State private var consoles: [Console] = []
    @State private var busy = false
    @State private var status = "Find an Xbox on this network or enter its local IP address."
    @State private var report: LinkReport?
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            ZStack(alignment: .leading) {
                LinearGradient(colors: [Color(red:0.01,green:0.12,blue:0.11), Color(red:0.01,green:0.41,blue:0.23)], startPoint:.leading,endPoint:.trailing)
                Canvas { context, size in
                    for i in 0..<18 {
                        let x = size.width - CGFloat(i)*13
                        var path = Path()
                        path.move(to: CGPoint(x:x-110,y:size.height+10))
                        path.addCurve(to:CGPoint(x:x+80,y:-10),control1: CGPoint(x:x+20,y:110),control2: CGPoint(x:x-110,y:20))
                        context.stroke(path,with:.color(.mint.opacity(0.35)),lineWidth: 3)
                    }
                }.accessibilityHidden(true)
                HStack(spacing:14) {
                    Image("Relay").resizable().frame(width:98,height:98).accessibilityHidden(true)
                    VStack(alignment:.leading,spacing:6) {
                    Text("Relay Native").font(.headline).foregroundStyle(.mint)
                    Text("Console connection").font(.system(size:32,weight:.semibold))
                    Text("Check the route from this Mac to your Xbox.").font(.body)
                    }
                }.foregroundStyle(.white).padding(20)
            }.frame(height:150).clipShape(RoundedRectangle(cornerRadius:22))
            HStack {
                Button("Ethernet setup") { showGuide = true }
                TextField("Xbox IPv4 address",text:$ip).textFieldStyle(.roundedBorder)
                    .onChange(of:ip) { _ in report = nil }
                if !consoles.isEmpty {
                    Menu("Consoles") { ForEach(consoles) { c in Button("\(c.name) · \(c.address)") { ip = c.address } } }
                        .fixedSize()
                }
                Button("Find Xbox") { scan() }
                Button("Test connection") { test() }.buttonStyle(.borderedProminent).tint(Color(red:0.02,green:0.43,blue:0.23))
                    .disabled(!LinkProbe.local(ip)).keyboardShortcut(.defaultAction)
            }.controlSize(.large).disabled(busy)
            HStack {
                if busy { ProgressView().controlSize(.small) }
                Text(status).foregroundStyle(.secondary)
            }
            if let r = report {
                HStack {
                    metric("Interface",r.interface)
                    metric("Median",ms(r.median))
                    metric("95th percentile",ms(r.p95))
                    metric("Missed replies","\(r.missing) / \(r.sent)")
                }
                if !r.values.isEmpty {
                    Chart(Array(r.values.enumerated()),id:\.offset) { item in
                        BarMark(x:.value("Reply",item.offset+1),y:.value("Round trip in ms",item.element))
                            .foregroundStyle(.green.gradient).cornerRadius(3)
                    }.chartXAxis(.hidden).frame(minHeight:65)
                }
            } else {
                VStack(spacing:10) {
                    Image(systemName:"point.3.connected.trianglepath.dotted").font(.largeTitle).foregroundStyle(.green)
                    Text(busy ? "Checking the local network…" : "Ready for a local test").font(.headline)
                }.frame(maxWidth:.infinity,maxHeight:.infinity).background(.regularMaterial,in:RoundedRectangle(cornerRadius:16))
            }
            HStack {
                Text("Round-trip time excludes decoding, display and controller delay.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Direct · Preview") { openWindow(id: "direct") }
                Button { openWindow(id: "play") } label: {
                    Label("Xbox Remote Play · Web", systemImage: "play.fill")
                }.controlSize(.large).buttonStyle(.borderedProminent).tint(Color(red:0.02,green:0.43,blue:0.23))
            }
        }.padding(28)
        .onAppear {
            if !didShowGuide { showGuide = true }
        }
        .sheet(isPresented:$showGuide,onDismiss:{ didShowGuide = true }) {
            EthernetGuide()
        }
    }
    func ms(_ value: Double?) -> String { value.map { String(format:"%.1f ms",$0) } ?? "—" }
    func metric(_ label:String,_ value:String) -> some View {
        VStack(alignment:.leading,spacing:6) {
            Text(label).foregroundStyle(.secondary)
            Text(value).font(.title2.monospacedDigit())
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    func scan() {
        busy = true; report = nil; consoles = []; status = "Looking for consoles…"
        Task {
            defer { busy = false }
            do {
                consoles = try await Discovery.scan()
                if let first = consoles.first {
                    ip = first.address; status = "Found \(consoles.count) on this network. Check the address before testing."
                } else { status = "No replies. Enter the IP from your Xbox network settings." }
            } catch { status = error.localizedDescription }
        }
    }
    func test() {
        busy = true; report = nil; status = "Sending 20 pings over about 10 seconds…"
        Task {
            defer { busy = false }
            do {
                let r = try await LinkProbe.measure(ip)
                report = r
                status = r.values.isEmpty ? "No replies. The console may ignore ping." : "Round-trip time in milliseconds, one bar per reply."
            } catch { status = error.localizedDescription }
        }
    }
}
