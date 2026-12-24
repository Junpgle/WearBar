# WearBar

> 本项目是 **CountDownTodo** 生态的一部分（[Junpgle/CountdownTodo](https://github.com/Junpgle/CountdownTodo)），作为其健康板块的 macOS 菜单栏桌面与数据同步组件，共享同一套 `CDT-server` 账号体系、OAuth 2.1 与 `/mcp` 端点。

将**华为运动健康（Huawei Training Camp）**数据做成原生 macOS 菜单栏常驻程序 + 4 页签完整健康面板，并直接同步到内置固定的 **CDT-server**（`https://api-cdt.junpgle.dev`），复用其账号体系、OAuth 2.1 与 `/mcp` 端点供 ChatGPT / Claude 等 AI 客户端实时读取。

```
华为运动健康 Web API
        ▲
        │ (本机钥匙串凭证 WearBar.HTC，绝不上传)
        ▼
WearBar.app (原生 SwiftUI MenuBarExtra + Charts 完整面板 + WKWebView)
        │
        │ HTTPS GET /api/wearbar/cursor + POST /api/wearbar/sync
        │ (CDT 账号登录获取 JWT，保存于钥匙串 WearBar.CloudToken)
        ▼
CDT-server (https://api-cdt.junpgle.dev)
        │
        │ HTTPS /mcp  (OAuth 2.1)
        ▼
ChatGPT / Claude / 其他 Remote MCP 客户端（调用 query_health）
```

---

## 界面预览

> 注：截图中体重与 BMI 已做脱敏处理；另：主播身体素质较弱，数据仅供参考（

| 菜单栏 Popover | CDT 云同步设置 |
| :---: | :---: |
| <img src="docs/screenshots/popover.jpg" alt="菜单栏 Popover" width="320" /> | <img src="docs/screenshots/settings.jpg" alt="CDT 云同步设置" width="360" /> |

| 仪表盘 | 数据分析 |
| :---: | :---: |
| ![仪表盘](docs/screenshots/dashboard.jpg) | ![数据分析](docs/screenshots/analytics.jpg) |

| 运动记录 | 日历 |
| :---: | :---: |
| ![运动记录](docs/screenshots/activities.jpg) | ![日历](docs/screenshots/calendar.jpg) |

---

## 目录结构

- `macos/` — 纯原生 SwiftUI macOS 应用（macOS 26+，SwiftPM 构建）
  - **菜单栏 Popover**：昨晚睡眠评分/分期、静息心率 & HRV（含个人基准范围）、跑力/状态/VO2max/负荷/体重精简条、可点击的最近运动列表、**完整面板**入口，以及底部时段问候（显示 CDT 用户名，未登录时回退本机用户名）
  - **完整健康面板（4 个 Tab，内置 SwiftUI `Charts`）**：
    - **仪表盘**：睡眠分期时间线图、静息心率 7 日曲线、HRV 折线 + 个人基准阴影带、跑力指数与成绩预测、训练指数（体能/疲劳）、负荷趋势、VO2max & 体重/BMI、心率区间表、个人最佳 (PB)、最近运动
    - **数据分析**：支持 `最近 1 周` / `最近 4 周` / `最近半年` / `最近 1 年` / `自定义日期范围`，展示跑步能力、训练负荷、训练/体能/疲劳三曲线、静息心率、HRV（含基准）、睡眠评分、配速区间分布、体重趋势
    - **运动记录**：支持按 `周` / `月` / `年` / `全部` 筛选与每日距离柱状图，**点击任一运动可展开详情面板**查看高频曲线（心率 / 配速 / 步频 / 海拔）、每公里分段配速与配速区间占比
    - **日历**：月视图展示每日运动公里数、睡眠分、静息心率徽标；点击任意日期查看当日睡眠/心率/HRV/负荷与运动详情
  - **授权与云同步**：内置 `WKWebView` 授权窗口（默认打开 `https://health.cloud.huawei.com/TrainingCamp#/dashboard`），**并自动导入本机 `HuaweiTrainingCampMCP` 钥匙串凭证**；云同步地址内置固定为 `https://api-cdt.junpgle.dev`，直接使用 CDT 账号登录（邮箱 + 密码 + Turnstile 人机验证）即可同步

---

## 1. 构建并运行 macOS 应用

需要 macOS 26+ 与 Xcode / Swift 5.10+。

```bash
cd macos
swift test
./scripts/build_app.sh
open dist/WearBar.app
```

---

## 2. 登录与同步到 CDT-server

应用已内置固定服务器地址 `https://api-cdt.junpgle.dev`，无需手动填写服务地址或 Token：

1. 打开 `设置 → 华为授权`，通过内置浏览器完成授权（或导入本机 `HuaweiTrainingCampMCP` 凭证）。
   - 更新后 WearBar 会从本机钥匙串恢复华为会话。若 macOS 询问是否允许读取 `WearBar.HTC`，请确认应用来源后允许。取消或暂时无法读取时，点「重试读取钥匙串」即可重试，无需先清除凭证。主动清除后不会再自动导入旧凭证。
   - 「未连接 CDT 云同步」只表示未连接 CDT。华为授权状态可在「设置 → 华为授权」查看。
   - 可选：在授权窗口点击「记住账号」或在 `设置 → 华为授权` 中保存华为账号密码至本机钥匙串（`WearBar.HuaweiLogin`），开启「无人值守自动填充并登录」后，授权窗口会自动填充并提交登录；当凭证返回 HTTP 401 时会在后台尝试静默续期（若检测到验证码 / 二次验证会立即停止并提示手动登录，带 10 分钟冷却保护）。
   - 可选：在 `设置 → 菜单栏 → 启动` 中开启「开机自动启动」（基于 macOS `SMAppService.mainApp`）。
2. 打开 `设置 → CDT 云同步`，输入 CDT 账号邮箱与密码，点击「登录并获取凭证」并完成人机验证。
3. 登录后即可点击「测试连通性」「增量同步」「全量同步」，或开启「刷新后自动同步至 CDT-server」。
   - 同步接口：`GET /api/wearbar/cursor` + `POST /api/wearbar/sync`
   - 支持本地 SHA-256 指纹去重与云端 LWW 增量同步，无变化时自动跳过上传。

---

## 3. 接入 ChatGPT / 其他云端 MCP 客户端

WearBar 直接复用 CDT-server 的账号体系、OAuth 2.1 与 `/mcp` 端点：

- **Server URL**：`https://api-cdt.junpgle.dev/mcp`
- **认证**：CDT-server OAuth 2.1
- **健康数据工具**：同步完成后，ChatGPT / Claude 等客户端调用 `query_health` 即可读取健康数据。

---

## 4. 安全与隐私说明

- 华为凭证（`Authorization` / `x-client-id` / `Cookie`）仅保存在本机 macOS 钥匙串（`WearBar.HTC`），绝不上传至云端或写入日志。
- 若启用华为账号自动填充，账号与密码仅保存在本机 macOS 钥匙串（`WearBar.HuaweiLogin`），仅限 `https://*.huawei.com` 登录页填充，绝不上传或写入日志。
- CDT 账号密码仅用于请求登录接口获取会话 JWT，不会保存在本地；签发的 JWT 安全存储在 macOS 钥匙串（`WearBar.CloudToken`）中。

---

## 免责声明

本项目为个人独立开源项目，与**华为技术有限公司（Huawei Technologies Co., Ltd.）**及**华为运动健康（Huawei Health）**没有任何关联、合作、赞助或官方授权关系。文中提及的“华为”、“Huawei”及相关产品名称均仅用于说明兼容性与数据来源，其商标与权利归各自所有者所有。

---

## 自动发布与打 Tag

仓库已配置本地一键打 Tag 脚本与 GitHub Actions 自动构建发布工作流（`macos-26`）：

- **方式一：本地一键打 Tag 并触发发布**
  ```bash
  ./scripts/release.sh 0.1.0 --push
  ```
  脚本会自动运行 `swift test`、更新 `VERSION`、创建附注 Tag（`v0.1.0`）并推送到 `origin`，随后自动触发 GitHub Actions 的 `Release` 工作流（支持 `--dry-run` 预演）。
- **方式二：GitHub Actions 手动触发**
  打开仓库 `Actions → Release → Run workflow`，填写版本号（如 `0.1.0`）即可自动打 Tag、测试、打包并发布。
- **发布产物**
  - `WearBar-<version>-arm64.dmg`（内含 `Applications` 快捷方式）
  - `WearBar-<version>-arm64.zip`
  - `SHA256SUMS.txt`
  - 为使 macOS 在更新后识别同一应用，正式发布请持续使用同一团队的 Developer ID Application 签名。配置 `MACOS_CERT_P12_BASE64` 和 `MACOS_CERT_PASSWORD` 后，打包脚本会使用发布钥匙串中唯一有效的签名身份。存在多个身份时请指定 `MACOS_CODESIGN_IDENTITY`。
  - 未配置发布证书时使用临时签名（ad-hoc），每次升级都可能再次请求钥匙串访问权限。首次打开若系统提示无法验证开发者，可执行：
    ```bash
    xattr -cr /Applications/WearBar.app
    ```
- **CI 检查**：`.github/workflows/ci.yml` 会在 `main` 分支的 `macos/**` 变更与 PR 时自动运行 `swift test`。

---

## 参考与致谢

- [yinxu-xiong/huawei-training-camp-mcp-connector](https://github.com/yinxu-xiong/huawei-training-camp-mcp-connector)（`HuaweiTrainingCampMCP`）：华为运动健康训练营 Web API 协议、数据解析及本机 Keychain 凭证格式参考该项目。
- [Junpgle/CountdownTodo](https://github.com/Junpgle/CountdownTodo)：本项目作为 CountDownTodo 健康板块的 macOS 桌面与数据同步组件。
