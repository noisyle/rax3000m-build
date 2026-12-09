# run #11 刷机实战发现与结论（2026-12-05，供固件构建脚本迭代）

> 本文是 run #11（main @ `9a7401d`）从刷机失败到二级路由调试态全过程的证据与结论。
> 读者定位：**下一个构建者/AI 会话**。分两部分：§一~§三 事实与机制（为什么），§四 构建迭代清单（做什么）。
> 运行时节点参数见 `rax3000m-proxy-integration.md`；刷机纪律见 `rax3000m-flash-and-upgrade.md`。

## 一、结局总览

| 项 | 事实 |
|---|---|
| 本仓库产物实刷 | run #11 `openwrt-...-squashfs-sysupgrade.itb`（68,157,710 B，SHA256 `496212bf…`）**成功上线并稳定运行** |
| 引导链 | 官方 ddr4 preloader（230,232 B，`50aa4a8c…`）+ 官方 FIP U-Boot 2025.10-OpenWrt-r33311（1,062,988 B，`a519e353…`），网页刷入后**分区回读哈希精确命中** |
| DDR4 | **物理级验证通过**：ddr4 preloader 完成 DRAM 初始化（刷错不启动没发生）；**实机 RAM = 512MB**（dmesg Memory 524288K） |
| 当前角色 | **二级路由调试态**：K2P(2.254) 主路由 → RAX WAN(2.205, DHCP) → RAX LAN(3.1/24) → PC(3.152)；K2P 养家无感 |
| 代理 | PassWall（sing-box 1.13.21 核心）VLESS+Reality+Vision @ JMS-c50s2，出口金标准通过 |

## 二、启动失败根因链（四层洋葱，逐层实证）

刷入后引导失败的根因是多层问题叠加，每层都有独立证据：

### L1 引导层：大镜像在旧链下不生效（机制未定案）
- **现象**：22.56 MiB（mzwrt 24.10 recovery）✓ / 28.25 MiB（mzwrt 25.12 sysupgrade）✓ / 48.37 MiB（自编 recovery）内核起但 init 死循环（红灯闪）/ 64.99 MiB（run #11、c091498）旧链下未生效。官方链 `ubi read $loadaddr fit`（size 可选 = 读整卷）引导 65MB 卷完整成功。
- **历史归因**：曾判定为「fip-fit 读大卷挂死」，但缺串口证据，且与 12-07 TTL 实测（halt 在 preloader 阶段、早于 U-Boot）矛盾——读卷代码尚未运行。此归因已不作根因，仅保留体积级联现象。
- **32MiB 数字的来源**：bl-mt798x issue #153 的他人串口日志（FIT 加载点 `0x460000cc`、kernel 解压 `0x48000000`、34.5MiB initrd 越界 → `new format image overwritten`），差值 `0x2000000` = 32MiB 为内存布局推导，非本项目源码分析，也非精确标定阈值。该报告注明 20241115 老版无此问题，方向与旧归因相反。2026-12-09 已核 issue 原文：2025-10-02 提出、open；实录 38.6MiB FIT / 34.5MiB ramdisk 加载失败；「32」原文未出现，确系内存布局推导；末句原文「The older release like 20241115 does not have this problem」。
- **工程处理**：瘦镜像 ≤28MiB 作为风险规避纪律（run#19/#21 实机验证），CI 28/29MB 门禁为保守余量，不再解释为硬性技术边界。

### L2 配置层：预置把 netmask 覆盖成 /32
- OpenWrt 25.12 `config_generate` 生成的 lan 是 **CIDR 内联形式**（`ipaddr '192.168.10.1/24'`，无独立 netmask 选项）
- 预置 `uci set network.lan.ipaddr='192.168.2.1'`（纯 IP）把 `/24` 冲掉 → netifd 对无前缀地址默认 **/32**
- 后果链：`dnsmasq: network (192.168.2.1/32) too small` → dhcp-range 构建失败 → DHCP 静默死亡（DNS 53 正常、DHCP 67 不监听）
- **已修**：预置补 `uci set network.lan.netmask='255.255.255.0'`（源码 `99-rax3000m-custom` + 设备 overlay 双固化）

