# N1 现役状态只读调研（2026-12-11）

> 来源：`root@192.168.188.1` SSH 只读采集（公钥认证修复后），未改任何配置。
> 用途：作为 `n1-s905d-minimal` 新固件的迁移对照基线，而非配置导入源。
> 现役固件与自编译产物的关系：**另起炉灶替换**（lean/opkg → 官方主线/apk，内核 5.15 → 6.12），不是增量升级。

## 固件与内核

| 项 | 值 |
|---|---|
| 固件 | OpenWrt R24.01.26 by flippy（87+o 版，2024-01-27 发布） |
| 内核 | `5.15.148-flippy-87+o` |
| 基座 | `coolsnowwolf/lede`（Lean，opkg 体系） |
| 打包源 | `unifreq/openwrt_packit` |
| 生命周期 | 2024 初快照；flippy 最新停更于 2024-07（90 版） |
| SSH 服务 | **OpenSSH sshd**（非 dropbear） |

**SSH 公钥认证修复**：公钥须放 `/root/.ssh/authorized_keys`，不是 `/etc/dropbear/authorized_keys`。修复命令（已由用户执行，代理未改配置）：

```sh
mkdir -p /root/.ssh
cp /etc/dropbear/authorized_keys /root/.ssh/authorized_keys
chmod 700 /root/.ssh
chmod 600 /root/.ssh/authorized_keys
```

## 网络拓扑（旁路由标准模式）

| 项 | 值 |
|---|---|
| N1 br-lan | `192.168.188.1/24` |
| N1 自身默认路由 | via `192.168.188.254`（上游主路由） |
| ip_forward | `1` |
| DHCP | N1 dnsmasq 发 `.2–.101/24`，12h；**未配 `dhcp_option=3`** → 下发网关 = N1 自身 |
| 客户端实测 | 网关与 DNS 均指向 `192.168.188.1` |
| 静态路由 | `192.168.199.0/24 via .199`、`192.168.177.0/24 via .177` |
| 其他接口 | `docker0=172.31.0.1/24`、VPN（utun/ipsec） |
| 物理口 | 单 eth0，无 WAN 口、不跑 NAT |

## DNS 链

```text
dnsmasq(53)
  → 127.0.0.1#6053 smartdns
      → 国内组：119.29.29.29 / 223.5.5.5
  → passwall 注入 conf-dir：server=127.0.0.1#15354 + all-servers
  → chinadns-ng 在 127.0.0.1 参与分流
  → dns2tcp -L 15353
```

`filter_aaaa=1`、`rebind_protection=0`。

## 代理

| 项 | 值 |
|---|---|
| 软件 | passwall `4.72-2`，`enabled=1` |
| 主节点 | VLESS + Reality + `xtls-rprx-vision` |
| SNI | `<节点域名>`（脱敏） |
| 地址 | `<节点地址>:443`（脱敏） |
| fingerprint | `chrome` |
| TLS | `allowInsecure=1`（**待正名**——目标应恢复证书校验） |
| UDP | 节点=tcp（走 TCP） |
| `tcp_redir_ports` | 精选端口（22,25,53,…80,443） |
| `udp_redir` | `1:65535`，但 443 排除 |

## 软件栈与资源

| 项 | 值 |
|---|---|
| 软件栈 | Lean/opkg 全家桶：docker 24.0.7 + dockerman、openclash、passwall + passwall2、smartdns、v2ray-server、zerotier、miniupnpd、amlogic 在线升级 |
| 时间同步 | 无 chrony，busybox sysntpd 系 |
| 内存 | 1853 MB total / 265 MB used / 1.4 GB available |
| overlay | 960 MB 已用 625 MB（71%），剩 249 MB |
| uptime | 8 天+ |

## 迁移检查清单（换官方主线 apk 时必须重配）

| 项 | 处理 |
|---|---|
| DHCP 网关口径 | 复现"网关 = N1 自身"；不要写 `dhcp_option=3` |
| DNS 链 | 按 `n1-build-design.md` §首启预置建骨架，smartdns/chinadns-ng/dns2socks 待代理方案定稿后接回 |
| PassWall 节点 | 参数脱敏记录；`allowInsecure=1` 需配合 chrony 正确对时后改为校验 |
| 静态路由 | 两条 `/24` 路由手工补回 |
| docker 数据 | 现役 overlay 625 MB（71%）多为容器数据，**不随固件迁移**，需单独备份 volume |
| SSH 公钥 | 新体系注意 OpenSSH `/root/.ssh/authorized_keys` 路径 |
| 无线 | 旁路由不开 AP6255 |
| 时区/NTP | `Asia/Shanghai` + chrony iburst 多源 |

## 结论

现役机是 lean/opkg 生态（与 Cloud-N1-OpenWrt 同源），新固件换官方主线 apk 是另起炉灶。配置不可整文件导入，只按上表逐项重建；重建后须实测网关、DNS 链、代理出口 IP 三项闭环。
