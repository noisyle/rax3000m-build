# RAX3000M 刷机、升级与回滚纪律

> 基于本仓库 `main` 分支的构建产物与预置脚本整理。只记录**构建侧可确定**的事实；
> bootloader 具体恢复入口未在已知信息中固化，实际以设备 bootloader 与厂商资料为准。

## 一、产物识别

- 产物目录：`openwrt/bin/targets/mediatek/filogic/`（构建原生）；workflow 收集为
  curated kit 发布（2026-12-07 起，参考 mzwrt Flash-NAND 三件套形态）。
- Actions artifact ×2（各保留 90 天）：
  - `rax3000m-flash-nand-kit`：三件套（`nand-ddr4-preloader.bin` /
    `initramfs-recovery.itb` / `squashfs-sysupgrade.itb`）+ 官方链 fip
    （`nand-ddr4-bl31-uboot.fip`，非现役 fip-fit）+ 溯源件（manifest / sha256sums /
    config.buildinfo / feeds.buildinfo）+ kit 指纹 + README（用途/取货牌对照）；
  - `passwall-apk`：PassWall =m 运行时安装件。
- kit 文件 → 刷机步骤映射与 TFTP 取货牌对照：见 artifact 内 `README.md`
  （仓库模板 `.github/flash-nand-kit-README.md`）。
- 刷机前确认镜像名含 `cmcc_rax3000m` 且为 `squashfs-sysupgrade` 类型；
  sha256 与 `kit-sha256sums.txt` / `sha256sums` 一致。
- 同时留存 kit 内溯源件与对应 commit / run 号，便于溯源。

## 二、与 K2P 分支的关键差异

| 项 | RAX3000M `main` | K2P `k2p-a2-minimal` |
|---|---|---|
| 介质 | NAND | 16MB NOR |
| DTS 覆盖 | 本分支当前无 | 有，改 `firmware@0x50000` |
| 布局互斥 | 已知信息中无双布局结论 | 0x50000 / 0xa0000 不可 sysupgrade 互刷 |
| 恢复入口 | 未在已知信息中固化 | OpBoot `upgrade.html` 支持布局选择 |

**不要把 K2P 的 OpBoot / 0x50000 / 0xa0000 经验直接套到 RAX3000M。**

## 三、刷前检查清单

1. 当前设备型号与镜像目标一致：`mediatek/filogic` / `cmcc_rax3000m`。
2. SHA256 与 `sha256sums` 一致。
3. 配置备份：`sysupgrade -b` 导出当前配置到安全位置。
4. 管理通道：确认 SSH / LuCI 在新固件首启后可达；首启 LAN 段为 `192.168.3.0/24`，网关 `192.168.3.1`（2026-12-05 定编）。
5. 回滚镜像：本地保留上一版可刷固件与 SHA256；Actions 产物 90 天内可重下。
6. bootloader 不动：已知信息未包含 RAX3000M 的 bootloader 刷写步骤，不要臆造。

## 四、升级路径

- 同目标、同设备：`sysupgrade` 直刷；是否保留配置按需要决定，
  跨大版本或换了包集合时建议不保留配置，回到首启预置流程。
- 从其他底座 / 其他设备固件切来：不假设可直接 sysupgrade；先核对分区布局与校验和，
  必要时走设备 bootloader 的恢复入口（以实际 bootloader 支持为准）。
- 刷写中保持供电、不要刷新页面或断电；写完后等待首启脚本执行完再验收。

## 五、首启验收清单

按 `files/etc/uci-defaults/99-rax3000m-custom` 与 `zz-rax3000m-passwall` 逐项确认：

| 项 | 预期 |
|---|---|
| LAN IP | `192.168.3.1`（2026-12-05 定编） |
| apk 源 | `/etc/apk/repositories.d/distfeeds.list` 域名已切清华镜像 |
| 时区 | `CST-8` / `Asia/Shanghai` |
| NTP | `chrony` 在运行，busybox `sysntpd` 已停用 |
| 无线 | radio 与 SSID 两层 `disabled=0`（默认开放网络，按需在 LuCI 配加密） |
| dropbear | 取消 `DirectInterface` 绑定，监听全接口，22 端口可达 |
| PassWall | `/etc/config/passwall` 完整骨架存在；⚠️ 规则更新 cron 未写入（zz 预置在首启被跳过），装机后按 `proxy-integration.md` §七 第 8 步补 |
| 内核参数 | `sysctl net.ipv4.tcp_congestion_control` = `bbr`，`net.core.default_qdisc` = `cake` |
| 流量卸载 | `flow_offloading` / `flow_offloading_hw` / `packet_steering` = **开**（99-custom #7 预置，mzwrt 同款 MTK 硬件转发；OpenWrt 原生默认关）。验收：`uci show firewall.@defaults[0] | grep flow` 双 `1`、`uci get network.globals.packet_steering` = `1`。DIRECT 流吃 MT7981 PPE 硬件转发，代理流不走 offload 属正常（双路径设计） |

