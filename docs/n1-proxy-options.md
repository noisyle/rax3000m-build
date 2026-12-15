# N1 科学上网方案（2026-12-14 定稿）

> 结论：采用 **PassWall + xray**，供给形态**照抄 RAX `main` 阶段 2 实机验证配方**
> （app+i18n+Nftables_TP+unzip+ip-full+ca-certificates 烤入，缺口四件由钉版第三方
> feed 供料，geo/核心走页面渠道）。用户 2026-12-14 拍板三件事：
> ① 保持单口旁路由（不开 WiFi、不启用 USB 网卡）；② 跳过 LED 屏（N1 无可编程屏）；
> ③ 代理依赖照 RAX 烧入「无法在线安装」的部分。
> 构建侧实现见仓库根 `.config` 的 Layer 1 段与 `.github/workflows/build.yml`。

## 为什么这样定：三层校准

### 1. 驱动层不需要改代码（容易被误解的一层）

N1 的内核模块是 `ophub` 打包器**整包注入** flippy 6.12.121 的 `modules-*.tar.gz`
（先删 rootfs 自带 `/lib/modules/*` 再灌），3514 个 `.ko` 全部进镜像——无线 brcmfmac、
37 种 USB 网卡驱动、nft 转发族、VFD 全都在盘上。`.config` 里的 `CONFIG_PACKAGE_kmod-*`
选什么对最终驱动集合**没有影响**。因此：

- "保留 N1 所需驱动 / 去掉其他盒子驱动"在**镜像打包层做不到**，除非自编内核树（放弃
  ophub 预编译包、长期维护内核，成本远超收益）；
- 有效控制层是**运行期加载**：`files/etc/modules.d/` 只放 N1 要加载的模块名，没加载的
  `.ko` 不占内存、只占 flash，而 N1 是 2048MiB rootfs 分区，flash 不是约束；
- USB 网卡驱动（r8152/asix/ax88179/cdc_ether/dm9601/smsc95xx 等 37 种）已在内核包，
  且用户已确认保持单口旁路由，不需要启用；
- brcmfmac 与 AP6255 固件（`brcmfmac43455-sdio.phicomm,n1.*`）已随 flippy 包提供，
  旁路由定位下不开 AP，保留在位备用即可。

### 2. LED 屏：N1 没有可编程屏

现役机只读实测：只有 `/dev/i2c-0`、无 framebuffer、`openvfd.ko` 在内核包但未加载、
无 `/etc/openvfd.conf`；前面板只有一个 PHICOMM 单色指示灯（电源指示）。openvfd 是给
带 VFD 数码管的其他盒子用的，N1 无对应硬件。用户 2026-12-14 确认"记混机型，跳过"，
不引入任何 LED 驱动。

### 3. 代理层：照抄 RAX，且 N1 反而更宽松

RAX 上 sing-box 的死路是 overlay 仅 ~80MiB，87MB 二进制过不了 `api.lua` 的裸 `df`
预检；N1 是 2048MiB overlay，不存在这个约束。但仍选 RAX 已定案的 **xray + unzip**
路线，因为它是 main run#12→#23 实机全页面验证通过的配方，不重新踩 sing-box 的坑。

## 现役基线（只读调研所得）

| 项 | 现役值 |
|---|---|
| 代理软件 | passwall `4.72-2`，enabled=1 |
| 主节点 | VLESS + Reality + `xtls-rprx-vision` |
| SNI / 地址 | `<节点域名>` / `<节点地址>:443`（脱敏） |
| fingerprint | chrome |
| TLS | `allowInsecure=1`（新体系改为严格校验；chrony 已就位） |
| UDP | 节点=tcp，走 TCP |
| DNS 链 | dnsmasq → smartdns → passwall conf-dir（chinadns-ng / dns2tcp） |

现役是 lean/opkg 全家桶，新体系为官方主线 apk，**配置不可整文件导入**，只能按
`n1-current-state.md` 的清单逐项重建。

## 供给分层（构建侧 vs 运行侧）