### L3 时序层：dnsmasq 先于 network 就绪
- dnsmasq 在 br-lan 拿到地址前启动 → `unable to set dhcp-range` → 不会自愈（重启 dnsmasq 即愈）
- 与 dropbear 的 `DirectInterface` 时序竞争同族（预置里已有该修复）
- **已修**：`files/etc/rc.local` 等网护栏（轮询 br-lan 地址后 restart dnsmasq）；正式方案 = 移植 K2P 分支的 boot-race 套件（S99 等网循环 + 图章，`k2p-a2-minimal` @ `5046d0e`）

### L4 PC 侧（调试干扰，非固件问题）
- bisect 期遗留 `netsh set address static` → 接口 `dhcp=Disabled`（renew 对 Disabled 接口是空操作）
- 双网卡广播歧义：PC WiFi(K2P, 2.0/24) 与 RAX LAN(当时 2.0/24) 同网段 → DISCOVER 被吸走
- 手工路由 `route add ... gateway <PC自身IP>` = 自我黑洞路由（on-link 应用 gateway 0.0.0.0）
- **迁移到 3.0/24 独立网段后此层歧义整体消失**

## 三、引导链运维事实（官方 uboot，重要）

### 3.1 官方引导决策树（自 FIP 二进制 strings 提取的编译内嵌 env）
```
boot_first = if button reset ; then led blue ; run boot_tftp_recovery ; setenv flag_recover 1 ;
             run boot_default ; fi ; bootmenu
bootcmd    = if pstore check ; then run boot_recovery ; else run boot_ubi ; fi
boot_ubi   = run boot_production ; run boot_recovery ; run boot_tftp_forever
boot_tftp_recovery = tftpboot $loadaddr $bootfile && [replacevol] ubi_write_recovery ; bootm $loadaddr#$bootconf
boot_tftp_forever  = while true ; do run boot_tftp_recovery ; sleep 1 ; done
ubi_read_production = ubi read $loadaddr fit && iminfo && ubi_prepare_rootfs
ubi_read_recovery   = ubi check recovery && ubi read $loadaddr recovery
```
- **卷映射**：production = `fit` 卷；recovery = `recovery` 卷（不存在则 boot_recovery 失败 → 落入 TFTP 兜底）
- **软重启 pstore 残留** → 走 boot_recovery（无卷则失败）→ 兜底链终点 = TFTP；**冷启动清 pstore** → 直接 boot_production
- **RESET 键语义**：官方链 = 触发 TFTP recovery（灯语：**蓝灯**）；与 fip-fit 的「RESET 进 web」完全不同（官方链无 web recovery）
- **run #11 上线即非 all-in**：任何引导失败 → 蓝灯 + boot_tftp_forever 无限拉取（需 PC TFTP 在线）

### 3.2 TFTP 救援通道（已实战验证）
- PC 有线加 secondary `192.168.1.254/24`（uboot 内嵌 `ipaddr=192.168.1.1 / serverip=192.168.1.254`，非 DHCP）
- TFTP 服务器：node 脚本（`/tmp/opencode/tftpd.js`，RRQ+blksize 协商，**块大小 ≤1428 防分片**；uboot 的 RRQ 不带 blksize 选项按 512 走，23MB ≈10s 传完）
- TFTP 根目录文件名必须 = `openwrt-mediatek-filogic-cmcc_rax3000m-initramfs-recovery.itb`（内嵌 `bootfile`）
- **conf 名双保险已验证**：mzwrt recovery itb 同时含 `config-1`（default）与 `mt7981b-cmcc-rax3000m-nand`（= 内嵌 `bootconf`），官方链可引导
- 踩坑：PC 侧加 secondary IP 用了 `skipassource=true` → Windows 选源 IP 时跳过它 → 数据包源地址错 → RRQ 到但 DATA 回不去（stop-and-wait 全超时）。修复 = 重加地址不带该标志 + 会话 socket 显式 bind 192.168.1.254