若任一项不符，先查对应预置脚本是否被执行（uci-defaults 成功执行后会自删；非 0 会下次重试）。

## 六、回滚

1. **镜像回滚**：用上一版 sysupgrade 镜像 + 备份配置刷回；Actions 产物与本地归档二选一。
2. **配置回滚**：`sysupgrade -b` 备份还原；不保留配置刷入后需重装用户侧软件。
3. **构建态回滚**：git tag / commit 定位源码状态，重跑 workflow 复现固件。
   合并前备份标签 `backup/main-before-k2p-merge` 指向 `c091498`（2026-12-03 补建并推送；
   若本地缺标签，按 commit `c091498` 直达——它是 merge `85a5db6` 的第一父提交）。
4. **凭据回滚**：构建文件不存凭据；节点凭据只从服务端备份或本地档案恢复。

## 七、归档原则

- Actions 产物 90 天后自动删除；现役固件的 SHA256 记录 + commit / run 号是唯一长期溯源链。
- 本地归档以 **kit 为单位**：三件套/官方链 fip + `manifest` + `sha256sums` +
  `config.buildinfo` + `feeds.buildinfo` + `kit-sha256sums.txt`，不留 `packages/` 目录；
  kit 文件可直接对号入库 `download/tftp-root/`（取货牌对照见 kit README）。
- 历史归档按同一规则维护，过期或已被新版本取代的按原则清理。

## 八、实机现状与验证边界（2026-12-05 快照，刷机决策前必读）

> 11-29 快照（c091498 失败暂停态）已作废。完整证据链与构建迭代清单见
> **`run11-flash-findings-20261205.md`**，此处仅保留决策要点。

| 项 | 事实 |
|---|---|
| 本仓库产物实刷记录 | **run #21（main @ `0c4ca5f`，sysupgrade.itb 13,369,614 B = 12.75 MiB，SHA256 `7a3bfa92…`）2026-12-09 webui 两段式刷入成功**：recovery webui 上传 → recovery 内 sysupgrade → 首启 `192.168.3.1`。验收（12-09 SSH 实测）：25.12.6 / kernel 6.12.112；三件 keeper（chinadns-ng 2025.08.09-r1 / dns2socks 2.1-r3 / tcping 0.3-r1）**rom-baked**（`/overlay/upper` 无副本）；包对账 manifest 162 ⊂ 设备 installed 201（39 差值全为基座自动依赖，零缺包；manifest 为构建期 world 口径）；rc.local 双护栏在位；chrony 接管（sysntpd 停；实测安装 255 KiB / chronyd RSS ≈1 MiB）；offload 1+hw 1、packet_steering=1（`network.globals` 键）；双频 enabled；UBI 卷 `fit`+`rootfs_data`；overlay 全新 56K/85.1M。**PassWall 运行时栈已装（12-09 晚，配方与验收见 proxy-integration §七 12-09 晚记录）**。~~冷启动断电确认待补~~ **已补（2026-12-10 断电冷启，overlay 运行时装机态完整保留）**：uptime 2min 全服务自启——sing-box/chinadns-ng 在跑（enabled=1 rc.d 自启）、passwall 表 **109 规则含 4 条标准 hook 链全在（nft 链缺失 bug 冷启动不复现，init 从零建链正确）**、chrony 同步、rc.local dnsmasq 护栏执行、crontab 在位、透明代理实测 direct google204=204 出口=节点 IP；dmesg 唯一异常 an8855-switch probe -110 = **良性启动噪音**（实际交换芯片 MT7531 全口在位 + 2.5G CPU 口 up，br-lan 流量正常；an8855 驱动探测本机不存在的芯片，属每启动固有噪音；TTL 日志落盘已移出待办，将来有机会再测）。前一棒 run #19（`f0a35035…` 12.50 MiB）2026-12-08 刷入、验收 + 冷启动 ×3 通过，已被 run#21 换代；run #11（`496212bf…` 65MB）已成历史 |
| 引导链（在役） | **官方 ddr4 preloader（`50aa4a8c…`）+ fip-fit（`2821db8d…`，banner `U-Boot 2022.07 Feb 08 2025`——编译日期 = 2025-02-08 分发日；`Sep 18 2023` 系 expand/stock 旧变体日期，误归因已勘废；含主线 FIT #80；drive.wrt.moe 系）+ 自构建 run#21（`7a3bfa92…`，2026-12-09 起在役；此前 run#19 `f0a35035…`）**，LAN `192.168.3.1`。该组合冷启动 ×3 实证（run#19 时代 12-08），BL2 保持不变是 12-05 事故的教训。12-05 挂死态已成历史；12-07 复活的 mzwrt 25.12 态已被 run#19→run#21 先后换代。见故障档案 `incident-20261205-fipfit-brick.md` §三/§结案 与恢复手册 §十一 |
| c091498 / run #11 早期失败 | 大镜像在旧链下不生效（体积级联现象：22.56/28.25MiB 正常、48.37MiB init 死循环、65MB 未生效）；官方链 `ubi read` 读整卷无此问题。「fip-fit 读大卷挂死」是历史归因，缺串口证据且与 12-07 TTL 实测（halt 在 preloader 阶段、早于 U-Boot）矛盾；32MiB 数字来自 issue #153 他人日志的内存布局推导，非本项目源码。瘦镜像 ≤28MiB 保留为风险规避纪律。详见 incident 文档 §三/§四 |
| 官方链软恢复通道 | RESET 上电触发 TFTP recovery（内嵌 serverip=192.168.1.254 + bootfile 名，蓝灯）；`boot_tftp_forever` 无限兜底；**无 web recovery**（RESET 语义=触发 TFTP，非网页）。已实战验证 |
| bl2/fip 写入边界 | 内核层 dts read-only 全灭 ✓（与 recovery 血统无关）；但 **官方 uboot env 内嵌 bl2/fip 写入器**（`boot_tftp_write_fip` 等，`fw_setenv` 注入 bootcmd 可软触发）——12-05 已实战使用并直接导致挂死事件（TFTP + uboot 层 mtd 写入，哈希命中但冷启动挂死）。**教训：软通道写入后必须冷启动验证；bootloader 手术前必须有串口在位** |
| 上一代失败件 | c091498 与 run #11 同为大镜像在旧链下不生效，非镜像内容问题；机制未定案，不作为变砖根因 |

