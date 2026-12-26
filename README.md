# Relay Native

A Mac client project for connecting to your own Xbox. An independent Swift implementation, built for macOS 13 and newer. No Electron dependency or shared credentials with other apps.

**Today you can find an Xbox and test its local network connection.** This preview does not sign in, stream video or send controller input. Keep your current player installed.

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

The build script creates a locally signed app for the build machine. No account, telemetry, packet capture or administrator access is required. Local addresses and names stay in memory.

## How the pieces fit

* [Connection sequence and evidence](Docs/Protocol.md) covers the distinction between finding a console and negotiating a stream.
* [Measurement plan](Docs/Performance.md) explains what would demonstrate a real improvement.
* [RelayCore](Sources/RelayCore) handles UDP discovery and response parsing. The link probe currently uses macOS route and ping tools. A future iOS app would need a platform-specific probe.
* [RelayNative](Sources/RelayNative) presents the results using SwiftUI and Charts. Standard system controls adopt the host OS appearance.

## Contributing

Run `Scripts/test.sh` using Xcode 16 or newer. Set `RELAY_TEST_XBOX` to a private IPv4 address to opt into the extra live check. Ordinary tests need no console. Build the app and verify both a successful check and an unreachable address before changing the UI.

Please open small pull requests with a reproducible test and the reason for the change. Use synthetic protocol fixtures. Never commit account data, console identifiers, tokens, raw network captures or private addresses from actual sessions. Report performance with hardware, software versions, matched settings and run duration.

Next milestones are authorized Microsoft sign-in, session provisioning, WebRTC negotiation and a first decoded frame. Audio, input and sustainable frame pacing follow. The shared core is intended to remain independent of the Mac UI.

MIT licensed. Unofficial project, unaffiliated with Microsoft or Xbox.
