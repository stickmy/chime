# 清韵 · Chime

面向 **macOS 26 (Tahoe)+** 原生打造的 **Liquid Glass** 中州韵（Rime）中文输入法。

## 特性

- **原生 Liquid Glass 光学质感**：常亮通透的悬浮胶囊/竖排卡片候选栏，自动遵循系统深浅色切换与「降低透明度 / 增强对比度」辅助功能设置，弹性高亮滑块与同心圆角排版。
- **开箱即用，零 Rime 前置依赖**：安装包内置完整 [雾凇拼音 (rime-ice)](https://github.com/iDvel/rime-ice) 词库、双拼方案与 Lua/Octagram/Predict 插件，双击 DMG 内安装包即可直接打字；如果你本机已有 `~/Library/Rime` 配置与用户词典，清韵会自动无损沿用。
- **原生外观设置**：支持实时桌面壁纸/浅色文档/深色代码预览，自定义横/竖布局、外观极性、色温、高亮风格、字号与间距并热同步生效。
- **纯 Swift 6 + AppKit / SwiftUI 原生实现**：基于 `InputMethodKit` 与 `librime 1.19.0` 通用二进制（Apple Silicon & Intel），零第三方 UI 运行时依赖。

## 安装

1. 前往 [Releases](https://github.com/stickmy/chime/releases) 下载最新版 `Chime-<version>.dmg`。
2. 双击打开 DMG，再双击其中的 `Chime.pkg` 按提示一键安装。
3. 从屏幕右上角输入法菜单切换到「**清韵**」（如首次安装未自动出现，可在 **系统设置 → 键盘 → 输入法 → 编辑 → `+` → 简体中文 → 清韵** 添加，或注销重登一次）。

## 本地开发与构建

```bash
# 拉取 librime 与内置雾凇词库
./scripts/fetch-librime.sh
./scripts/fetch-rime-data.sh

# 运行测试
swift test

# 本地编译并安装到 ~/Library/Input Methods
./scripts/install-reload.sh

# 本地打通用二进制 DMG 包（未签名测试包）
./scripts/package-dmg.sh --version 0.1.0
```

## 签名、公证与发版

详见 [docs/RELEASE.md](docs/RELEASE.md)。
