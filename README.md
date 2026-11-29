# GeminiBar

一个轻量的 macOS 菜单栏 Gemini 悬浮窗客户端。纯原生 Swift（`NSPanel` + `WKWebView`），不打包 Electron，体积小、启动快。

> 本项目是 [gemini.google.com](https://gemini.google.com/app) 的非官方第三方外壳，与 Google 无关。所有对话均直接在 Google 官方网页中进行，本应用不收集、不上传任何数据。

## 为什么做这个工具？

如果你在 macOS 上用系统自带中文输入法，且常需要随手问 Gemini，官方桌面应用目前有两个很影响体验的痛点：

1. **绕开 macOS 浮窗吞掉系统中文输入法候选框的 Bug**：官方 Gemini / ChatGPT 桌面端的快捷浮窗在 macOS（尤其是全屏空间上）打拼音时，苹果自带输入法的候选词框经常被浮窗层级挡住或弹不出来，只能盲打或被迫换第三方输入法。`GeminiBar` 采用标准激活态原生 `NSPanel` + `WKWebView`，**无需更换第三方输入法**，悬浮小窗里也能正常弹出系统候选词框。
2. **打破官方桌面端“只能单窗口”的限制**：官方 macOS Gemini 桌面应用锁死单窗口，无法并排对照多个对话。`GeminiBar` 点一下工具栏 `+` 就能随时多开独立悬浮窗。

## 功能

- **菜单栏常驻**：左键单击图标或按 `⌥G` 显示 / 隐藏，右键打开菜单
- **置顶悬浮小窗**：可钉住置顶、可拖动缩放；每次重新启动恢复默认尺寸（340×400）与默认缩放 77%
- **精简模式**（默认开启，工具栏小眼睛切换）：隐藏网页顶栏、“对话 / 任务”切换条、头像等，让对话区直接贴顶
- **紧凑输入框**：单行输入高度压缩；上传文件、语音输入按钮移到顶部工具栏；粘贴的图片以小方形缩略图横向排列
- **对话跳转圆点**：窗口右侧每一轮提问对应一个圆点，悬停预览问题，点击直接跳转，滚动时自动高亮
- **无缝配色**：原生工具栏自动吸取网页背景色，支持浅色 / 深色
- **更稳更省**：DOM 监听 200ms 节流、窗口隐藏时暂停；WebKit 进程被回收后自动重载；断网时显示重试页
- **外链走系统浏览器**：回答中的第三方链接用默认浏览器打开，Google 登录仍在应用内完成
- **多窗口**：工具栏 `+` 可再开一个独立悬浮窗
- **开机自启**：安装时自动配置，可在右键菜单中关闭

## 系统要求

- macOS 12 或更高版本
- Xcode 或 Command Line Tools（提供 `swiftc`）：`xcode-select --install`

## 安装

```bash
git clone https://github.com/yydsunn42/GeminiBar.git
cd GeminiBar
bash install.sh
```

`install.sh` 会：编译（若尚未编译）→ 复制到 `/Applications/GeminiBar.app` → 写入 `~/Library/LaunchAgents/com.local.GeminiBar.plist`（开机自启）→ 启动。

只编译不安装：

```bash
bash build.sh   # 产物：./GeminiBar.app（ad-hoc 签名）
```

首次启动后在窗口里登录 Google 账号即可，登录状态会保留。

## 卸载

```bash
bash uninstall.sh
```

## 快捷键

| 快捷键 | 作用 |
| --- | --- |
| `⌥G` | 全局显示 / 隐藏 |
| `⌘=` / `⌘-` / `⌘0` | 放大 / 缩小 / 恢复 77% |
| `⌘W` | 关闭当前窗口 |
| `⌘Q` | 退出 |

## 文件说明

| 文件 | 说明 |
| --- | --- |
| `main.swift` | 全部源码（原生窗口 + 注入网页的 CSS/JS） |
| `Info.plist` | 应用信息（`LSUIElement`，麦克风权限说明） |
| `build.sh` | 编译并 ad-hoc 签名 |
| `install.sh` / `uninstall.sh` | 安装 / 卸载 |
| `com.local.GeminiBar.plist` | 开机自启 LaunchAgent |
| `unhide_in_thaw.py` | 可选：若装有 [Thaw](https://github.com/stonerl/Thaw) 菜单栏管理工具，确保图标不被隐藏 |

## 调试

设置 `GEMINIBAR_DEBUG=1` 启动时，会把页面布局结构（不含对话文字）写入 `/tmp/geminibar_dom.json`：

```bash
GEMINIBAR_DEBUG=1 /Applications/GeminiBar.app/Contents/MacOS/GeminiBar
```

## 已知限制

- 界面增强依赖 Gemini 网页的 DOM 结构，Google 改版后部分样式可能需要调整。
- 使用共享或频繁切换的代理出口 IP 时，Google 可能显示“异常流量”页面，这与本应用无关，换一个稳定节点后刷新即可。

## License

[MIT](LICENSE)
