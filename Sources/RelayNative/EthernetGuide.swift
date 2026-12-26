import SwiftUI
import SystemConfiguration

struct EthernetGuide: View {
    @Environment(\.dismiss) private var dismiss
    @State private var expanded = false
    @State private var ports = [String]()
    @State private var connected = [String]()

    private func updatePorts() {
        var available = [String]()
        var linked = [String]()
        for port in SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? [] {
            guard SCNetworkInterfaceGetInterfaceType(port) as String? == kSCNetworkInterfaceTypeEthernet as String,
                  let name = SCNetworkInterfaceGetBSDName(port) as String?,
                  let title = SCNetworkInterfaceGetLocalizedDisplayName(port) as String?,
                  !title.hasPrefix("Thunderbolt Bridge") else { continue }
            available.append(title)
            let key = "State:/Network/Interface/\(name)/Link" as CFString
            let link = SCDynamicStoreCopyValue(nil,key) as? [String:Any]
            if link?["Active"] as? Bool == true { linked.append(title) }
        }
        ports = available
        connected = linked
    }

    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            HStack(spacing:16) {
                Image("Relay").resizable().frame(width:72,height:72).accessibilityHidden(true)
                VStack(alignment:.leading,spacing:4) {
                    Text(expanded ? "Connect your Xbox" : "Smoother play with Ethernet")
                        .font(.title.bold())
                    Text("Your Mac can stay on Wi-Fi.").foregroundStyle(.secondary)
                }
            }
            HStack(spacing:18) {
                Image(systemName:"wifi")
                Image(systemName:"arrow.right").font(.body)
                Image(systemName:"laptopcomputer")
                Image(systemName:"cable.connector.horizontal")
                Image(systemName:"gamecontroller.fill")
            }.font(.largeTitle).foregroundStyle(.mint)
                .frame(maxWidth:.infinity).padding(.vertical,22)
                .background(Color(red:0.02,green:0.20,blue:0.16),in:RoundedRectangle(cornerRadius:18))
                .accessibilityElement(children:.ignore).accessibilityLabel("Wi-Fi to Mac, Ethernet to Xbox")
            if expanded {
                step("1","Plug your Xbox directly into your Mac’s Ethernet port or USB Ethernet adapter. Keep the Mac connected to Wi-Fi.")
                step("2","In System Settings → General → Sharing, open Internet Sharing details. Share your connection from Wi-Fi to the Ethernet adapter connected to your Xbox.")
                step("3","Turn on Internet Sharing and confirm. On Xbox, check Settings → General → Network settings for a wired connection.")
                step("4","Return to Relay and choose Find Xbox, then Test connection. Look for the Ethernet or shared bridge interface. Start a fresh stream after switching networks.")
                Button("Open Sharing Settings") {
                    NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.Sharing-Settings.extension")!)
                }
            } else {
                Text("A direct cable can reduce lag and stutter when both devices use Wi-Fi. You can also connect both devices to your router with Ethernet.")
            }
            Label(connected.isEmpty ? (ports.isEmpty ? "No Ethernet adapter detected" : "Available adapters · " + ports.joined(separator:", ")) : "Active Ethernet · " + connected.joined(separator:", "),
                  systemImage:"network").font(.callout).foregroundStyle(.secondary)
            HStack {
                Button(expanded ? "Done" : "Continue without setup") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if expanded {
                    Link("Apple’s guide",destination:URL(string:"https://support.apple.com/guide/mac-help/mchlp1540/mac")!)
                } else {
                    Button("Set up Ethernet") { expanded = true }.buttonStyle(.borderedProminent)
                        .tint(Color(red:0.02,green:0.43,blue:0.23)).keyboardShortcut(.defaultAction)
                }
            }
        }.padding(28).frame(width:540).fixedSize(horizontal:false,vertical:true)
            .task {
                while !Task.isCancelled {
                    updatePorts()
                    do { try await Task.sleep(for:.seconds(2)) } catch { return }
                }
            }
    }

    private func step(_ number:String,_ text:String) -> some View {
        HStack(alignment:.top,spacing:12) {
            Text(number).bold().frame(width:23,height:23).background(.mint.opacity(0.18),in:Circle())
            Text(text).fixedSize(horizontal:false,vertical:true)
        }
    }
}
