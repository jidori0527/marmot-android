# NOTICE — Android client

This repository is a derivative of **AFK-in-RL/yamabiko**.

- Upstream: https://github.com/AFK-in-RL/yamabiko
- Base commit: `f45bacfaf9188df1190095ea605d6267aa8cf704` (2026-12-16, "The tools are Go: no Python is left in the tree")
- License: PolyForm Noncommercial License 1.0.0 — see [`LICENSE`](LICENSE). The upstream required notice is kept unchanged in [`NOTICE`](NOTICE): `Required Notice: Copyright 2026 AFK-in-RL (https://github.com/AFK-in-RL)`.

## Changes

Changes are confined to the trial Flutter application under `mobile/trial/`,
  the Android binding files, and the upstream adapter-mode files pulled in
  from the same project (see below). Upstream commits `1260c46`..`b472332`
  (2026-12-17: yamabiko as the system's VPN service) were applied to this
  tree, excluding their `README.md`.

- `mobile/trial/android/` — new Android platform for the Flutter app:
  package `dev.yamabiko.yamabiko_trial`, `MainActivity`, and
  `YamabikoVpnService` (a Kotlin `VpnService` that raises a TUN interface and
  feeds it straight to the Go core's own adapter mode: `mobile.StartTunnel`
  with a `PacketFlow`, `mobile.Mobile.inputPacket` for the packets read from
  the descriptor).
- `mobile/trial/lib/` — the UI rewritten into four tabs (仪表盘 / 流量 / 代理 / 设置 since 2.8.0; 运行 / 节点 / 设置 at first):
  `app_state.dart`, `config.dart`, `models.dart`, `widgets.dart`,
  `pages/{run_page,nodes_page,settings_page}.dart`; `main.dart` rewritten.
  The previous single-screen iOS trial files (`report.dart`, `strings.dart`)
  and their tests were removed.
- `mobile/trial/packages/yamabiko_core/` — Android platform added to the
  plugin: `android/build.gradle.kts` (the AAR is a `compileOnly` dependency),
  `android/src/main/kotlin/dev/yamabiko/core/YamabikoCorePlugin.kt`
  (MethodChannel bridge to the gomobile-bound core plus `startVpn` /
  `stopVpn` / `vpnActive`), and the `android` entry in `pubspec.yaml`.
- `go.mod` / `go.sum` — `golang.org/x/mobile` (for `gomobile bind -target=android`)
  and its dependencies added.
- `mobile/trial/tool/build_android_core.sh` — build script for the Go core
  AAR (`gomobile bind -target=android ./mobile`).
- `mobile/trial/README.md` — Android build notes added.

## Third-party

- Rule data: [`Loyalsoldier/geoip`](https://github.com/Loyalsoldier/geoip)
  `release/text/cn.txt` — the mainland-China IPv4 CIDRs embedded in
  `internal/chnroute/chnroute.txt` and refreshed in place by the app
  (`mobile/chnroute.go`). Same source as the iOS client.