| 层 | 内容 | 来源 |
|---|---|---|
| 烤入·底座 | dnsmasq-full（nftset）、kmod-tcp-bbr、chrony、ca-certificates、BBR+fq_codel sysctl | 官方 feed / `files/` |
| 烤入·app + i18n | luci-app-passwall + luci-i18n-passwall-zh-cn（26.12.1-1） | `passwall_luci@7b42a315` 钉版 feed；LuCI 软件页对第三方签名 apk 拒装，app 是重刷恢复路径唯一无法页面化步骤，故烤入 |
| 烤入·缺口四件 | chinadns-ng / dns2socks / tcping / ipt2socks | `passwall_packages@1ad2270` 钉版 feed（官方源无；= LUCI_DEPENDS + Nftables_TP select 硬需） |
| 烤入·隐性依赖 | unzip | 官方 feed；App Update 解 xray zip 唯一工具（api.lua 硬探测 `command -v unzip` 无 fallback，busybox 无此 applet） |
| 烤入·依赖一致性 | ip-full | 官方 feed；app 的 `LUCI_DEPENDS` 含 `+ip-full`，不显式选会与 defconfig 默认的 ip-tiny 发生 world 冲突 |
| 烤入·预置 | `files/etc/uci-defaults/zz-n1-passwall`：geo 更新源 jsdelivr + 每日 4:00 cron | 仓库 `files/`；app 烤入后首启配置已由 app 的 uci-defaults 生成，`zz-` 前缀保证在其后执行 |
| 运行时·geo 数据 | v2ray-geoip / v2ray-geosite | 不烤：静态快照会静默过时（geo 自动更新默认关），重刷后 LuCI 软件页官方源直装 |
| 运行时·核心 | xray 裸二进制（App Update 页直下 XTLS/Xray-core release） | 不烤：上游包硬依赖 kmod-inet-diag（25.12 armsr generic 内核不编 = 死路）；落 `/usr/bin/xray` |
| 运行时·订阅节点 | VLESS+Reality+Vision（参数脱敏，不入库） | PassWall 页导入订阅或 uci 建 `nodes` 节点 |

**INCLUDE_ 组件全钉 off**（16 项，见 `.config`）：aarch64 上 SingBox/Xray 等 default y
会 select 官方核心包 + 数 MB 组件，必须显式 not set；Verify 有 16 项逐个断言守门，
`Iptables_Transparent_Proxy` 被回填 =y 也会报错（fw4 系统应走 Nftables_TP）。

## 已确认的硬约束（RAX 经验，跨机型有效）

1. **隐性依赖审计**：App Update 脚本写死命令时，不在显式依赖清单里的工具会卡死流程
   （RAX 的 `unzip` 案例）。定稿清单已覆盖 app / 四件 / unzip / ip-full / ca-certificates。
2. **时间前提**：`allowInsecure=1` 往往是为了绕过证书校验失败；chrony + iburst 正确对时后
   改严格校验（本项目已烤 chrony + ca-certificates）。
3. **DNS 链顺序**：现役 `dnsmasq → smartdns → conf-dir(passwall)` 有明确分流语义；
   新体系默认由 PassWall 接管 conf-dir，smartdns 走运行时可选安装（`INCLUDE_SmartDNS` 钉 off）。
4. **旁路由转发**：`ip_forward=1` + firewall LAN→LAN forward + DHCP 网关指向 N1 自身，
   是代理生效前提，先于代理软件部署（`99-n1-custom` 已实现）。
5. **feeds 供料顺序**：官方 feed 在前、第三方 scoped install 在后；`^sha` 钉版语法。
6. **verify 前置**：`ipt2socks` 是 Nftables_TP 的 Kconfig select 项，feeds install 漏建
   symlink 时 select 会静默忽略（run#22 实证），故 Verify 显式断言其 `=y`。

## 重刷后恢复路径（全页面化）

1. 刷入本固件 → 首启 `99-n1-custom`（LAN/DHCP/转发/DNS 兜底）+ `zz-n1-passwall`（geo 源）
   自动执行 → PassWall app 与界面已在镜像里，无需装 app。
2. LuCI「服务→PassWall」导入订阅（base64 URI 原生支持）或建节点：
   `config nodes '<id>'`（**复数**）、`type=xray`、`protocol=vless`、`flow=xtls-rprx-vision`、
   `tls=1`/`reality=1`、`tls_serverName=<sni>`、fingerprint=chrome、
   `@global[0].node='<id>'`（新版字段）、`enabled=1`。
