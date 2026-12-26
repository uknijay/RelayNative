# Relay Native

A Mac client project for connecting to your own Xbox. An independent Swift implementation, built for macOS 13 and newer. No Electron dependency or shared credentials with other apps.

**Two paths are under development.** Choose **Xbox Remote Play · Web** to open Microsoft's [Remote Play](https://www.xbox.com/remoteplay) in a separate WebKit window. Sign in on the Microsoft page and select your console. This path uses the Xbox website for authentication, video and input. Browser compatibility and end-to-end playback are still being tested. The toolbar includes a browser fallback. Keep your existing player installed.

The independent Swift client can discover consoles on the LAN and measure network timing. It handles HTTPS signaling in Swift and renders video through a local WebKit WebRTC receiver. The [Direct preview](Docs/SignIn.md) connects those components with device login. A live Series S test displayed the Xbox dashboard in Direct. Sustained gameplay, audio and Mac controller input still need verification.

## Try it

Use a Mac with a Swift 6 toolchain and a recent macOS SDK.

```sh
Scripts/package.sh
open ".build/Relay Native.app"
```

1. Turn on your console and connect it to the same local network as your Mac. If you already share Wi-Fi via Ethernet, keep the cable connected.
2. Choose **Find Xbox** and allow local network access if macOS asks. Discovery sends two SmartGlass queries per eligible IPv4 broadcast address on UDP 5050. A reply is an unverified device advertisement.
3. If nothing appears, enter the console's private IPv4 address from Xbox network settings. Broadcasts may be blocked by guest networks.
4. Select **Test connection**. Compare the median and 95th percentile across repeated runs. The interface is the route at the start of the test. A bridge may have multiple members. Missed ICMP replies alone cannot establish video packet loss.

The build script creates a locally signed app for the build machine. Local diagnostics require no account, packet capture or administrator access. The optional web player connects to Microsoft and stores web session data in the app’s WebKit profile. Sign out through Xbox when finished on shared Macs. The Swift signaling layer does not read the web player’s cookies.

## How the pieces fit

* [Connection sequence and evidence](Docs/Protocol.md) covers the distinction between finding a console and negotiating a stream.
* [Measurement plan](Docs/Performance.md) explains what would demonstrate a real improvement.
* [RelayCore](Sources/RelayCore) handles UDP discovery and response parsing. The link probe currently uses macOS route and ping tools. A future iOS app would need a platform-specific probe.
* [RelayNative](Sources/RelayNative) presents the results using SwiftUI and Charts. Standard system controls adopt the host OS appearance.

## Contributing

Run `Scripts/test.sh` using Xcode 16 or newer. Set `RELAY_TEST_XBOX` to a private IPv4 address to opt into the extra live check. Ordinary tests need no console. Build the app and verify both a successful check and an unreachable address before changing the UI.

Please open small pull requests with a reproducible test and the reason for the change. Use synthetic protocol fixtures. Never commit account data, console identifiers, tokens, raw network captures or private addresses from actual sessions. Report performance with hardware, software versions, matched settings and run duration.

Run `Scripts/peer-check.sh` in a graphical Mac session to send generated moving video between two local WebRTC peers. The check requires the receiving video to reach 320 pixels wide and advance in time. It uses no Xbox account. Do not extrapolate Xbox performance from this check.

Direct shows video dimensions and, when available, decoded frames per second, inbound video bitrate and cumulative dropped frames. These counters do not measure input delay. Next milestones include controller input and sustained gameplay testing. The shared core is intended to remain independent of the Mac UI.

MIT licensed. Unofficial project, unaffiliated with Microsoft or Xbox.