### 3.3 mtd 写保护（硬约束）
- dts fixed-partitions 将 **bl2/fip/factory 标 `read-only`**（sysfs flags=0x0，ubi/u-boot-env=0x400 可写）
- 内核层拒绝写打开 → OpenWrt mtd 工具、mtdblock、dd 全灭；**fdt 与 mzwrt 逐字节相同 → 换任何 OpenWrt 血统 recovery 环境结果一样**
- 主 MTD 设备被内核配置隐藏（/sys/class/mtd 无 spi0.0 主条目）→ 无绕行
- **结论**：官方链下**无软通道写 bl2/fip**。回滚 fip-fit 需要：编程器（mtd0 全片备份在库），或 TFTP 引导「fdt 去 read-only 的特殊 recovery」后用其 mtd 工具写（⚠️ 2026-12-09 口径收窄：官方链仅 **ubi 卷**大尺寸有实证——65MB sysupgrade 完整引导；initramfs RAM 加载大卷**未实测**，该特殊 recovery 体积宜从瘦做起；fip-fit web 上线后即可自由互刷）
- ubootenv 位置：fip-fit 时代在 UBI 卷（实测内容为噪声=从未写过）；官方 uboot 用 mtd3 `u-boot-env`（当前空 = 编译内嵌默认 env 生效中）

## 四、固件构建侧迭代清单（run #12 待办，按优先级）

| # | 事项 | 状态 | 说明 |
|---|---|---|---|
| 1 | `99-rax3000m-custom` 补 LAN netmask | ✅ 源码已修 | 见 §L2；不修则 DHCP 必死 |
| 2 | `files/etc/rc.local` dnsmasq 护栏 | ✅ 源码已写（简化版） | 正式版：移植 K2P boot-race 套件（S99 等网 180s 循环 + pidof 幂等 + `/var/lock` 图章 + hotplug 图章检查） |
| 3 | **xray-core 版本错位** | ⬜ 待决策 | 烤入 26.3.27（官方 packages feed）< luci-app-passwall 26.337 生成配置要求核心 ≥26.9.9 → xray 进程起不来（配置校验失败）。三选一：<br>a) feeds.conf 把 `passwall_packages` 置于官方 packages 之前（同名包首个提供者生效——§集成文档 c091498 实证顺序语义，需复核 apk 时代行为）<br>b) .config 显式 provider 选择语法（25.12 apk）<br>c) **已验证的最低成本路径：预置 sing-box 并以 sing-box 为默认核心**（官方 packages feed 有 sing-box-1.13.21-r1，清华镜像可达，实测通过全部 Reality 功能） |
| 4 | distfeeds.list 烤入了不可达 feed | ⬜ 预置处理 | 构建侧 passwall/passwall_packages feed URL 被烤入运行时 apk 源，清华无镜像 → 每次 apk 操作双 404 警告。预置里删除/注释这两行（保留官方源） |
| 5 | **LuCI 未烤入** | ⬜ .config 加包 | 官方默认镜像无 web 界面（uhttpd 80 不监听）。加 `luci` + `luci-i18n-base-zh-cn`（运行时 apk 已验证可行，烤入省去每次刷机重装） |
| 6 | PassWall 运行时装依赖链 | ⬜ 随 #5 | `luci-app-passwall`/`luci-i18n-passwall-zh-cn` 已烤入 ✓（luci 基础框架可运行时装，也可一并烤入） |
| 7 | 镜像体积 65MB | 📋 留档决策 | rootfs 59MiB 中 xray 约 30MB；fit 卷重建后 65MiB + rootfs_data 仅 37MiB。瘦镜像路线（PassWall 运行时装，<29MB）作为长期备选；常规升级 `sysupgrade`（不带 -n）可保 rootfs_data |
| 8 | recovery itb 尺寸约束 | 📋 留档 | 仅当回滚 fip-fit 时代才有 <32MiB 纪律；官方链 **ubi 卷**无约束（65MB 实证），initramfs 大卷（50MB 级）官方链**未实测**——特殊 recovery 回滚前先以小卷验证（2026-12-09 口径收窄） |
| 9 | chrony 时间同步 | ✅ 无需改 | WAN 通后时间自动校准（实测），TLS 校验前提满足 |
| 10 | PassWall 新版字段名 | 📄 文档已更新 | 主节点字段 `@global[0].node`（旧 `tcp_node/udp_node` 不再触发代理模式）；Reality 节点字段：`tls='1'`+`reality='1'`+`tls_serverName`+`reality_publicKey`+`reality_shortId`+`fingerprint='chrome'`+`flow='xtls-rprx-vision'`（源：`util_xray.lua`/`util_sing-box.lua` 读取逻辑） |

