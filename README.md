# Marmot Android

<p align="center">
  <img src="docs/icon.png" width="128" alt="Marmot icon">
</p>

基于 [yamabiko](https://github.com/AFK-in-RL/yamabiko) 的安卓客户端。Flutter 界面 + Kotlin `VpnService`：TUN 的每个包直接送进 gomobile 绑定的 Go 核心（`mobile.StartTunnel` / `PacketFlow`），不经过 tun2socks，也没有本地 SOCKS 中转。

![仪表盘](docs/screenshots/app-dashboard.png)

## 能做什么

- **隧道**：走 [tsubasa](https://github.com/AFK-in-RL/tsubasa) 协议（上游 313.70，wire 2），专治丢包链路——FEC 前向纠错（流式滑窗修复，线路长时间无丢包时修复包降到约 1/100）、4 路并发、QUIC / TLS 伪装、握手伪装（套 Chrome 的 QUIC / TLS 握手，1-RTT 带后量子密钥）、端口跳跃（默认每 30 秒换一次端口）、MTU 可调。
- **传输自动**：`faketcp-auto`——先用 UDP；fake-TCP 实测更快就试着切过去，不行切回。也可固定 UDP 或 fake-TCP。
- **分流**：`规则模式` / `全局模式` 一键切换。域名规则（后缀 / 域名 / 关键词 → 直连 / 隧道 / 拦截 / 通道）+ 域名试查 + 最近判定 + 实时连接。常驻规则包：10 个 Loyalsoldier 列表（广告拦截 216,499、GFW 4,493、代理常用 26,858、国内域名直连 108,294、Apple / Google / iCloud / 内网 / GreatFire / 非中国 TLD，共 35.7 万条），首次打开自动下载、每天检查更新；国内网段 4,100+ 条直连，7 天自动更新。自定义规则集可从 URL 导入 YAML / Clash / dnsmasq / 纯域名 / IPv4 CIDR，支持按条开关、24h 刷新，出口可选直连 / 隧道 / 拦截。
- **分应用代理**：不启用 / 仅选中 / 排除选中，从系统应用列表里勾；下次连接生效。
- **流量账本**：流量页可切 日 / 周 / 月（账本保留 30 天明细）；今日流量、流量分布、域名排行（最多 200 条，带搜索）、应用排行、直连候选（一键「设为直连」）、直连节省、时段分布。
- **多节点 / 订阅**：节点列表（选点、复制分享链接、编辑参数、左滑删除）、`tsubasa://` 链接导入、订阅 URL 拉取、节点测速（经隧道下载 10 MB）。
- **外观**：浅色 / 深色 / 跟随系统；7 套配色；默认液体玻璃材质（呼吸光斑背景、毛玻璃卡片、悬浮玻璃底栏），「设计参数」可以现场调圆角、间距、字号、模糊、阴影、开关玻璃。
- **省电**：连接空闲时 TUN 读循环用 poll() 睡眠（之前空转吃满一个核）；呼吸光斑只在屏幕上时跑（8 fps），退后台停表；退到后台停止轮询，熄屏时 VPN 服务里的循环放慢。
- **吞吐**：TUN 读循环按批最多 128 包，一次 JNI 交给 Go 核心；前台 1 s 刷新，后台 15 s，仅降辅助心跳，数据面不降速。
- **快捷设置**：Android 控制中心磁贴可直接开关 VPN；没有配置时自动打开 App。
- **诊断**：诊断日志、域名试查、IP 归属查询（ip-api，可关）、检查更新（GitHub Releases）。

## 截图

| 仪表盘 | 流量 |
| --- | --- |
| ![仪表盘](docs/screenshots/app-dashboard.png) | ![流量](docs/screenshots/app-traffic.png) |
| **代理** | **设置** |
| ![代理](docs/screenshots/app-nodes.png) | ![设置](docs/screenshots/app-settings.png) |

## 下载安装

- GitHub Releases：<https://github.com/jidori0527/marmot-android/releases>
- 直链（把 `<版本>` 换成例如 `2.9.0`）：
  - `https://dl.1122275.xyz/yamabiko-android-arm64-v8a-<版本>.apk` —— 绝大多数手机
  - `https://dl.1122275.xyz/yamabiko-android-armeabi-v7a-<版本>.apk` —— 老 32 位机
  - `https://dl.1122275.xyz/yamabiko-android-x86_64-<版本>.apk` —— 模拟器
- 更新清单：`https://dl.1122275.xyz/yamabiko-android-update.json`

需要 Android 7.0 及以上（minSdk 24，targetSdk 36）。装好后第一次连接会弹系统的 VPN 授权。

## 从源码构建

需要 Go 1.27.3、JDK 17、Android SDK（platform 36、build-tools 36.0.0）、Flutter 3.50.x；`CGO_ENABLED=0`，不需要 NDK。

1. 构建 Go 核心 AAR（在仓库根目录）：

        mobile/trial/tool/build_android_core.sh

2. 构建 APK：

        cd mobile/trial
        flutter pub get
        flutter build apk --release --split-per-abi

产物在 `build/app/outputs/flutter-apk/app-<abi>-release.apk`（arm64-v8a、armeabi-v7a、x86_64）。

## 代码在哪

- `mobile/trial/lib/` —— Flutter 界面：`main.dart`（四标签 + 悬浮底栏）、`pages/`（仪表盘 / 流量 / 代理 / 设置，以及分流规则、分应用代理、订阅等子页）、`app_state.dart`、`models.dart`、`theme.dart`、`design.dart`、`widgets.dart`、`glass.dart`。
- `mobile/trial/android/` —— `YamabikoVpnService.kt`（TUN → 核心）、`MainActivity`。
- `mobile/trial/packages/yamabiko_core/` —— Go 核心的 MethodChannel 桥。
- `mobile/trial/tool/` —— AAR 构建脚本、更新清单脚本。
- `internal/`、`cmd/`、`gui/` —— 上游 yamabiko 的共享核心与桌面面板，未改动。

## 许可

[PolyForm Noncommercial License 1.0.0](LICENSE)，与上游一致：仅限非商业用途。上游要求保留的声明在 [NOTICE](NOTICE)（`Required Notice: Copyright 2026 AFK-in-RL`）。本仓库相对上游改了什么见 [NOTICE.md](NOTICE.md)。

上游核心的完整说明（配置、桌面面板、协议细节）在 [README.upstream.md](README.upstream.md)。
