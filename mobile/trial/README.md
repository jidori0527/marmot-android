# The trial application

One screen around yamabiko's proxy mode on iOS. What it is for, how it is built and how it gets onto a phone are in [../README.md](../README.md).

## Android

The same Flutter application also builds for Android. It uses the same
gomobile-bound Go core and adds two things the iOS trial does not have:

- `android/app/src/main/kotlin/dev/yamabiko/yamabiko_trial/YamabikoVpnService.kt`
  — a `VpnService`. It raises a TUN interface (config from `tun-addr`,
  `route.split = "client"`) and feeds it straight to the core's own adapter
  mode (`mobile.StartTunnel` / `PacketFlow`): a reader thread takes each
  packet from the TUN descriptor into `mobile.Mobile.inputPacket`, and the
  core writes its replies back through `writePacket` into the same
  descriptor. Nothing sits between the adapter and the core — no tun2socks,
  no local SOCKS hop. The core's `RunTunnel` (`internal/yamabiko/tunnel.go`)
  runs the name desk, a userspace gVisor stack for the direct (mainland
  China) flows the system's adapter cannot keep out, and the tsubasa tunnel
  for the rest; the service is kept out of its own VPN (`addDisallowedApplication`).
- Four tabs (仪表盘 / 流量 / 代理 / 设置) in `lib/`. The 仪表盘 page is laid
  out after the FlClash dashboard: a status card (the 未运行 / 运行中 pill, a
  region badge, the exit address with its pill tags — 质量 and the features —
  the big round switch, then 运行时长 / 节点), a 网络速度 card with two inner
  tiles (↑ 上传 / ↓ 下载: big digits, 累计, a mini area chart), an 出站模式
  card carrying the 规则模式 / 全局模式 pills, and the 配置 card (已激活,
  node name, address). 链路详情 — folded away — holds the loss / FEC stats,
  the latency / channel / PMTU / counters tiles and the per-hop tracks. The
  流量 page is a summary: 今日流量, the 流量分布 ring, and a 细目 index whose
  rows open their own pages — 域名排行 (every destination the ledger keeps,
  200 at most, with a search box), 应用排行, 直连候选 (设为直连 adds an exact
  name rule), 直连节省 and 时段分布. 代理 is the node list (radio, share-link
  copy, parameter editor, swipe-to-delete) with an 导入节点 page and a
  `tsubasa://` share-link parser (`lib/models.dart`). 设置 holds the rest:
  外观与主题 (自动 / 浅色 / 深色 + seven accent palettes, Nozomi's iOS blue
  #007AFF the default), 分流与代理 (分流规则, 分应用代理, 规则库), IP 归属查询,
  运行诊断 (诊断日志), 设计参数 and the update card.
- Look: an iOS grouped background (#F2F2F7, dark #0F0F12), 26pt white cards
  with a two-layer soft lift, pill tags and pill segments (the chosen one
  filled with the accent), a floating capsule bottom bar aligned to the card
  column, the content capped at 720pt and centred so it does not stretch on a
  tablet, and muted text that clears 4.5:1 on both themes (#6C6C72 light /
  #B0B0B8 dark). The frosted glass is still an option (设置 → 设计参数 →
  玻璃材质), off by default.
- 传输「自动」: UDP first, the TCP/TLS stream when UDP does not come up in
  8 s or carries nothing back while sending, and back to UDP when a 30 s
  probe gets through (`internal/yamabiko/autotransport.go`); the chnRoute
  rule book's date and size with 立即更新 (Loyalsoldier/geoip cn.txt, 4,139
  IPv4 CIDRs, refreshed every 7 days; `mobile/chnroute.go`) and the 诊断日志
  page. Per-app routing (设置 → 分应用代理, `lib/pages/per_app_page.dart`):
  不启用 / 仅选中 / 排除选中 over the launcher apps (icons rendered by the
  `listApps` channel), handed to YamabikoVpnService as `addAllowedApplication`
  / `addDisallowedApplication` and applied on the next connect.
- 设置 → 分流规则 (`lib/pages/split_page.dart`) is the Windows panel's 分流
  on a phone, a segment each: 域名 — the names desk's rules (`route.rules`:
  suffix / domain / keyword → 直连 / 隧道 / 拦截 / a lane), 试查 a name
  (`GET /names/try`) and the desk's recent decisions (`GET /names`); 通道 —
  lanes ([lanes]: lane → node), a rule's own exit, moved while the tunnel
  runs (`POST /switch?lane=`); 连接 — the live connections the ledger counts
  (`GET /flows`: app, destination, direct or tunnel, bytes). With lanes the
  config lists `nodes` and `active` instead of `exits` (a lane can only name
  a node), so 端口跳跃 is off while they are set. A subscription URL
  (代理 page → 订阅链接…, `lib/pages/subscription_page.dart`) fills the node
  list from tsubasa:// links; fetching it again replaces what it gave last
  time and keeps the nodes added by hand.

`packages/yamabiko_core/android/` is the plugin's Android platform: a Kotlin
MethodChannel bridge (`YamabikoCorePlugin.kt`) to the core, plus
`startVpn` / `stopVpn` / `vpnActive` / `tunnelRunning` / `tunnelLastError`
and `tunnelControl` (`/status`, `/switch` — the control plane runs in-process,
no ports). It declares the core AAR as `compileOnly`; the app module carries
the AAR into the APK.

### Building the Android client

Needs Go 1.27.3, JDK 17, Android SDK (platform 36, build-tools 36.0.0) and
Flutter 3.50.x. With `CGO_ENABLED=0` no NDK is needed.

1. Build the Go core AAR (from the repository root):

        mobile/trial/tool/build_android_core.sh

   which runs `go get golang.org/x/mobile/bind@latest`, `gomobile init` and
   `CGO_ENABLED=0 gomobile bind -target=android -androidapi 24 -o
   mobile/trial/packages/yamabiko_core/android/libs/yamabiko.aar ./mobile`.
   The AAR is a build artifact and is not kept in git.

2. Build the app:

        cd mobile/trial
        flutter pub get
        flutter build apk --release --split-per-abi

   The APKs land in `build/app/outputs/flutter-apk/app-<abi>-release.apk`
   (arm64-v8a, armeabi-v7a, x86_64).

The release build is signed with the debug key; install it on a phone with
"install unknown apps" allowed. The first connect shows Android's VPN
permission prompt.
