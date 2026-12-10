# RAX3000M 上线主路由 Runbook（2026-12-11 定稿）

> 状态：**待执行**——前置条件 run#24（unzip 烤入）构建核对完成后推进。
> 适用固件：run#23（现役）及后续 run#24+。
> 本文档是主路由切换的执行清单，实体配置项以「恢复/新增/建议」三档列出；
> 供给侧机制（什么烤入、什么运行时）见 `rax3000m-package-selection.md` 与
> `rax3000m-proxy-integration.md`，此处不重复。

## 〇、当前基线快照（2026-12-10/11 实测）

| 项 | 现值 |
|---|---|
| 固件 | run#23（`9f92c6a`，sysupgrade 15,204,622 B = 14.50 MiB），冷启动验证 ✓ |
| WAN | DHCP，`192.168.2.205` ← K2P（192.168.2.254），双 NAT |
| LAN | 192.168.3.1/24 |
| 代理 | PassWall + xray 26.11.9（App Update 页面安装态），功能/性能单层实测全绿 |
| K2P ShellCrash | 用户已停用（12-11 起 RAX 单层直出，google204 0.74-1.17s） |
| 无线 | SSID `OpenWrt` 双频 **无加密**，2.4G ch1/HE20，5G ch36/HE80，**country 未设** |
| 服务 | UPnP 已烤入默认关；DDNS 已烤入**占位符未配**；静态转发 0 条 |
| root | 密码已设（用户自设）；PC 公钥已入 authorized_keys |

## 一、A 档：固件烤入——重刷不丢，无需恢复 ✅

| 项 | 机制 |
|---|---|
| LAN IP 192.168.3.1/24 | uci-defaults |
| apk 源（清华镜像） | files/ 烤入 |
| 时间（chrony 接管，境内四源） | uci-defaults + chrony |
| 无线双频 enabled | uci-defaults |
| sysctl（BBR/fq_codel/offload） | sysctl.d 四件 |
| rc.local 双护栏 + geo 源预置 + 4:00 cron | files/ 烤入 |
| PassWall 程序面 | app+i18n+三件 keeper+ipt2socks+ip-full 全 rom-baked |
| USB 存储组 | kmod 7 件 + block-mount（插盘自动枚举，挂载点页配置） |
| unzip | run#24 起烤入（run#23 需页面装一次） |

## 二、B 档：用户配置——重刷即丢，上线前/后必配 ⚠️

> 顺序按依赖排列；0 加速项可选，1-3 管理面先通，4-6 业务面，7-9 收尾。

| # | 项 | 动作 |
|---|---|---|
| 0 | **刷机前备份（可选捷径）** | 若为重刷 run#24：LuCI 系统→备份/升级→**生成存档**，刷后恢复——可一次性带回 root 密码、SSH 密钥、fstab 挂载段、passwall 订阅/节点配置等 /etc/config 全量。注意：**xray 二进制不在存档内**（恢复后 App Update 页重装一次）；存档恢复后仍建议按 1-7 逐项核对 |
| 1 | **root 密码** | 重刷后必设；密钥验证通过后关密码认证（见 #3） |
| 2 | **SSH 密钥** | 重传 PC 公钥进 authorized_keys（dropbear 页或 scp）。**⚠️ 重刷后 dropbear 主机密钥全新**：PC 端 known_hosts 残留旧键会拒连——用 `ssh -o StrictHostKeyChecking=accept-new` 重接一次（ssh-keyscan 因 dropbear sntrup761 KEX 与 Windows OpenSSH 协商失败不可用，12-10 实证） |
| 3 | **dropbear 硬化** | 密钥验证通过后：PasswordAuth=off、RootPasswordAuth=off（页面「启用密码认证」「允许 root 密码登录」取消勾选） |
| 4 | **无线安全（必改第一优先）** | 现状双频 encryption=none **裸奔**——SSID + WPA2/WPA3 混合 + 强密码；配置建议见 §四 |
| 5 | **DDNS** | 现为占位符（yourhost.example.com/dyndns.org 模板）——服务商选 3322.org，hostname=noisyle.3322.org + 账号；interface=wan 已对；主路由生命线，Phase D 后失联窗口全靠它 |
| 6 | **UPnP** | 默认关；要 P2P 动态端口时在服务页启用（与静态转发共存，见 §五） |
| 7 | **静态端口转发** | 现 0 条；K2P 上现有 4 条静态转发若迁移，列出对应关系逐条补（或改 UPnP/DNS 方式替代） |
| 8 | **U 盘挂载** | 盘插回自动挂（fstab 条目 enabled=1 已就绪，UUID 绑定 9076-36A3）；新盘走挂载点页「生成配置→启用」或 SSH 写 fstab |
| 9 | **PassWall 订阅/节点** | 全页面流程：订阅重导入 → 重拉节点（vless 自动 type=Xray）→ 选主节点 → 启用；geo 数据软件页装（若当时未装） |
| 10 | **时区确认** | uci-defaults 预置 Asia/Shanghai（烤入态不丢）；若用了存档恢复或异常，核对系统→系统属性：时区 CST-8 + chrony 四源在岗（TLS 校验前提） |