## 五、运行时拓扑与验收记录（2026-12-05）

> 验收当时拓扑；PC 侧接线后续对调（有线→K2P、无线→RAX WiFi），现行拓扑见 §6.4。

```
光猫 ─ K2P WAN
K2P LAN 192.168.2.0/24 (主路由, 无感) ──┬── RAX WAN eth1 = 192.168.2.205 (DHCP, IPv6 双栈)
                                        └── PC WiFi
RAX LAN 192.168.3.0/24 (br-lan, dnsmasq 池 .100-.249) ── PC 有线 = 192.168.3.152
```
- **出口金标准（RAX 本机）**：PassWall 前 `104.245.97.238`（荷兰 c50s5——K2P 透明代理劫持底色）→ 后 `176.122.130.72`（美国 c50s2）✓
- **PC 视角**：ip-api → `176.122.130.72 US`；api.ip.sb → `California, IT7 Networks`（第三方交叉）✓
- **K2P 不二次劫持**：PassWall 的 `psw_vps` nftset 直连豁免在 K2P 同样生效（若被劫持出口会是 K2P 节点）✓ 实测排除
- DNS 分流：chinadns-ng 在跑；geoip.dat 23MB + geosite.dat 2.3MB 完整；国内域名出国内 IP / 国外域名出真实 IP ✓
- 调试期待办：开放 SSID「OpenWrt」（radio0/1, 无加密）广播中；root 空密码——**交接前均需处理**

## 八、第 1 步执行实录与教训（2026-12-05，设备挂死待 TTL 救援）

> 用户优先级：刷回旧 web uboot > 瘦固件重编译 > web uboot 刷瘦固件 > 刷自构建新 web uboot。
> 第 1 步执行后设备挂死，本文记录全过程供 TTL 救援与后续迭代参考。
> **正式故障档案（时间线/根因/教训/资产快照）：`incident-20261205-fipfit-brick.md`；TTL 操作手册：`ch341a-ttl-rescue-runbook-20261205.md`。**

### 8.1 执行过程
1. **发现官方 uboot env 自带 bl2/fip 写入器**（`boot_tftp_write_bl2` / `boot_tftp_write_fip`，其尾部自动 `reset_factory` 防循环），但 bootmenu 无菜单入口 → **`fw_setenv` 注入 bootcmd 调用**（免串口免交互）
2. PC TFTP（192.168.1.254）按官方命名放置 stock BL2（mtd0 备份前 230,232B，sha256 `b7e19b2c…`）与 fip-fit（251,452B，`2821db8d…`）
3. SSH reboot → **两次 TFTP 传输全部交付**（4.1s + 0.1s）→ uboot 执行 `mtd erase/write`
4. **回读哈希双向精确命中**（bl2=`b7e19b2c…` stock、fip=`2821db8d…` fip-fit）——数据层写入无损

### 8.2 软重启假象
写入完成后的 `run boot_ubi` 引导 run#11「成功」（DHCP/SSH/PassWall 全活），但那次引导由官方 uboot 的 **RAM 实例**完成——**stock BL2 + fip-fit 从未被真实执行**。
**铁律：分区写入后必须冷启动（拔电重插）验证，软重启结果不代表新引导链可用。**

### 8.3 冷启动挂死与引导链结论
- **冷启动（含 RESET 上电变体）全部挂死**：灯不亮（内核未起）、无 DHCP、192.168.1.1/10.1 ARP 全静默
- failsafe webui 亦未存活（两轮 RESET 20-30s 探测静默）
- **12-07 TTL 实测定位挂点**：preloader 码块打印完整后 `System halt!`，挂在 BL2 加载 FIP 阶段、早于 U-Boot（runbook §四 M2.5）。这解释了 webui 为何未存活——根本走不到那一步。
- **关键变量是 BL2**：本次同时把在役官方 ddr4 preloader `50aa4a8c` 换成 stock 出厂件 `b7e19b2c`。12-07 换回 `50aa4a8c` + 同一颗 fip-fit `2821db8d`，冷启动 ×3 通过。
- **体积级联现象**（22.56/28.25 MiB 正常、48.37 MiB init 死循环、65 MB 旧链未生效）保留为观测记录，不再作为本次挂死的根因；「fip-fit 读大卷挂死」缺少串口证据且与 halt 阶段矛盾（见 §二 L1）。
- **run#11 在官方链上运行正常**（官方 `ubi read` 读整卷），65MB 镜像本身不是砖因。
- **瘦镜像 <28MB 方向成立**：作为风险规避纪律，不等于精确技术边界。

