# RAX3000M 刷机、升级与回滚纪律

> 基于本仓库 `main` 分支的构建产物与预置脚本整理。只记录**构建侧可确定**的事实；
> bootloader 具体恢复入口未在已知信息中固化，实际以设备 bootloader 与厂商资料为准。

## 一、产物识别

- 产物目录：`openwrt/bin/targets/mediatek/filogic/`
- Actions artifact：`rax3000m-nand`（保留 90 天）
- 刷机前确认镜像名含 `cmcc_rax3000m` 且为 `squashfs-sysupgrade` 类型；
  `sha256sums` 与实际下载文件哈希一致。
- 同时留存 `manifest`、`config.buildinfo`、对应 commit / tag，便于溯源。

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
4. 管理通道：确认 SSH / LuCI 在新固件首启后可达；首启 LAN 段为 `192.168.2.0/24`，网关 `192.168.2.1`。
5. 回滚镜像：本地保留上一版可刷固件与 SHA256；Actions 产物 90 天内可重下。
6. bootloader 不动：已知信息未包含 RAX3000M 的 bootloader 刷写步骤，不要臆造。

## 四、升级路径

> ⚠️ **本仓库产物尚无成功实刷记录**：唯一一次试刷（c091498）引导失败、排查暂停——
> 直刷路径对自编译 itb 属未验证，重试前先读 §八。

- 同目标、同设备：`sysupgrade` 直刷；是否保留配置按需要决定，
  跨大版本或换了包集合时建议不保留配置，回到首启预置流程。
- 从其他底座 / 其他设备固件切来：不假设可直接 sysupgrade；先核对分区布局与校验和，
  必要时走设备 bootloader 的恢复入口（以实际 bootloader 支持为准）。
- 刷写中保持供电、不要刷新页面或断电；写完后等待首启脚本执行完再验收。

## 五、首启验收清单

按 `files/etc/uci-defaults/99-rax3000m-custom` 与 `zz-rax3000m-passwall` 逐项确认：

| 项 | 预期 |
|---|---|
| LAN IP | `192.168.2.1` |
| apk 源 | `/etc/apk/repositories.d/distfeeds.list` 域名已切清华镜像 |
| 时区 | `CST-8` / `Asia/Shanghai` |
| NTP | `chrony` 在运行，busybox `sysntpd` 已停用 |
| 无线 | radio 与 SSID 两层 `disabled=0`（默认开放网络，按需在 LuCI 配加密） |
| dropbear | 取消 `DirectInterface` 绑定，监听全接口，22 端口可达 |
| PassWall | `/etc/config/passwall` 完整骨架存在；geo 源为 jsdelivr，每日 4:00 更新 |
| 内核参数 | `sysctl net.ipv4.tcp_congestion_control` = `bbr`，`net.core.default_qdisc` = `cake` |

若任一项不符，先查对应预置脚本是否被执行（uci-defaults 成功执行后会自删；非 0 会下次重试）。

## 六、回滚

1. **镜像回滚**：用上一版 sysupgrade 镜像 + 备份配置刷回；Actions 产物与本地归档二选一。
2. **配置回滚**：`sysupgrade -b` 备份还原；不保留配置刷入后需重装用户侧软件。
3. **构建态回滚**：git tag / commit 定位源码状态，重跑 workflow 复现固件。
   合并前备份标签 `backup/main-before-k2p-merge` 指向 `c091498`（2026-12-03 补建并推送；
   若本地缺标签，按 commit `c091498` 直达——它是 merge `85a5db6` 的第一父提交）。
4. **凭据回滚**：构建文件不存凭据；节点凭据只从服务端备份或本地档案恢复。

## 七、归档原则

- Actions 产物 90 天后自动删除；现役固件的 SHA256 记录 + commit / tag 是唯一长期溯源链。
- 本地只留可刷镜像 + `manifest` + `sha256sums` + `config.buildinfo`，不留 `packages/` 目录。
- 历史归档按同一规则维护，过期或已被新版本取代的按原则清理。

## 八、实机现状与验证边界（2026-11-29 快照，刷机决策前必读）

> 依据本地刷机档案（rax3000m/README.md 第二节与待办节）。本节补齐本文前几节
> "只记录构建侧事实"留下的空白。

| 项 | 事实 |
|---|---|
| 设备现役系统 | **mzwrt 25.12**（成品路线，OpenClash 透明代理，主网关）——不是本仓库产物 |
| 本仓库产物实刷记录 | **仅一次且失败**：c091498 自编译 sysupgrade.itb 试刷**未起**（引导失败），排查已暂停（用户 2026-11-29 明示） |
| 暂停期间的前置决策 | 续查前先决策是否**换刷官方 ddr4 FIP**（`cmcc_rax3000m-nand-ddr4-bl31-uboot.fip`，1,062,988 B，装得下 2 MiB FIP 分区）作为排查方向 |
| 失败件溯源 | 本地档案 `download/selfbuild-c091498/`（sysupgrade.itb SHA256 `4f348ebdea0ceaf3e0088c43f76507abc7514ee2263a6bc80f7dc89806986c99`，与构建核验记录一致）；排查证据存本地临时目录（易失，续查前先归档） |
| 对 §四 的影响 | "同目标 sysupgrade 直刷"对本仓库产物属**未验证路径**；理论同构（§九 互通性）不等于实机已证 |

## 九、bootloader 恢复体系（FIT，摘要自本地刷机档案）

> 完整步骤与文件 SHA256 见本地档案 rax3000m/README.md 第二节；此处摘要供快速定位。
> 本文初版称"恢复入口未在已知信息中固化"与本地档案不符，本节修正。

- **前提**：第三方 U-Boot 在位（2024-01 刷入 1027/expand）；本机 uboot 含 `bl2.html` /
  `uboot.html` 页面，**四步全程网页操作**，无需 TTL/SSH
- **入口**：断电 → 按住 RESET 孔再上电 → 指示灯闪烁后绿灯常亮 → `http://192.168.1.1`
  （电脑固定 IP `192.168.1.2/24`）。⚠️ 必须**手动**按键进入；系统故障自动落入 uboot
  时切勿刷写
- **四步**：① `bl2.html` 刷 preloader（BL2）→ ② `uboot.html` 刷 fip-fit（换新 uboot）
  → ③ 再手动进 uboot 刷 initramfs-recovery.itb（进恢复模式，后台 `192.168.10.1`，
  root 无密码）→ ④ 恢复模式里刷 sysupgrade.itb。⚠️ "能进后台不代表就可以食用了"
  ——必须刷完第④步
- **preloader DDR 变体**：官方 25.12 拆 DDR3/DDR4 两版，RAX3000M NAND 为 **DDR4**，
  刷错不启动；用自有 BL2（从 mtd0 备份头部 1 MB 提取）可天然规避
- **救援**：reset 5 秒进 web failsafe；环境变量损坏可 `mtd erase u-boot-env`
- **终极保险**：整片 mtd0 全量备份（2024-01 态）写回 = 回到当时可用状态；
  现役态（跑稳后）重备份在待办
- **互通性**：FIT uboot 刷好后与官方 OpenWrt 布局兼容——官方 / 自编 / 第三方成品的
  sysupgrade.itb 可互换当第④步（自编件受 §八 验证边界约束）
