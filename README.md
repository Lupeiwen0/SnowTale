# ❄︎ SnowTale

[English](README.en.md)

![macOS](https://img.shields.io/badge/macOS-13.0%2B-blue?logo=apple)
![Architecture](https://img.shields.io/badge/Arch-Universal%20(Apple%20Silicon%20%2B%20Intel)-brightgreen)
![Tech](https://img.shields.io/badge/Built%20With-Swift%20%2B%20SpriteKit-orange?logo=swift)
![License](https://img.shields.io/badge/License-MIT-lightgrey)

为你的 Mac 桌面带来一场温暖、可交互、全年无休的冬日圣诞大雪。

无需复杂配置——雪花在所有应用与全屏窗口上方轻盈飘落、在窗口顶部与程序坞（Dock）上缓缓堆积；你可以用手滚雪球、堆雪人、抛甩可爱的圣诞桌面伙伴，看圣诞老人乘驯鹿雪橇飞过夜空撒下礼物，再看 4 款不同涂装的铲雪车驶过屏幕将积雪与悬崖边缘清理干净。

---

## ✨ 核心特性

- **三层景深暖夜飘雪**
  - 柔光圆雪粒与六角冰晶雪花混飞，带高空透视缩放与落地暖金微闪。
  - 下雪强度（`40` ~ `950`）、雪花大小、左右风向、积雪厚度均可实时调节。
- **真实物理积雪与多窗口交互**
  - 自动贴合应用窗口顶部、程序坞（Dock）以及桌面最底部（含 Dock 底部物理缝隙），**无需授予辅助功能权限**即可精准定位 Dock 外轮廓，并对 macOS 13–15 磨砂 Dock 与 macOS 26 液态玻璃（Liquid Glass）圆角分别适配。
  - 鼠标横向划过积雪即可滚出雪球，长按拖拽抛起；**三颗雪球叠放即可自动合成戴胡萝卜鼻子与红围巾的小雪人**。
  - 雪球与完整雪人可以从上层窗口滑落并安稳掉落在下方窗口上；跌落至地面或从高处重重砸落 Dock 时会逼真碎裂成散雪。
  - 快速拖动窗口会将顶部积雪与摆件震飞散落。
- **6 位圣诞桌面伙伴（Desktop Pets）**
  - 小狗、企鹅、麋鹿、姜饼人、北极熊、小精灵——自由增减数量（每位 0–3 只）。
  - 支持 Q 弹果冻拖拽、高抛自动撑开降落伞、90° 吸附在窗口侧壁攀爬、圣诞蝴蝶结云梯以及发射雪球大炮互动。
- **4 款涂装铲雪车与液态玻璃遮挡**
  - 提供经典黄、圣诞红、姜饼糖、冰晶雪 4 种涂装，可调速度与定时（1 / 3 / 5 / 10 分钟）或积雪满载自动出车。
  - 底部铲雪车经过 Dock 后方时呈现穿透玻璃的朦胧磨砂质感，轮底在 Dock 与屏幕底边缝隙间依然清晰可见；驶出窗口或 Dock 边缘时会立即伴随瀑布级散雪俯冲坠落。
- **驯鹿雪橇、圣诞树、彩灯与壁炉屏保**
  - 顶部桌面与窗口顶边可悬挂 4 种配色的呼吸闪烁圣诞彩灯串。
  - Dock 两侧 / 屏幕底部可摆放会随礼物越挂越多而长大的圣诞树，挂满后华丽抖落礼盒。
  - 红鼻驯鹿鲁道夫领着四对驯鹿拉动圣诞老人的雪橇，伴随钟琴和雪橇铃沿途抛撒礼物。
  - 内置**圣诞八音盒**（5 首正版 CC-BY 4.0 原声圣诞曲目，支持导入本地 MP3 / M4A / WAV）与**温馨圣诞木屋实景屏保**。

---

## 📦 下载与安装

### 方式一：直接下载 DMG 安装包（推荐）

适用系统：**macOS 13.0 (Ventura) 及以上**（原生支持 **Apple Silicon M 系列**与 **Intel Mac** 通用二进制）。

1. 前往仓库右侧 **Releases** 下载使用 Developer ID 签名且通过 Apple 公证的 `SnowTale.dmg`。
2. 双击打开 `SnowTale.dmg`，将左侧 **`SnowTale.app`** 拖入右侧 **`Applications（应用程序）`** 文件夹。

> 若 macOS 阻止打开应用，请停止安装。没有已签名并公证的发布包时，可在本机构建。

### 方式二：从源码编译构建

需要先安装 Apple 官方命令行工具（`xcode-select --install`）：

```sh
# 编译 Apple Silicon + Intel 通用 SnowTale.app 到 ~/Applications
zsh make-app.sh

# 或者仅编译本机架构并直接运行
zsh build.sh
```

`bash make-dmg.sh --local` 会重新构建应用并生成供本机测试的 `SnowTale-local.dmg`。

### 构建发布版 DMG

发布版需要完整的 Xcode、Developer ID Application 签名身份和已通过 `notarytool store-credentials` 配置的钥匙串配置。DMG 布局需要在图形会话中由 Finder 写入。

```sh
SNOWTALE_SIGN_IDENTITY='Developer ID Application: 姓名 (团队 ID)' \
SNOWTALE_NOTARY_PROFILE='钥匙串配置名称' \
bash make-dmg.sh
```

脚本从当前源码重新构建应用，签名并核验应用和 DMG，提交 Apple 公证，再验证附加票据和 Gatekeeper 评估。全部通过后才会生成发布用的 `SnowTale.dmg`。可在命令末尾指定输出目录。

---

## 🕹️ 使用说明

运行后屏幕右上角菜单栏会出现常驻雪花图标 **`❄︎`**：

- **点击 `❄︎` 图标**，打开随系统明暗外观变化的原生控制面板。通过「雪景」「节日」「音乐」「通用」切换设置，点击面板外或按 `Esc` 收起。
- **登录时打开**可在「通用」里开启，通过用户级 LaunchAgent 随当前用户登录启动。
- **全屏避让与动画帧率**：可自动隐藏全屏视频上方的覆盖层。在「通用 → 显示与节能 → 动画帧率」可选自动、固定 30 FPS、固定 60 FPS 或节能模式。自动模式在常驻飘雪、雪橇或铲雪车出场和拖动交互时分别以 20、30、60 FPS 为目标，并跟随 macOS 低耗电模式。节能模式的目标分别是 15、20、30 FPS，并减少雪花与特效。选择会在重启后保留，并应用到桌面和屏保。
- **完全离线、零隐私采集**：整套应用无任何联网请求或遥测代码。

### 界面语言

点击菜单栏的雪花图标，打开「通用 → 界面语言」，可选「跟随系统」、English 或简体中文。切换立即生效，选择会在重启后保留。「跟随系统」使用 macOS 的语言偏好，缺失的译文使用英文。

在终端可用 `SNOWTALE_LANGUAGE=en` 或 `SNOWTALE_LANGUAGE=zh-Hans` 指定启动语言。打包时可用同一变量设置 DMG 安装引导图的语言，默认使用英文。

### 添加语言

在 [Resources](Resources) 下新增以语言标签命名的 `.lproj` 目录，例如 `fr.lproj`，并由 `en.lproj` 的两份文件开始翻译。`Localizable.strings` 使用稳定的键存放普通文案，`Localizable.stringsdict` 存放时长和倒计时等复数规则。请保留占位符和参数编号。

应用的语言菜单、CLI 和打包脚本会自动发现新目录。用 `plutil -lint Resources/*.lproj/*.strings*` 校验资源，再用 `SNOWTALE_LANGUAGE=<语言标签> zsh build.sh` 检查界面显示及长文案布局。

---

## 📁 目录结构

```text
.
├── Sources/
│   ├── main.swift               # 单实例进程锁与 App 入口
│   ├── ConfigAndStats.swift     # 全局可调参数、统计数据、零权限 Dock 轨迹追踪
│   ├── Audio.swift              # 铃声合成器与内置/本地圣诞八音盒播放器
│   ├── SnowPhysics.swift        # 雪花/雪球/雪堆高度图与程序化纹理生成
│   ├── SnowScene.swift          # 核心 SpriteKit 物理循环、窗口与 Dock 碰撞、雪球/雪人逻辑
│   ├── SnowScene+Festive.swift  # 彩灯串、流星、圣诞树、4 款铲雪车、圣诞老人与驯鹿雪橇
│   ├── SnowScene+Buddies.swift  # 6 位圣诞桌面伙伴 AI、果冻拖拽、降落伞与雪球大炮
│   ├── Screensaver.swift        # 透明穿透全屏窗口、设置面板壳体与木屋实景屏保
│   ├── PanelUI.swift            # 菜单栏原生设置面板与控件
│   └── AppDelegate.swift        # 菜单栏控制中心、UI 状态同步与开机自启管理
├── assets/
│   ├── AppIcon.icns             # 应用图标
│   ├── screensaver_bg.jpg       # 圣诞木屋屏保背景摄影图
│   └── music/                   # 5 首 CC-BY 4.0 内置圣诞原声 MP3
├── Resources/                  # 应用、CLI 与安装引导共享的本地化资源
├── bin/cli.js                   # Node CLI 启动与缓存编译入口
├── build.sh                     # 源码快速编译运行脚本
├── make-app.sh                  # Universal (arm64 + x86_64, macOS 13.0+) .app 构建脚本
├── make-dmg.sh                  # DMG 安装包生成脚本（含高分引导背景与 Finder 布局）
├── package.json
├── LICENSE
└── README.md
```

---

## 📜 开源协议与鸣谢

- 本项目基于 [MIT License](LICENSE) 开源。
- 桌面飘雪创意与基础物理灵感源自开源项目 [yike-shi/WINTER_IS_COMING](https://github.com/yike-shi/WINTER_IS_COMING)。
- 内置 5 首圣诞原声曲目（*We Wish You a Merry Christmas*、*Jingle Bells*、*Deck the Halls B*、*Silent Night*、*Dance of the Sugar Plum Fairies*）由 **Kevin MacLeod** ([incompetech.com](https://incompetech.com/)) 创作，基于 **Creative Commons: By Attribution 4.0 (CC BY 4.0)** 许可免费使用。