3. 「App Update」页在线装 xray 核心（XTLS/Xray-core，zip → 依赖烤入的 unzip）。
4. 软件页官方源装 v2ray-geoip / v2ray-geosite（仅 `_shunt` 分流节点需要；单 VLESS 节点
   的 chnroute 走文本 IP 表，可不装）。
5. 验收金标准：境外 IP echo 走代理显示节点 IP、境内 IP echo 显示本地出口；
   `nft list table inet passwall` 有 dstnat/mangle 链。⚠️ 上游若还挂着 K2P ShellCrash，
   direct 查询会被污染，验收前需暂停上游代理（RAX `proxy-integration.md` §四）。

## DNS 方案定稿：passwall + chinadns-ng + adblock-fast 协同（2026-12-15）

> 决定：新固件 DNS 分流后端固定为 **chinadns-ng**（不烤 smartdns，
> `INCLUDE_SmartDNS` 钉 off），并把 `dns_redirect` 钉为 `0` 为**用户按需安装
> adblock-fast** 让路。adblock-fast 本身**不烤入**，由用户在软件页自行安装。
> 实现落在 `files/etc/uci-defaults/zz-n1-passwall`，build.yml 有对应门禁。

### 1. 现役 N1 实测链路（只读核实，root@192.168.188.1）

本节推翻本文上方"现役基线"表里 `dnsmasq → smartdns → conf-dir` 的旧口径，
以 2026-12-15 SSH 实测为准：

| 项 | 实测值 |
|---|---|
| passwall 版本 | `luci-app-passwall 4.72-2`（老版） |
| `dns_mode` | `dns2tcp`；`chinadns_ng=1`，default_tag=`smart` |
| chinadns-ng 命令行 | `-l 15354 -c 127.0.0.1#6053 -t 127.0.0.1#15353`，国内组 `-c` **正是 smartdns:6053** |
| smartdns | `enabled=1`，`port=6053`，仅 119.29 / 223.5.5.5 国内上游 |
| dnsmasq 进程数 | **1 个**（`/usr/sbin/dnsmasq -C /var/etc/dnsmasq.conf.cfg01411c`） |
| ACL | `acl_enable=0`（未起 ACL 独立 dnsmasq） |
| 解析实测 | `www.baidu.com → 110.242.x`（国内 IP）；`www.google.com → 142.251.x`（干净境外 IP，未被污染） |

正确链路（**dnsmasq 是入口，passwall 只注入 conf-dir、不接查询**）：

```
客户端(DNS=192.168.188.1)
  → dnsmasq:53
      ├─ 命中 /tmp/etc/passwall_tmp/dnsmasq_default/001-server.conf 逐域名硬编码：
      │    国内域名(apple/microsoft/steam CDN…) → smartdns:6053 → 119.29/223.5
      │    境外域名(google/github/gstatic…)    → dns2tcp:15353 → 8.8.8.8
      └─ 其余域名（all-servers 并发两路）：
           ├─ 直连 smartdns:6053 → 国内 DNS
           └─ chinadns-ng:15354
                ├─ 国内(chnlist/chnroute 命中) → -c smartdns:6053 → 国内 DNS
                └─ 国外 → -t dns2tcp:15353 → 8.8.8.8
```

**结论：现役不能取消 smartdns**——它是 chinadns-ng 国内组的上游、dnsmasq 全局上游、
以及 001-server.conf 约 20 条硬编码的共同入口，停掉会瘫痪全网 DNS。
老版 passwall 4.72-2 的 `app.sh` 虽有 ACL 专用独立 dnsmasq（11400+，在 `ENABLED_ACLS`
循环内），但 `acl_enable=0` 不触发，故现役无自建 dnsmasq 冲突。

### 2. RAX 实测：DNS 重定向 = `dns_redirect`，是 adblock-fast 协同的真正开关

核实来源：现役 RAX `root@192.168.2.1`（OpenWrt 25.12.6）+ N1 钉版
`passwall 26.12.1-1` 的 `0_default_config` / `app.sh`（commit `7b42a315`）。