### 8.4 救援路径
| 通道 | 判定 |
|---|---|
| fip-fit failsafe webui | ✗ 未存活（两轮探测静默） |
| 官方 uboot / 系统内写入 | ✗ 已不可达 |
| **TTL 串口（CH341A 板的 UART 模式）** | **首选**：bl-mt798x uboot `bootdelay 3` CLI 窗口 + `mtkupgrade` TFTP 刷写；若挂点在 uboot 层（大概率）可救；挂点在 BL2 则仅诊断。**执行手册见 `ch341a-ttl-rescue-runbook-20261205.md`** |
| SPI-NAND 编程器（CH341A SOP8 夹具 + NeoProgrammer，W25N01GV 裸 page 读写） | 兜底：先整片读出对比 mtd0 备份验证坏块映射一致性，再线性写头部 bl2/fip 区域 |

### 8.5 新增教训（构建/运维层）
1. **BL2 与 FIP 应视为独立变量，换 FIP 时不要顺手换 BL2**：本次同时更换两颗引导件，stock 出厂 BL2 `b7e19b2c` + fip-fit 在 preloader 阶段 halt；换回官方 ddr4 preloader `50aa4a8c` + 同一颗 fip-fit 则冷启动 ×3 通过。字节哈希命中不等于这对组合可引导。
2. **不要用「官方 uboot 的 mtd erase/write」写 bl-mt798x 的 bl2/fip**：两侧虽同属 NMBM/BMT 体系，但版本代际与内嵌分区表注入语义不同，字节精确 ≠ 物理布局语义一致（「同血统」非普适规则；现役官方 ddr4 preloader + fip-fit 即跨来源配套）
3. **bl2 分区的实际数据长度可能大于单文件切片**（本次 230,232B 提取后分区尾部仍有 8KB 非 FF 数据；回滚应写分区全量 1MB 含 FF padding，而非切片）
4. **fip-fit 版本口径**：现役件 banner 实证 U-Boot 2022.07 **2025-02-08 编译**（旧版基座合并主线 FIT #80（commit `68913c96` 2024-09-10 直推入库，作者 Tianling Shen，无 GitHub PR merge 记录）后重编译，编译日期与分发日期同日），非「2023-09 老版」；`Sep 18 2023` 是同站 **expand/stock 旧变体**的编译日期，曾误归因于 fip-fit（2026-12-09 勘误）。issue #153 报告者称 20241115 老版无大 initramfs 覆盖问题，与「老版缺 FIT 支持导致挂死」的旧解释相反。**2026-12-09 上游四项引用补核全过**：#80 = commit `68913c96` 2024-09-10 直推入库（非 GitHub merge 流程）；#153 原文核毕（2025-10-02 open，末句「The older release like 20241115 does not have this problem」）；issue #90（M2.5 同款日志）结案归因 = NAND 硬件烧毁（同签名异根因，佐证 halt 属引导介质失败族）；上游无 DHCP 已获 usage wiki 第一方原文（见上行）。
4. PC 侧 `netsh set address static` 会把接口 DHCP 模式锁死（后续 renew 全部空操作）；`route add` 的 on-link 用 gateway 0.0.0.0 而非自身 IP

### 8.6 当前拓扑与状态（挂死时点）
```
光猫 ─ K2P WAN
K2P LAN 2.0/24 ── RAX WAN eth1（物理连接保持）
RAX LAN 3.0/24 ── PC 有线（192.168.3.152，DHCP 由 run#11 系统短暂发出过，现已无服务）
PC WiFi ─ K2P WiFi 2.0/24
```
- PC 的 192.168.1.254 secondary 保留（webui/TFTP 复用）
- TFTP server 脚本 `/tmp/opencode/tftpd.js`（TTL 救援时重启即可，tftp-root 内已含官方 preloader/FIP/recovery 三件）
- run #12 瘦固件构建工作与设备状态解耦，可并行推进

