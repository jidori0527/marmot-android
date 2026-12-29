# Yamabiko Android 设计系统

这份文档把界面的每一个可调参数写成 token，并说明它们在代码里的落点。
2.8.0 起界面按 FlClash 的仪表盘重做（iOS 蓝、26pt 白卡、悬浮胶囊底栏），
下表的数值已对齐。
所有 token 在手机上都能改（设置 → 设计参数，见 `lib/pages/design_page.dart`），
改完立即全界面生效，值存在 SharedPreferences（`lib/design.dart`）。

## 1. 参考设计拆解（Proxy Traffic Tracker 截图）

| 维度 | 参考里的做法 | 我们取什么 |
| --- | --- | --- |
| 颜色 | 暖灰底 `#F1F1EF`、纯白卡、近黑 `#111` 文字、单一亮绿 `#6CCD64` 强调；灰字 `#6F7570` | 底色 `#F2F2F7`（深 `#0F0F12`）、白卡、单一强调色；7 套配色，默认 Nozomi 的 iOS 蓝 `#007AFF` |
| 字体 | 无衬线，标题 700–800、正文 400–500；数字用等宽数字（tabular）上下对齐 | 全局 `FontFeature.tabularFigures()` |
| 间距 | 4pt 网格；卡内 20–24，卡间 16–20 | `density` 乘所有卡内 padding，1.0 = 原网格 |
| 圆角 | 卡片 ~22、控件 ~12–14、胶囊 999 | 卡片 26、分段胶囊 22、标签 999，都乘 `radius` |
| 质感 | 平面，几乎无阴影，靠色阶分块 | 两种材质：`glass`（液体玻璃）与 `flat`（纯色卡 + 1px 描边），切换 token |
| 阴影 | 极轻（0 6 20 / 5–7% 黑） | 两层柔光（0 1 1 + 0 12 27 −6），`shadow` 乘强度，0 = 无阴影 |
| 图标 | 1.5–2px 线框，20–22px | 沿用 Material 线框图标 22px |
| 图形 | 柱状轨道 + 圆环，数字居中；表格内嵌进度条 | 已有速率图、MetricTile；数字统一 tabular |
| 留白 | 卡内大留白，标签小、数字大 | `density` 可调疏密 |
| 对比 | 黑字最高对比、灰字次之、绿只给关键动作 | 强调色只给连接按钮 / 选中态 / 关键数字 |
| 一致性 | 同一种圆角、同一种阴影、同一个强调色贯穿全局 | 全部收进 token，一处改全局变 |

## 2. Token

`lib/design.dart` → `DesignTokens`：

| token | 默认 | 范围 | 作用 |
| --- | --- | --- | --- |
| `radius` | 1.0 | 0.6–1.6 | 乘卡片 26、分段胶囊 22 |
| `density` | 1.0 | 0.8–1.2 | 乘 AppCard 的 padding |
| `typeSize` | 1.0 | 0.9–1.15 | 全 App `MediaQuery.textScaler` |
| `blur` | 18 | 0–30 | 毛玻璃 `ImageFilter.blur` sigma |
| `shadow` | 1.0 | 0–1.5 | 乘卡片阴影的 alpha / 模糊 |
| `glass` | false | bool | true = 毛玻璃 + 光晕背景；false = 纯色白卡 + 柔光阴影 |

派生：`Design.instance.r(base)`（圆角）、`sp(base)`（间距）、`sh(base)`（阴影）。

## 3. 代码落点

- `lib/design.dart` — token 定义、`Design`（ChangeNotifier 单例）、持久化、`scaleInsets`。
- `lib/glass.dart` — `GlassBackdrop`（flat 时退成纯色底）、`GlassSurface`（glass / flat 两态）、`GlassLens`。
- `lib/widgets.dart` — `AppCard`（density 乘 padding）、`SegmentedControl`（radius 乘圆角）。
- `lib/main.dart` — `_theme()` 给 textTheme 全部加 tabular figures；`MaterialApp.builder` 注入 `typeSize` 的 textScaler。
- `lib/pages/design_page.dart` — 设置 → 设计 → 设计参数：预览卡 + 5 个滑杆 + 1 个开关 + 恢复默认。
- `test/design_test.dart` — token 往返/夹取、持久化与通知、density 乘 padding、glass 开关切换表面、radius 圆角。

## 4. 原则

1. 颜色不散落：能用 token / `YamabikoColors` 的就不写死十六进制。
2. 一个维度只有一个旋钮：改圆角不要逐个 widget 改。
3. 数值文本一律 tabular；单位（GiB / MiB / ms）与数字同级、颜色降一级。
4. 强调色只用于动作与选中，不做装饰。
5. 任何新组件先想清楚它读哪几个 token，再写死尺寸。