## 三、C 档：主路由切换专项——拓扑变化带来的新增配置 🆕

| # | 项 | 待定/动作 |
|---|---|---|
| 1 | **WAN 协议** | 光猫**桥接** → PPPoE（需宽带账号密码）；光猫**路由** → DHCP 或 static。用户定光猫模式后执行 |
| 2 | **LAN 网段** | 沿用 192.168.3.1 或改 192.168.1.1/2.1（避开光猫网段即可）；决定后 DDNS 管理入口等引用跟着走 |
| 3 | **K2P 处置** | 退役 / 降级 AP（DHCP 关、LAN 口接法）/ 备机；ShellCrash 是否随退役停用 |
| 4 | 双层嵌套消失 | RAX 主路由后自然消失，无需配置（google204 延迟已提前受益） |
| 5 | **UPnP/转发的公网可达** | 主路由后 miniupnpd 自动认新 WAN（init 脚本 network_find_wan），静态转发即真公网入口——K2P 层转发达成历史使命 |
| 6 | **IPv6** | WAN6 现为 dhcpv6（K2P 下游）；升主路由后取决于光猫模式（桥接+PPPoE 需中继或前缀委托，路由模式多为原生）。决定后核对：LAN 侧 ra/dhcpv6 服务、防火墙 wan6 区域、DDNS 的 myddns_ipv6 段（现未配，仅 IPv4） |

**执行顺序建议**：①（若 run#24 未刷）构建核对→刷入 → ② B1-7 重配（LAN 内管理）→ ③ 物理换线切 WAN → C1 配 WAN → ④ DDNS 验证上线 → ⑤ K2P 降级 → ⑥ 收尾验收（§六）。

## 四、无线配置定稿（2026-12-11 建议，B4/C 的细则）

> 硬件上限：MT7981B 2×2 AX3000（2.4G HE40 / 5G HE160）；建议甜点位如下。

| 项 | 2.4G | 5G | 理由 |
|---|---|---|---|
| **国家代码** | **CN**（先设，总开关） | 同左 | 未设时按世界域跑：5G 高功率段（149-161）受限/缺失、功率非国内法规最优 |
| 信道 | 扫频后 1/6/11 择一（现 ch1） | **157（或 149/153/161）**（现 ch36） | 2.4G 三不重叠蜂窝组，ch1 多数小区最挤；5G 149-161 段**无 DFS 雷达避让**、功率上限高，36-48 紧邻 DFS 段有被雷达触发掉线 30 分钟风险 |
| 信道宽度 | **HE20 保持** | **HE80 保持** | 2.4G HE40 干扰下吞吐反降且殃及邻居；5G 2×2 HE80=1201Mbps 已数倍于 WAN；**HE160 国内不可用**——149-161 段拼不出 160MHz，硬上只能吃 36-64 DFS 段，仅「160 网卡本地大文件」一场景受益，不值得 |
| 加密 | **WPA2/WPA3 混合（sae-mixed）** | 同左 | 纯 WPA3 断老 IoT；混合下新设备 SAE/老设备 CCMP，PMF 自动适配；硬件 AES offload 下 **WPA3 零速率代价**；WPA3-192bit（GCMP-256）芯片不支持也不需要 |
| SSID | ASCII 字母数字，禁中文/空格 | 双频同名（推荐，终端自动择优）或 2.4G 单独命名 | 中文 SSID 是 IoT 经典故障源 |
| 发射功率 | 自动 | 自动 | 手动拉满是幻觉优化：干扰同步拉高，协商速率反降 |
| 隐藏 SSID / MAC 过滤 | 不做 | 不做 | 隐藏挡不住扫描只伤自己；MAC 过滤防不了伪造 |
| 802.11r/k/v | 不配 | 不配 | 单 AP 无意义，个别客户端异常源 |