> 章节编号说明：§八 为 2026-12-05 晚间应急补写（插于 §六 前），按时间线阅读顺序为 五→六→七→八。

## 六、run #12 构建方向：瘦镜像 + web 版 uboot（2026-12-05 用户决策与调研结论）

### 6.1 决策内容
| 项 | 决策 |
|---|---|
| 镜像路线 | **瘦镜像**（≤28MiB 风险规避纪律，非已证实的 32MiB 硬 cap）：官方默认包集 + **LuCI + 中文烤入**（约 20-22MB），PassWall 全家改为**运行时装** |
| LAN 定编 | **192.168.3.1/24**（✅ 源码已改 `99-rax3000m-custom` + `files/etc/rc.local` 护栏同步；独立网段避让 K2P 2.0/24，兼消双网卡歧义） |
| WAN | DHCP（官方默认 eth1，✅ 无需改） |
| WiFi | 默认启用、无密码（✅ 预置既有行为，保持） |
| 产物精简 | 仅保留 `cmcc_rax3000m-nand-ddr4` 一型（.config 只 enable 该 DEVICE；去掉 emmc/ddr3 等旁支） |
| uboot | 调研自编译 web 版（见 6.3）；官方链 + TFTP 救援为现役回退 |

### 6.2 瘦镜像下 PassWall 的运行时安装（调研结论）
- **passwall 系无官方预编译 feed**：xiaorouji 主仓库/release 均无 apk 产物；烤入镜像时的 passwall feed URL 清华不可达（404）
- **可行路径**：workflow 增加 artifact 步骤——把 passwall feed 构建出的 `.apk`（luci-app-passwall、xray-core/sing-box 核心、依赖、geo 数据）随构建发布；运行时 `scp` + `apk add ./xxx.apk` 本地安装（同 tag 构建，兼容性有保证）
- 核心组合已验证：sing-box 1.13.21（官方源可达）+ 官方源缺新版 xray——瘦镜像下仍推荐 sing-box 核心优先
- LuCI 可烤入或运行时装：瘦镜像预算内（官方默认 ~13MB + LuCI ~5-6MB ≈ 20MB < 28MB 安全线）

