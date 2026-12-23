# WearBar

将**华为运动健康（Huawei Training Camp）**数据做成原生 macOS 菜单栏常驻程序 + 4 页签完整健康面板，并同步到自己的阿里云后端作为 **Remote MCP** 供 ChatGPT / Claude 等 AI 客户端实时读取。

```
华为运动健康 Web API
        ▲
        │ (本机钥匙串凭证，绝不上传)
        ▼
WearBar.app (原生 SwiftUI MenuBarExtra + Charts 完整面板 + WKWebView)
        │
        │ HTTPS POST /api/v1/sync  (Bearer WEARBAR_SYNC_TOKEN)
        ▼
阿里云 ECS: wearbar-cloud (FastAPI + SQLite + FastMCP)
        │
        │ HTTPS /mcp/  (Bearer WEARBAR_MCP_TOKEN，只读)
        ▼
ChatGPT / Claude / 其他 Remote MCP 客户端
```

---

## 目录结构

- `macos/` — 纯原生 SwiftUI macOS 应用（macOS 14+，SwiftPM 构建）
  - **菜单栏 Popover**：昨晚睡眠评分/分期、静息心率 & HRV（含个人基准范围）、跑力/状态/VO2max/负荷/体重精简条、可点击的最近运动列表、**完整面板**入口
  - **完整健康面板（4 个 Tab，内置 SwiftUI `Charts`）**：
    - **仪表盘**：睡眠分期时间线图、静息心率 7 日曲线、HRV 折线 + 个人基准阴影带、跑力指数与成绩预测、训练指数（体能/疲劳）、负荷趋势、VO2max & 体重/BMI、心率区间表、个人最佳 (PB)、最近运动
    - **数据分析**：支持 `最近 1 周` / `最近 4 周` / `最近半年` / `最近 1 年` / `自定义日期范围`，展示跑步能力、训练负荷、训练/体能/疲劳三曲线、静息心率、HRV（含基准）、睡眠评分、配速区间分布、体重趋势
    - **运动记录**：支持按 `周` / `月` / `年` / `全部` 筛选与每日距离柱状图，**点击任一运动可展开详情面板**查看高频曲线（心率 / 配速 / 步频 / 海拔）、每公里分段配速与配速区间占比
    - **日历**：月视图展示每日运动公里数、睡眠分、静息心率徽标；点击任意日期查看当日睡眠/心率/HRV/负荷与运动详情
  - **授权与安全**：内置 `WKWebView` 授权窗口（默认打开 `https://health.cloud.huawei.com/TrainingCamp#/dashboard`），**并自动导入本机 `HuaweiTrainingCampMCP` 钥匙串凭证**
- `cloud/` — 阿里云 ECS 后端（FastAPI + SQLite WAL + FastMCP 4.x Streamable HTTP）
  - `GET /health`：健康检查
  - `POST /api/v1/sync`：幂等同步入口（Bearer Token 鉴权，自动兼容旧库迁移）
  - `GET /api/v1/status`：今日概览 JSON（Bearer Token 鉴权）
  - `/mcp/`：只读 Remote MCP（Streamable HTTP，支持 `Authorization: Bearer <token>` 或 `?token=<token>`）

---

## 1. 构建并运行 macOS 应用

需要 macOS 14+ 与 Xcode / Swift 5.10+。

```bash
cd macos
swift test
./scripts/build_app.sh
open dist/WearBar.app
```

---

## 2. 部署阿里云后端（Docker Compose + Caddy HTTPS）

```bash
cd cloud
cp .env.example .env
python3 -c "import secrets; print('WEARBAR_SYNC_TOKEN=' + secrets.token_urlsafe(32))"
python3 -c "import secrets; print('WEARBAR_MCP_TOKEN=' + secrets.token_urlsafe(32))"
# 填入 .env，并按需配置 Caddyfile + 取消 docker-compose.yml 中 caddy 注释
docker compose up -d --build
curl https://wearbar.example.com/health
```

---

## 3. 接入 ChatGPT / 其他云端 MCP 客户端

- **Server URL**：`https://wearbar.example.com/mcp/`
- **Transport**：Streamable HTTP
- **Auth**：Bearer Token = `WEARBAR_MCP_TOKEN`（或 `?token=<WEARBAR_MCP_TOKEN>`）

### 已暴露的 10 个只读 MCP 工具

| 工具 | 说明 |
| --- | --- |
| `get_today_status` | 今日总览（睡眠、静息心率、HRV + 基准、VO2max、体重/BMI、跑力、训练负荷、7 日训练汇总、最后同步时间） |
| `get_sleep_records(days=14)` | 最近 N 天睡眠记录（分期分钟数、评分、效率、入睡耗时、夜醒次数） |
| `get_resting_heart_rate(days=28)` | 静息心率（`restBpm`）汇总与按天明细 |
| `get_hrv_stats(days=28)` | 夜间 HRV（`avgHrv` 及个人基准范围 `baseline`）汇总与按天明细 |
| `get_body_metrics()` | 最新 VO2max、体重（kg）、BMI 与心率区间配置 |
| `get_training_load_and_index(days=28)` | 训练负荷、跑力指数、训练指数、体能指数与疲劳指数趋势 |
| `get_athletic_performance()` | 最新跑力指数、状态、体能、疲劳、排名与各距离预测成绩（秒） |
| `get_personal_bests(activity_type="running")` | 个人纪录 PB |
| `get_recent_activities(limit=10, lookback_days=30)` | 最近运动记录（含 `load_peak`、`pace_map`、`pace_zones`） |
| `get_training_period_summary(lookback_days=7)` | 周期训练汇总（距离、时长、总负荷、配速、卡路里、爬升/下降、心率） |

---

## 4. 安全与隐私说明

- 华为凭证（`Authorization` / `x-client-id` / `Cookie`）仅保存在本机 macOS 钥匙串，绝不上传至阿里云。
- 写入同步接口（`WEARBAR_SYNC_TOKEN`）与 AI 读取接口（`WEARBAR_MCP_TOKEN`）使用独立 Token 隔离。