## 九、bootloader 恢复体系（FIT，摘要自本地刷机档案）

> 完整步骤与文件 SHA256 见本地档案 rax3000m/README.md 第二节；此处摘要供快速定位。
- **前提**：第三方 U-Boot 在位（2024-01 刷入 1027/expand）；本机 uboot 含 `bl2.html` /
  `uboot.html` 页面，**四步全程网页操作**，无需 TTL/SSH
- **入口**：断电 → 按住 RESET 孔再上电 → 指示灯闪烁后绿灯常亮 → `http://192.168.1.1`
  （电脑固定 IP `192.168.1.2/24`）。⚠️ 必须**手动**按键进入；系统故障自动落入 uboot
  时切勿刷写
- **四步**：① `bl2.html` 刷 preloader（BL2）→ ② `uboot.html` 刷 fip-fit（换新 uboot）
  → ③ 再手动进 uboot 刷 initramfs-recovery.itb（进恢复模式，root 无密码）→ ④ 恢复模式里
  刷 sysupgrade.itb。⚠️ "能进后台不代表就可以食用了"——必须刷完第④步。
  - recovery 后台 IP **双口径**：mzwrt recovery = `192.168.10.1`（上述档案口径）；
    本项目 run#19 自构建 recovery 受 `files/etc/uci-defaults/99-rax3000m-custom` overlay
    影响 = `192.168.3.1`（**2026-12-08 实机实证**：webui 上传 recovery 后直接落到 3.1）。
  - recovery = initramfs 内存运行的**完整 LuCI 系统**（含全部功能），非精简工具车；但配置
    与安装的包掉电即失，故必须第④步 sysupgrade 固化。
  - **2026-12-08 实操路径**：③ 步用 fip-fit **webui**（RESET ≥15s → `http://192.168.1.1`）
    上传 initramfs-recovery.itb 走通——webui 上传 = 写 recovery 卷并引导，**sysupgrade.itb
    绝不能喂 webui 主页**（直写 fit 卷 = 无 overlay 死系统）。
- **preloader DDR 变体**：官方 25.12 拆 DDR3/DDR4 两版，RAX3000M NAND 为 **DDR4**，
  刷错不启动；用自有 BL2（从 mtd0 备份头部 1 MB 提取）可天然规避
- **救援**：reset 5 秒进 web failsafe；环境变量损坏可 `mtd erase u-boot-env`
- **终极保险**：整片 mtd0 全量备份（2024-01 态）写回 = 回到当时可用状态；
  现役态（跑稳后）重备份在待办
- **互通性**：FIT uboot 刷好后与官方 OpenWrt 布局兼容——官方 / 自编 / 第三方成品的
  sysupgrade.itb 可互换当第④步（自编件受 §八 验证边界约束）
