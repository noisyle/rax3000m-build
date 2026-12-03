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

按 `<订阅地址>` 生成的小订阅导入后，核对以下字段：

| 字段 | 取值 | 说明 |
|---|---|---|
| 类型 / 传输 | VLESS / `tcp` | 不再是 WebSocket，没有 `path` 字段 |
| 端口 | `443` | 与服务端 Xray 独占端口一致 |
| UUID | 由订阅提供 | 不写入仓库 |
| 传输安全 | TLS | 普通 TLS，不是 Reality |
| SNI | `<节点域名>` | 严格校验；填 IP 或留空会握手失败并落到回落页 |
| flow | `xtls-rprx-vision` | 必填；留空退化为普通 VLESS |
| ALPN | `http/1.1` | 与服务端一致；不要协商 h2 |
| 其他 Reality 参数 | 不填 | 不需要 publicKey / shortId / client-fingerprint |

> `client-fingerprint` 是 mihomo 客户端侧字段；PassWall/xray 侧不需要它。
> 订阅基线以自建 `<订阅地址>` 为准，旧 VMess+WS 订阅已下线，不再引用。
> 第三方转发入口（301 跳转）仅作备用，协议类型与节点数量不可控。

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

## 六、合规

以上仅用于自有测试环境的运维与固件维护；实际使用请遵守相关法律法规。