### 6.3 web 版 uboot 调研结论（bl-mt798x）
| 项 | 结论 |
|---|---|
| 来源锁定 | fip-fit（banner `U-Boot 2022.07 Feb 08 2025`，编译日期 = drive.wrt.moe 上传/分发日期 2025-02-08；⚠️ 本格原记 banner `Sep 18 2023` 系 expand/stock 旧变体日期误归因，2026-12-09 勘废）= **1715173329 改版**，源自 hanwckf/bl-mt798x（MTK 原厂 ATF + uboot），基于 2022.07 稳定版并加了 DHCP 自动下发；`fit` 变体即主线 FIT 支持版（245.56KB，区别于 stock/expand 的 691KB）；分发说明见 drive.wrt.moe/uboot/mediatek + 转载（netshare.jizhiku.net/archives/1220），上游 usage `cmi.hanwckf.top/p/mt798x-uboot-usage` |
| board | **`SOC=mt7981 BOARD=cmcc_rax3000m`**（SPI-NAND 版官方支持，默认 IP 192.168.1.1；emmc 版为 `cmcc_rax3000m-emmc`） |
| 免编译产物 | release 20241115：`bl-mt798x-release-20241115.7z`（1.5MB，含各 board bl2+fip）；`./build.sh` 自编译亦可（aarch64 交叉工具链）。⚠️ 自编译产物 = **上游原版**（无 DHCP），与现役 1715173329 改版不等价 |
| webui 行为（与实测一致） | 按住 RESET ≥5-15s 通电 → failsafe webui；`192.168.1.1` 上传 sysupgrade/factory；`/uboot.html` 可刷 FIP 本身；串口 `mtkupgrade fw/fip` TFTP 刷写。**DHCP：现役改版支持自动下发（PC 无需静态 IP，教程实证直接进 192.168.1.1）；上游原版不支持、需静态 192.168.1.100（usage wiki 第一方原文「因uboot不支持DHCP功能，需要把电脑的IP地址设置成固定IP」，2024-11-19 版）**——两者不可混为一谈 |
| **FIT 支持与版本口径** | release 20241115 CHANGELOG 含 **`uboot: support mainline FIT image` (#80，2024-09-10 合并)**、failsafe boot into initramfs (#82)、flashing timeout 180s (#98)。现役 fip-fit 编译日期 2025-02-08（banner 实证），晚于 #80；issue #153 报告者称 20241115 老版无大 initramfs 覆盖问题。32MiB 数字来自该 issue 他人串口日志的内存布局推导，非本项目源码常量，也非精确标定阈值 |
| 写入路径（关键约束） | bl2/fip 分区 dts read-only（§3.3）→ 官方链下无软通道写 bootloader。回滚 web uboot 的完整链：**TFTP 引导「fdt 去 read-only 的特殊 recovery」（官方链可引导；initramfs 大卷未实测，体积从瘦做起）→ 该 recovery 内用 mtd 工具成对写入 bl-mt798x 的 bl2+fip（NMBM/fixed-parts 配套，勿单写 fip）→ webui 上线，此后刷写全走网页**；替代路径 = 编程器（mtd0 备份在库） |
| 兼容性注意 | bl-mt798x uboot 与官方 uboot 的 env 位置不同（bl-mt798x 用自己的 env 分区/机制，官方用 mtd3+UBI 混合）——**切换 bootloader 后首启需检查引导行为**；瘦镜像 <32MiB 使两代 uboot 均可引导，切换风险有限 |

**uboot.yml 自构建流水线的定位（2026-12-09 检讨结论）**：本流水线 clone 的是 **hanwckf/bl-mt798x 上游原版 master**，产物 fixed-parts 变体（`c30c0494`）。相对现役 1715173329 改版 fip-fit，它**丢 DHCP 自动下发 + 增强 webui**（上游原版需静态 IP），同时 bl-mt798x 是独立 fork、同样不跟主线——三头落空，无升级动机。现役 fip-fit 来自第三方分发（drive.wrt.moe），本地自构建产物不等价、不可直接替换；其唯一价值是**应急可复现构建链**（分发源失效或需定制布局时的兜底）。产物默认不用于现役机；自构建 bl2 配现役 fip-fit 实测 halt（M2.5；会话内实测，未留逐字串口记录），12-07 已清场。

### 6.4 PC 调试拓扑变更（2026-12-05）
```
光猫 ─ K2P WAN
K2P LAN 2.0/24 (主路由) ──┬── PC 有线（主管理通道，DHCP 2.x）
                          └── RAX WAN eth1 = 2.x (DHCP from K2P)
RAX LAN 3.0/24 ── RAX WiFi 'OpenWrt'（开放）── PC 无线（DHCP 3.x）
```
- PC 有线走 K2P（直连底色），无线走 RAX（代理分流）；两网段独立，双网卡歧义消解
- findings §五 的旧拓扑（有线→RAX / WiFi→K2P）已被此拓扑取代

## 七、资产与回滚清单

| 资产 | 位置 | 用途 |
|---|---|---|
| mtd0 全片备份（128MB） | 本地 `opencode/tmp/mtd0.bin`（解压版） | 编程器满血复原（stock BL2 + fip-fit + factory） |
| fip-fit 二进制 | `download/mt7981-cmcc_rax3000m-nand-fip-fit.bin`（251,452 B，`2821DB8D…`） | 回滚 web uboot（需 §3.3 特殊路径写入） |
| own BL2（stock） | `02_bootloader/`（`B91E55D4…`） | 同上 |
| 官方 ddr4 preloader / FIP | `download/selfbuild-9a7401d/`（`50aa4a8c…`/`a519e353…`） | 当前 NAND 在役件（重刷源） |
| TFTP 救援包 | `download/tftp-root/`（mzwrt 24.10 recovery 改名件 23,658,496 B）+ `/tmp/opencode/tftpd.js` | 蓝灯救援（RESET 上电即拉取） |
| run #11 刷机件 | `download/selfbuild-9a7401d/`（sysupgrade + sha256sums） | 重刷/复现 |
| PC 空密码 SSH 通道 | `SSH_ASKPASS_REQUIRE=force` + askpass 脚本；新刷设备先 `ssh-keygen -R` | recovery/fresh 系统免密进入 |
