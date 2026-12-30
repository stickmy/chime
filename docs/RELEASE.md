# Chime (清韵) 发布、签名与公证指南

通过推送 `v*` 标签即可触发 GitHub Actions（`.github/workflows/release.yml`）在 `macos-26` 上自动完成：

1. 拉取 `librime 1.19.0` 通用二进制与 `rime-ice` 雾凇拼音内置词库
2. 运行 `swift test`
3. 编译 `arm64 + x86_64` Universal 通用 `Chime.app`（启用 Hardened Runtime）
4. 打包系统一键安装器 `Chime.pkg` 与压缩镜像 `Chime-<version>.dmg`
5. 使用 Apple Developer ID 签名并提交 Apple Notarization 公证 + 装订票据（Staple）
6. 自动创建 GitHub Release 并上传 `Chime-<version>.dmg` 与 `.sha256` 校验文件

---

## 一、准备 Apple Developer 证书（一次性操作）

在你的 Apple Developer 账号（[Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources/certificates/list)）中确认并下载安装到本机「钥匙串访问」的 **两张证书**：

1. **Developer ID Application**（用于给 `Chime.app`、`RimeLiquidPreferences.app`、`librime*.dylib` 及 `Chime.dmg` 签名）
2. **Developer ID Installer**（用于给 `Chime.pkg` 安装包签名）

在「钥匙串访问 → 登录 → 我的证书」里同时选中这两张证书（展开确认各自包含私钥），右键 **导出 2 个项目…** 保存为单个 `chime-certs.p12`（设一个强密码），然后转成 Base64：

```bash
base64 -i chime-certs.p12 | pbcopy
```

> 也支持分别导出 `Developer ID Application` 和 `Developer ID Installer` 两份 `.p12`，见下方可选 Secrets。

---

## 二、配置 GitHub Repository Secrets

打开仓库 `Settings → Secrets and variables → Actions → New repository secret`，配置以下 Secrets：

### 必填（签名）
| Secret 名称 | 说明 |
|---|---|
| `APPLE_CERT_P12` | 上一步导出的合并 `.p12` 的 Base64 内容（同时含 App 与 Installer 证书） |
| `APPLE_CERT_PASSWORD` | 导出 `.p12` 时设置的密码 |

> 如果你是分开导出的两份 `.p12`，也可以改填 `APPLE_CERT_APP_P12` / `APPLE_CERT_APP_PASSWORD` 与 `APPLE_CERT_INSTALLER_P12` / `APPLE_CERT_INSTALLER_PASSWORD`；CI 会自动从导入的钥匙串里识别签名身份，无需手填证书全名。

### 必填（Apple 公证，任选其一）

**方式 A（推荐 — App Store Connect API Key，永不过期无需二次验证）：**
在 [App Store Connect → 用户和访问 → 集成 → App Store Connect API](https://appstoreconnect.apple.com/access/integrations/api) 生成一个密钥（Developer 权限），下载 `.p8` 后运行 `base64 -i AuthKey_XXXXXX.p8 | pbcopy`：

| Secret 名称 | 说明 |
|---|---|
| `APPLE_NOTARY_KEY_P8` | `.p8` 私钥文件的 Base64 内容 |
| `APPLE_NOTARY_KEY_ID` | Key ID（10 位字母数字） |
| `APPLE_NOTARY_ISSUER_ID` | Issuer ID（UUID） |

**方式 B（Apple ID + App 专用密码）：**
在 [account.apple.com](https://account.apple.com) 生成一个 App 专用密码：

| Secret 名称 | 说明 |
|---|---|
| `APPLE_NOTARY_APPLE_ID` | Apple ID 邮箱 |
| `APPLE_NOTARY_PASSWORD` | App 专用密码（`xxxx-xxxx-xxxx-xxxx`） |
| `APPLE_TEAM_ID` | 10 位 Apple Developer Team ID |

---

## 三、触发发版

打一个 `v` 开头的语义化版本 tag 并推送即可自动出包发 Release：

```bash
git tag v0.1.0
~/Documents/push-via-container.sh main refs/tags/v0.1.0
```

也可以先在 GitHub Actions 页面手动点 **Release DMG → Run workflow**（勾选 `skip_notarization` 可在配置证书前先试跑整条构建链并下载 Artifact 验包）。
