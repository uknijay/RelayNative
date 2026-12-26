# What can change the feel of play?

Start with two distinct questions. Can the Mac reach a console directly? Can an authenticated media session deliver and present each frame on time? A SmartGlass discovery reply answers only part of the first question.

## Measurements from the initial Apple silicon build

The first limited broadcast missed the console while Internet Sharing was active. A directed broadcast on the shared Ethernet subnet returned a 652-byte SmartGlass response. Enumerating the active Ethernet, Wi-Fi and bridge broadcast addresses let the Swift implementation discover the console. See [message format](https://openxbox.org/smartglass-documentation/simple_message/).

| Wired run | Replies | Median | p95 |
| --- | ---: | ---: | ---: |
| Core probe | 20/20 | 1.19 ms | 1.65 ms |
| Installed app | 14/20 | 1.2 ms | 1.6 ms |
| Subsequent shell ping | 20/20 | unrecorded | unrecorded |

Percentiles use nearest rank on unique received sequences. Missing samples are excluded. The discrepancy warrants repeated tests. Neither the loss mechanism nor actual media loss was established. Interface counters on the legacy client showed rising UDP receive bytes on the bridge. The host denied raw packet capture. No session secrets or payloads were collected.

## Experiments before making claims

Run the same repeatable scene for three minutes per client after a warmup. Alternate client order over at least three runs for each of direct Ethernet and Wi-Fi. Keep Xbox, network, controller route, display refresh, requested resolution and codec fixed. Record negotiated dimensions, selected ICE path, jitter, loss, bitrate and decode time. Report stalls over 50 ms, late and discarded frames, presentation intervals, CPU, resident memory and energy. Publish each run, including failures.

* At 60 Hz a new frame is due every 16.67 ms. Compare the default jitter buffer with a bounded adaptive target. A smaller queue can increase freezes. Do not discard arbitrary compressed reference frames.
* Test hardware decoding and a latest-frame presentation queue independently. Compare actual presentation timestamps with arrival and decode completion. Preserve source colour primaries, transfer function, YCbCr matrix and video range. Check a known ramp and colour bars before adding filters.
* Measure controller input to photons with high-speed video of a button and the display. An automated input timestamp alone excludes physical controller latency.
* Confirm 1440p or 4K only from decoded source dimensions. Client hints and a gigabit link cannot guarantee a source tier. Label any local scaling separately.

### Compare two Mac clients locally

Start a fresh console stream on each route. Confirm the Xbox LAN address and physical interface for each run. With Python 3.9+ on macOS, run the following in the repository root using the actual console address and interface.

```sh
python3 Scripts/compare.py "$XBOX_IP" "$INTERFACE" --seconds 180 > /tmp/wired-run.csv
python3 Scripts/compare_summary.py /tmp/wired-run.csv
```

Use separate filenames. Select a driving interval with `--start` and `--end` in Unix seconds on the summary command. Exclude loading, menus and the cable transition. Each row records one ICMP probe and cumulative byte counters. The ping deadline is 800 ms. Missing replies do not establish media packet loss. Interface totals include unrelated traffic. The XStreaming estimate includes unconnected IPv4 UDP sockets on the selected interface or bridge100. Other console UDP counts only sockets with a visible matching remote IPv4 address or an IPv6 address supplied with `--console6` and may miss WebKit traffic. CPU columns have different scopes (Electron process family versus Swift main process only) and cannot rank the clients.

Read actual resolution, decoded fps and dropped frames from the player separately. Compare counter differences over matched intervals. Keep a default-settings comparison separate from runs matched for resolution, codec and frame rate. Never publish console identifiers, sign-in details or raw session URLs.