## 五、UPnP + 端口转发共存纪律（B6/B7 细则）

**正交共存**：静态转发（fw4 dstnat，永久）与 UPnP（miniupnpd 自管 nft 表 + 租约，动态）分表存放，fw4 重载/passwall 启停互不波及。

| 机制 | 现值/实证 | 作用 |
|---|---|---|
| 权限规则 | allow 高位端口 1024-65535 / 默认 deny（uci-defaults） | UPnP 客户端只拿高位口，**天然与静态转发端口错开** |
| secure_mode=1 | 开 | 客户端只能给自己 IP 开门，不能替别人开 |
| 冲突兜底 | miniupnpd 检测拒绝被占口 | 客户端自动换口，无需人工 |
| 外口自动跟随 | init 脚本 network_find_wan（源码实证） | RAX 升主路由换 WAN 不用改配置 |
| 租约表 | /var/run/miniupnpd.leases | UPnP 页可见谁开了什么口，重启自动清空 |

**P2P 建议**：BT 客户端固定监听口 + 静态转发（首选——断电不丢、安全面最小）；emule/游戏机等走 UPnP 动态口。两者同开合法。

**passwall 与 P2P 的坑**：BT 目的 IP 全球分布，passwall 开启时会被 shunt 卷进代理（节点被打爆 + conntrack 暴涨）——BT 机/目的端口加直连白名单，或维持「BT 时停 passwall」用法。

**双 NAT 过渡期注意**：K2P 下游时 UPnP/转发只覆盖「K2P→RAX」段，公网真正进来还需 K2P 层放行——入站不通先查 K2P。

## 六、收尾验收清单（切主路由后跑一遍）

- [ ] WAN 拨号/静态获得公网 IP（非 192.168.x/100.64.x）
- [ ] DDNS 解析更新到新出口 IP，外网 SSH/管理可达（若有）
- [ ] 双频无线按 §四 配齐，终端入网验证
- [ ] PassWall 启用，google204/出口 IP 复测
- [ ] P2P 入站连通（BT 端口可被外部 TCP 握手；用拨测工具验证 NAT 状态非 strict）
- [ ] IPv6 链路符合 C6 选型（若启用）：WAN6 有非 FE80 地址、LAN 终端拿到 Global/ULA、直连 IPv6 测试站可达
- [ ] K2P 降级态网络稳定（若保留）
- [ ] 冷启动一次：全服务自启 + DDNS/UPnP/转发生效

## 七、运维纪律备忘（12-10/11 实测教训）

- **busybox `block umount` 是批量卸载**（无视路径参数，会卸掉 /rom、/overlay 等全部块挂载）——设备在线时**禁止使用**；单点卸载用 `umount <路径>` 或挂载点页「卸载」按钮
- 挂载点页三按钮分工：**卸载**=当前挂载（umount 单点）；**删除**=fstab 条目；**生成配置**=`block detect > /etc/config/fstab` **整体覆写**（自定义条目全重置为默认 disabled；盘不在位时点它=条目清零）——fstab 管「下次怎么挂」，mount 表管「现在挂没挂」，两层正交
- 手动恢复系统挂载：`mount -t ubifs ubi0:rootfs_data /overlay`（先 mkdir -p /overlay）；`/rom` 用 `mount -o ro -t squashfs /dev/fit0 /rom`；重启是最干净的归位方式
- 插拔盘纪律：拔前 umount（页面「卸载」或 `umount /mnt/usb`），exFAT 无日志尤其不可直拔
