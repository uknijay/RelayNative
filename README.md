![Relay Native — Xbox Remote Play for Mac](Branding/Header.png)

[Releases](https://github.com/uknijay/RelayNative/releases) · [Sign-in guide](Docs/SignIn.md) · [Performance testing](Docs/Performance.md) · [MIT license](LICENSE)

Stream your own Xbox to your Mac. Relay Native is an independent Swift project with a console picker, a WebKit video receiver, and live playback statistics. It targets macOS 13 and newer.

| Feature | Preview status |
| --- | --- |
| Microsoft sign-in and linked console picker | Verified with an Xbox Series S |
| Live Xbox video | 1080p at roughly 60 decoded fps observed on Ethernet |
| Session recovery | One automatic reconnect after a failed media session |
| Mac-connected controllers and sustained gameplay | In development |

## Getting started

1. Turn on Remote Features on your Xbox.
2. Register a Microsoft public client for personal accounts. The [sign-in guide](Docs/SignIn.md) walks through the configuration.
3. Open Relay Native, choose **Direct · Preview**, and enter the public application ID. Sign in through Microsoft's device page, then select your console. Leave **Remember me** checked to reopen Direct with your account. Sign out from the account menu.
4. Use the fullscreen button beside **Disconnect** to expand the player. Press Escape to return to the window.
5. To play during this preview, use a controller connected to the Xbox. The performance readout shows the negotiated resolution and decoded frame rate.

Direct playback is experimental. The Series S test has reproduced a disconnect at around one minute. You can also open Microsoft's Remote Play page from the app using **Xbox Remote Play · Web**.

## Ethernet setup

Choose **Ethernet setup** to reopen the first-run walkthrough. With your Mac on Wi-Fi, cable the Xbox directly to the Mac and select the matching Ethernet adapter in **System Settings → General → Sharing → Internet Sharing**. macOS asks you to enable sharing. The adapter indicator shows link status. Use **Find Xbox** and **Test connection** to check the console route. [Apple’s sharing instructions](https://support.apple.com/guide/mac-help/mchlp1540/mac)

## Build from source

Use a Mac with a Swift 6 toolchain and a recent macOS SDK. Preview 2 targets Intel and Apple silicon Macs. The app uses an ad hoc signature. Runtime testing so far used a newer macOS version. Direct setup requires your own Microsoft public client registration.

```sh
Scripts/package.sh
open ".build/Relay Native.app"
```

For a universal app, run `Scripts/package.sh --universal`. The default command packages only the host architecture.

On macOS 13, extract the ZIP and open **Relay Native.app** from Finder. If macOS blocks the downloaded preview, build the app locally using the commands above.

If Direct stalls while connecting, check that the Mac and Xbox can reach each other on the same network. WebRTC uses ICE to select a route. After changing networks, disconnect and start a fresh session. The local session logs in `~/Library/Logs/RelayBench` record ICE transitions and keepalive results.

## Test your local connection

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

## Visual identity

The mint R contains a play button. Its editable AppKit paths live in [Brand.swift](Scripts/Brand.swift). Run `swift Scripts/Brand.swift` from the repository root to regenerate both PNGs. Packaging builds the Finder and Dock icon from the same mark.

## Contributing

Run `Scripts/test.sh` using Xcode 16 or newer. Set `RELAY_TEST_XBOX` to a private IPv4 address to opt into the extra live check. Ordinary tests need no console. Build the app and verify both a successful check and an unreachable address before changing the UI.

Please open small pull requests with a reproducible test and the reason for the change. Use synthetic protocol fixtures. Never commit account data, console identifiers, tokens, raw network captures or private addresses from actual sessions. Report performance with hardware, software versions, matched settings and run duration.

Run `Scripts/peer-check.sh` in a graphical Mac session to send generated moving video between two local WebRTC peers. The check requires the receiving video to reach 320 pixels wide and advance in time. It uses no Xbox account. Do not extrapolate Xbox performance from this check.

Direct shows video dimensions and, when available, decoded frames per second, inbound video bitrate and cumulative dropped frames. These counters do not measure input delay. Next milestones include controller input and sustained gameplay testing. The shared core is intended to remain independent of the Mac UI.

MIT licensed. Unofficial project, unaffiliated with Microsoft or Xbox.