| 项 | 默认值 | 现役 RAX |
|---|---|---|
| `passwall.@global[0].dns_shunt` | `chinadns-ng` | `chinadns-ng` |
| `passwall.@global[0].dns_redirect`（LuCI「DNS 重定向」） | `1` | **`0`**（已关闭） |
| `passwall.@global[0].acl_enable` | `0` | `0` |
| dnsmasq 进程 | — | 1 个（无独立实例） |
| adblock-fast | — | `enabled=1`, `dns=dnsmasq.servers`, `force_dns=1` |

`app.sh` 因果（行号 ~1353 / ~1884）：

```sh
RUN_NEW_DNSMASQ=${DNS_REDIRECT}
# dns_redirect=1 → 另起独立 dnsmasq:11400（dnsmasq_default 配置），DNS 劫持到它
#                  该实例不加载 adblock-fast 的 serversfile → 过滤被绕过
# dns_redirect=0 → 走老逻辑：helper_dnsmasq.lua stretch + add_rule 注入系统 dnsmasq
#                  查询留在系统 dnsmasq → adblock-fast 过滤列表命中
DNS_SHUNT=$(config_n_get @global[0] dns_shunt dnsmasq)   # 分流后端，非进程开关
DNS_REDIRECT=$(config_n_get @global[0] dns_redirect 1)   # 这才是「DNS 重定向」
```

- adblock-fast **不争 53 端口**：默认 `dns=dnsmasq.servers`，只生成
  `/var/run/adblock-fast/dnsmasq.servers`（`server=/域名/` 格式）交给系统 dnsmasq 的
  `serversfile=` 加载；它的 `force_dns=1` 是用**防火墙**把 LAN 侧 53 重定向到本地
  （规则层，不是端口占用）。
- 判定过滤是否生效只看一件事：**查询有没有经过加载了 serversfile 的那个系统 dnsmasq**。
  所以关键是别让 passwall 另起独立 dnsmasq——即 `dns_redirect=0` + `acl_enable=0`。
- `dns_shunt=chinadns-ng` 与 `dns_redirect=0` **可共存**：RAX 现役即此组合，
  chinadns-ng 仍在系统 dnsmasq 链里正常分流。

### 3. 新固件的处置与按需安装 adblock-fast

固件已预置（`zz-n1-passwall`，首启自动执行，build.yml 门禁守护）：

```sh
uci set 'passwall.@global[0].dns_shunt=chinadns-ng'
uci set 'passwall.@global[0].dns_redirect=0'
uci set 'passwall.@global[0].acl_enable=0'
```

用户按需安装 adblock-fast（软件页官方源），装后**无需再改 passwall**：

```sh
# 1. 软件页安装 luci-app-adblock-fast + adblock-fast（或 apk add）
# 2. 确认默认 dns 后端是 dnsmasq.servers（生成 dnsmasq 过滤列表，不接管 53）
uci show adblock-fast | grep -iE 'dns|force_dns'
#    期望：dns='dnsmasq.servers'；force_dns 视是否与 passwall 的 53 规则打架决定
# 3. 确认系统 dnsmasq 加载了过滤列表
grep -i 'serversfile' /var/etc/dnsmasq.conf.cfg* /tmp/dnsmasq.d/* 2>/dev/null
# 4. 验收：已知广告域名应返回 NXDOMAIN
nslookup <某广告域名> 127.0.0.1
```

若与 adblock-fast 的 `force_dns=1` 出现重复 53 重定向（规则层冲突），
关掉其一即可：passwall 侧已 `dns_redirect=0` 撤掉自己的 53 劫持，
通常保留 adblock-fast 的 `force_dns=1` 即可；仅在双层重定向告警时设
`uci set adblock-fast.config.force_dns=0`。

## 未决 / 后续

- [ ] 首次 CI 构建验证：新 feeds 供料 + Verify 门禁 + app/i18n/四件是否随 defconfig 正确带入
- [ ] 首次 U 盘实机：按 `n1-flash-runbook.md` 装 eMMC → 导入订阅 → App Update 装 xray → 双出口 IP 验收
- [ ] 若确认 `allowInsecure=0` 后 Reality 握手失败，回查 chrony 对时与 ca-bundle 信任链
