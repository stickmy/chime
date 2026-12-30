# Rime Liquid

面向 **macOS 26+** 原生打造的 **Liquid Glass** 风格 Rime 输入法客户端（纯 Swift 6 + 原生 `NSGlassEffectView` + `librime 1.19`）。

## 设计理念

- **真原生 Liquid Glass 光学表面（`LiquidGlassSurfaceView`）**：直接基于 macOS 26+ `NSGlassEffectView`（`.regular` / `.clear` + macOS 27+ `effectIsInteractive`）由 WindowServer GPU 实时执行透镜折射与边缘高光渲染；搭配奇偶（`evenOdd`）内部挖空双阶段悬浮投影与 `NSPanel` 四周 `24pt` 透明外扩画布，在纯白底与深色背景上均具备立体悬浮厚度且不污染玻璃通透度。
- **同心胶囊几何（Concentric Geometry）**：严格保持 `R_outer = R_inner + inset` 的同心圆角关系，内置 `CASpringAnimation` 可打断弹簧高亮胶囊，高速盲打无延迟、切换顺滑自然。
- **零侵入复用 `~/Library/Rime`**：直接衔接本机已有的雾凇拼音（`rime_ice`）、Lua 插件、八股文语言模型与用户词库，不重复造 Rime 内核轮子。
- **macOS 26+ `InputMethodKit` 细节打磨**：
  - 候选面板常驻窗口级并仅切换 `alphaValue` 与 `ignoresMouseEvents`，规避 macOS 26+ 反复 `orderOut` 触发的 CoreSpotlight 抖动；
  - 无边框 `NSPanel` 自带 `24pt` 透明外扩画布，完整保留悬浮投影不被窗口边缘裁切；
  - 空闲态回车与控制键守护（不触发多余 `setMarkedText("")`）；
  - 退化光标矩形（Electron / Terminal / Spotlight）安全回退；
  - 透明通道单色模板菜单栏图标，杜绝 macOS 26+ 切换 HUD 的白底色块。

## 模块结构

```text
Sources/
├── CLibrime/          # librime C API 轻量 shim 与 modulemap
├── RimeEngine/        # RimeRuntime / RimeSession RAII 封装与 macOS -> X11 键位映射
├── LiquidUI/          # LiquidGlassSurfaceView、LiquidAppearance、LiquidGeometry、候选面板与状态胶囊
├── RimeLiquidIME/     # InputMethodKit 主入口、LiquidInputController、TIS 注册器
└── LiquidPreview/     # 独立交互预览 & 外观调校工坊（实时热重载 IME 配置）
```

## 快速开始

### 1. 直接打开 Liquid Glass 交互预览工坊

无需安装系统输入法即可实时预览玻璃质感、横/竖排布局、弹簧高亮动画与多背景对比，并实时保存至 `~/.config/rime-liquid/appearance.json`：

```bash
./scripts/preview.sh
```

### 2. 构建 `RimeLiquid.app`

```bash
# Release 构建（首次会自动下载官方 librime 1.19.0 universal 包）
./scripts/build-app.sh

# Debug 快速构建
./scripts/build-app.sh --debug
```

构建产物位于 `dist/RimeLiquid.app`，已自包含 `librime.1.dylib`、官方插件（`lua` / `octagram` / `predict`）以及 `LiquidPreview` 外观设置助手。

### 3. 安装并热重载到系统输入法

```bash
./scripts/install-reload.sh
```

首次安装后如未立即出现在切换列表，前往 **系统设置 → 键盘 → 输入法 → 编辑 → 添加「Rime Liquid」** 即可（或注销重新登录一次）。

### 4. 运行单元测试

```bash
swift test
```

## 系统要求

- macOS 26.0+（Apple Silicon / Universal）
- Xcode / Swift 6.2+
