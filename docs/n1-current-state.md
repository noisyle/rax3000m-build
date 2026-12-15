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

> 2026-12-15 SSH 只读实测已修正下方旧口径。完整链路图、进程参数与判定原则见
> `docs/n1-proxy-options.md` §DNS 方案定稿。要点：dnsmasq(53) 是唯一入口，
> passwall 只注入 conf-dir 不接查询；chinadns-ng -l 15354 的国内组 `-c` 指向
> smartdns:6053（不是并联冗余），境外组 `-t` 指向 dns2tcp:15353 → 8.8.8.8。
> **现役 smartdns 不能取消**——停掉会瘫痪国内解析。

```text
dnsmasq(53)  ← 唯一入口，仅 1 个进程
  ├─ 001-server.conf 逐域名硬编码：国内域名→smartdns:6053；境外域名→dns2tcp:15353
  └─ 其余域名(all-servers 并发)：
       ├─ 直连 smartdns:6053 → 119.29 / 223.5.5.5（国内组）
       └─ chinadns-ng:15354
            ├─ 国内(chnlist/chnroute) → -c smartdns:6053
            └─ 国外 → -t dns2tcp:15353 → 8.8.8.8
```

`filter_aaaa=1`、`rebind_protection=0`。现役 passwall 4.72-2，`dns_mode=dns2tcp`、
`chinadns_ng=1`、default_tag=`smart`、`acl_enable=0`（无 ACL 独立 dnsmasq）。
实测解析：baidu→110.242.x（国内 IP）；google→142.251.x（干净境外 IP）。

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
