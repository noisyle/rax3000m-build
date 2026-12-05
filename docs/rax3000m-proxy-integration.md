# RAX3000M PassWall 代理集成与编译侧约定

> 本文只讲**构建侧如何集成 PassWall**，以及切换服务端节点时运行时要对齐的参数。
> 凭据、订阅地址、节点域名一律脱敏，不在仓库中留存。

## 一、构建层与运行层解耦

`.config` 和 workflow 只提供“能力”：PassWall feed、xray-core、geo 数据、DNS、时间同步与内核模块。
它们**不包含**节点地址、UUID、订阅 URL 或协议参数。因此服务端从 VMess+WS 切到
VLESS+TLS+Vision（方案 D）时，构建层不需要改动；只改 PassWall 里的节点配置即可。

## 二、构建侧已就绪的能力

| 能力 | 来源 | 说明 |
|---|---|---|
| PassWall / xray-core | `passwall` + `passwall_packages` feed | arm64 原生；同名包按 feeds 顺序装**官方版本**（首个提供者生效，c091498 构建实证），`luci-app-passwall` 仅第三方主源提供 |
| geoip / geosite | `v2ray-geoip` / `v2ray-geosite` | 显式勾选；装到 `/usr/share/v2ray/` |
| 时间同步 | `chrony` | TLS 证书校验依赖准确时间；首启停 `sysntpd` |
| geo 自动更新 | `zz-rax3000m-passwall` | jsdelivr CDN，每日 4:00；字典序在 PassWall 自带预置之后 |
| 严格证书校验 | `ca-bundle` | 精简清单已确认保留 |

## 三、PassWall 节点参数约定（脱敏）

> **2026-12-05 实态更新**：当前生效订阅（JMS）的 VLESS 节点已全部升级为
> **VLESS + Reality**（不再是普通 TLS + fallbacks）。下表为运行时实测字段；
> 旧基线（普通 TLS、`SNI=<节点域名>`、无 Reality 参数）仅对旧自建订阅有效，已不引用。
> 字段名为 PassWall uci 选项（源：`util_xray.lua`/`util_sing-box.lua`），LuCI 表单同名。

| 字段 | 取值 | 说明 |
|---|---|---|
| 类型 / 核心 | VLESS / **sing-box** | 烤入镜像的 xray-core（26.3.27）低于 luci-app-passwall 26.337 的最低核心要求（26.9.9），**运行时以 sing-box 1.13.21（官方 packages feed，清华镜像可达）替代**；见 §六 |
| 端口 | `443` | |
| UUID | 由订阅提供 | 不写入仓库 |
| 传输 | `tcp` | |
| flow | `xtls-rprx-vision` | 必填 |
| TLS | `tls='1'` 且 **`reality='1'`** | stream_security=reality |
| SNI（serverName） | 订阅提供（`servername`） | Reality 伪装站点，严格校验 |
| reality_publicKey | 订阅提供（`reality-opts.public-key`） | 必填，缺失握手失败 |
| reality_shortId | 订阅提供（`reality-opts.short-id`） | 必填 |
| fingerprint | `chrome` | uTLS 模拟；PassWall 缺省即 chrome |
| ALPN | 无需显式指定 | Reality 流程不协商 h2（旧基线的 h1.1 约束随普通 TLS 废止） |
| 主节点引用 | `passwall.@global[0].node` | **新版字段**；旧版 `tcp_node/udp_node` 不再触发代理模式（实测「运行于非代理模式」） |

> OpenClash/mihomo 侧的 `client-fingerprint: chrome` 对应 PassWall 的 `fingerprint`
> 选项（缺省 chrome，可不写）；mihomo 特有字段其余不适用。

## 四、验证方法

1. **出口 IP 对比是金标准**：直连查一次出口 IP，走代理查一次；两者不同才证明真实翻墙。
   `generate_204` 返回 204 只能证明 TCP/TLS 通，不能证明代理生效。
2. **时间先校准**：证书严格校验依赖系统时间；先确认 `chrony` 已同步。
3. **回落页检查**：按 `<节点域名>` 访问站点应看到服务端回落内容；
   这是 VLESS+TLS+fallbacks 的正常形态，不是故障。
4. **ALPN 核对**：确认协商落在 `http/1.1`；若走 h2 会进入服务端更复杂的 h2c 分流路径。

## 五、变更影响矩阵

| 变更 | 是否改 `.config` / workflow | 是否改运行时 |
|---|---|---|
| 换节点地址 / UUID / 端口 | 否 | 是，改 PassWall 节点 |
| VMess+WS → VLESS+TLS+Vision | 否 | 是，改节点类型/flow/SNI/ALPN |
| 新增代理核心包 | 是 | 可能需要，且必须同步 workflow 防呆 |
| geo 更新源变更 | 否 | 是，改 `zz-rax3000m-passwall` |
| 证书 / 时间同步异常 | 否 | 查 `chrony` 与 `ca-bundle` |

## 六、核心与界面版本错位（2026-12-05 实测发现）

| 项 | 事实 |
|---|---|
| 现象 | PassWall 26.337（luci-app-passwall，passwall feed）生成的 Xray 配置含新语法（`version` 段 / `finalRules`），烤入镜像的 xray-core **26.3.27**（官方 packages feed）校验失败：`this config must be run on version 26.9.9 or higher` → 核心进程起不来，nft 规则把流量 REDIRECT 到无人监听的 1041 端口（流量黑洞，本机 wget 报 Operation not permitted） |
| 根因 | 同名包多 feed 提供时的取用顺序（§二）：xray-core 取官方版本，luci-app-passwall 取第三方版本——两个 feed 的版本节奏不同步 |
| 运行时解（已验证） | `apk add sing-box`（官方 packages feed，1.13.21-r1，清华可达）→ 节点 `type` 改 `sing-box` → 全部 Reality 功能实测通过 |
| 构建侧解（待办） | 三选一：feeds 顺序把 passwall_packages 前置 / .config 显式 provider 选择 / 预置 sing-box 为默认核心。详见 `run11-flash-findings-20261205.md` §四 #3 |
| 伴生问题 | 构建侧 passwall 两个 feed 的 URL 被烤入运行时 `/etc/apk/repositories.d/distfeeds.list`，但清华镜像无此二 feed → 每次 apk 操作双 404 警告（不影响官方源功能），预置中应删除 |

## 七、合规

以上仅用于自有测试环境的运维与固件维护；实际使用请遵守相关法律法规。
