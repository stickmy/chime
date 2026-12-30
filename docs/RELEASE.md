# Chime (清韵) 发布、签名与公证指南

通过推送 `v*` 标签即可触发 GitHub Actions（`.github/workflows/release.yml`）在 `macos-26` 上自动完成：

1. 拉取 `librime 1.19.0` 通用二进制与 `rime-ice` 雾凇拼音内置词库
2. 运行 `swift test`
3. 编译 `arm64 + x86_64` Universal 通用 `Chime.app`（启用 Hardened Runtime）
4. 打包防重定向系统一键安装器 `Chime.pkg` 与压缩镜像 `Chime-<version>.dmg`
5. 使用 Apple Developer ID 签名并提交 Apple Notarization 公证 + 装订票据（Staple）
6. 自动创建 GitHub Release 并上传 `Chime-<version>.dmg` 与 `.sha256` 校验文件

---

## 一、复用现有证书 + 补导 Developer ID Installer

`Developer ID Application` 证书与 App Store Connect API Key 都是 Team 级别，可直接复用你已有应用里的 5 个 Secrets；唯一额外需要的是用来签 `Chime.pkg` 的 **`Developer ID Installer`** 证书：

1. 前往 [Apple Developer Certificates](https://developer.apple.com/account/resources/certificates/list) 创建/下载 **Developer ID Installer** 证书并双击导入本机「钥匙串访问」。
2. 在「钥匙串访问 → 登录 → 我的证书」里导出 `.p12`（以下两种方式任选其一）：
   - **方式 A（推荐，不动原 `.p12`）**：仅导出 `Developer ID Installer` 为 `installer-cert.p12`，`base64 -i installer-cert.p12 | pbcopy` 填入 `MAC_INSTALLER_CERT_P12_BASE64` + `MAC_INSTALLER_CERT_PASSWORD`，原有 `MAC_CERT_P12_BASE64` 直接照搬。
   - **方式 B（合并为单个 `.p12`）**：同时选中 `Developer ID Application` 和 `Developer ID Installer` 导出为一个 `.p12`，直接覆盖 `MAC_CERT_P12_BASE64` + `MAC_CERT_PASSWORD` 即可（无需再填 `MAC_INSTALLER_*`）。

---

## 二、配置 GitHub Repository Secrets

打开仓库 `Settings → Secrets and variables → Actions → New repository secret`：

| Secret 名称 | 必填 | 说明 |
|---|---|---|
| `MAC_CERT_P12_BASE64` | 是 | `Developer ID Application`（或合并 App + Installer）的 `.p12` Base64 |
| `MAC_CERT_PASSWORD` | 是 | 上述 `.p12` 的导出密码 |
| `MAC_INSTALLER_CERT_P12_BASE64` | 方式 A 必填 | 单独导出的 `Developer ID Installer` `.p12` Base64（若已合并在 `MAC_CERT_P12_BASE64` 里则留空） |
| `MAC_INSTALLER_CERT_PASSWORD` | 方式 A 必填 | 上述 Installer `.p12` 的导出密码 |
| `APPLE_API_KEY_P8_BASE64` | 是 | App Store Connect API Key `.p8` 文件的 Base64 |
| `APPLE_API_KEY_ID` | 是 | API Key ID（10 位字母数字） |
| `APPLE_API_ISSUER` | 是 | API Issuer ID（UUID） |
| `SPARKLE_PRIVATE_KEY` | 推荐（开启应用内自动更新） | Sparkle 2 EdDSA 私钥（运行 `./scripts/generate-sparkle-keys.sh` 一键生成并复制到剪贴板） |

CI 会自动从导入的钥匙串里识别 `Developer ID Application` 和 `Developer ID Installer` 签名身份；当配置了 `SPARKLE_PRIVATE_KEY` 时，CI 会自动推导出对应的 `SUPublicEDKey` 写入 `Chime.app/Contents/Info.plist`，并对 `Chime-<version>.pkg` 进行 EdDSA 签名生成 `appcast.xml` 上传至 GitHub Release（`SUFeedURL` 固定指向 `releases/latest/download/appcast.xml`，无需额外配置 GitHub Pages）。

### 生成 Sparkle EdDSA 密钥（一次性）

```bash
./scripts/generate-sparkle-keys.sh
```

脚本会在本机钥匙串生成 `chime` 专用 Ed25519 密钥对，打印可公开提交的 `SUPublicEDKey`，并将私钥直接复制到剪贴板（不打印到终端），粘贴到 GitHub Secret `SPARKLE_PRIVATE_KEY` 即可。

---

## 三、触发发版

```bash
git tag v0.1.0
~/Documents/push-via-container.sh main refs/tags/v0.1.0
```

也可以先在 GitHub Actions 页面手动点 **Release DMG → Run workflow** 试跑整条构建链。
