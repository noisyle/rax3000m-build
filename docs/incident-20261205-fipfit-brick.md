# 故障档案 IR-20261205-01：RAX3000M 刷回 fip-fit 后整机挂死

> 性质：引导链手术失败 → 整机挂死（砖），软通道全关，待硬件救援。
> 本档案为正式沉淀：时间线、根因、教训、恢复方案。执行细节证据链见 findings §八；
> 恢复操作手册见 `ch341a-ttl-rescue-runbook-20261205.md`。

## 〇、元信息

| 项 | 值 |
|---|---|
| 设备 | CMCC RAX3000M NAND 版（MT7981A / SPI-NAND W25N01GV 128MB / DDR4 / RAM 512MB） |
| 故障日期 | 2026-12-05 |
| 触发动作 | 执行用户既定优先级第 1 步「刷回旧 web uboot（fip-fit）」：官方链下 fw_setenv 注入 bootcmd，TFTP 写入 stock BL2 + fip-fit，随后冷启动 |
| 当前状态 | **挂死**：LED 不亮、无 DHCP、192.168.1.1/10.1 ARP 全静默、failsafe webui 两轮探测无响应 |
| 影响范围 | 仅 RAX3000M 本机；K2P 主路由与家庭网络零感知 |
| 恢复路径 | CH341A TTL（首选）→ 只重写 fip 分区为官方 FIP；SOP8 编程器（兜底） |
| 档案状态 | 挂死待援时点归档；TTL 救援后应补「复盘附录」验证根因假设 |

## 一、故障摘要

一句话：**数据层写入完美（哈希双向精确命中），但被「软重启引导成功」假象误导，新引导链（stock BL2 + fip-fit）从未经过真实验证即交付出厂；冷启动首跑在读 65MB fit 卷时挂死，且 failsafe webui 同样未存活——在没有串口的条件下进行了 bootloader 手术，最终失去一切软恢复通道。**

NAND 三层现状（回读哈希实证）：

| 层 | 内容 | 哈希前缀 | 状态 |
|---|---|---|---|
| bl2 | 出厂 stock preloader（2024-01 全片备份头部） | `b7e19b2c` | 完好（本次写回的原样出厂件） |
| fip | fip-fit（bl-mt798x 2023-09 构建，web uboot） | `2821db8d` | **挂死元凶（高概率）** |
| ubi | run #11 sysupgrade.itb（65MB fit 卷） | `496212bf` | 数据层完好 |

软通道状态：webui/failsafe ✗、SSH ✗、官方 uboot（已被替换）✗、系统内 mtd ✗、RESET→TFTP 语义 ✗（fip-fit 的 RESET 语义是 webui 非 TFTP）。

## 二、时间线（含证据）

| # | 时点 | 事件 | 证据/备注 |
|---|---|---|---|
| T0 | 12-04～12-05 午前 | 官方三件套（preloader `50aa4a8c` + FIP `a519e353`）+ run#11 稳定运行于二级路由调试态；PassWall 出口金标准通过 | 铺垫态，一切正常 |
| T1 | 12-05 午后 | 用户定优先级：刷回 web uboot > 瘦固件 > …；发现官方 uboot env **内嵌 bl2/fip 写入器**（`boot_tftp_write_fip` / `boot_tftp_write_bl2`，尾部自动 `reset_factory` 防循环）→ `fw_setenv` 注入 `bootcmd=run boot_tftp_write_fip ; run boot_tftp_write_bl2 ; run boot_ubi` | 武器化官方 env，免串口免交互 |
| T2 | 12-05 | 第一次 reboot：TFTP 零请求——PC 网线在 K2P，而 **uboot TFTP 只绑 LAN 口**。安全短路生效（未写分区、env 注入保留），设备回到 run#11 | 塞翁失马：短路保住了后续重试机会 |
| T3 | 12-05 | PC 网线换回 RAX LAN + 补 1.254 → 第二次 reboot：fip-fit 251,452B（4.1s）+ stock BL2 230,232B（0.1s）两次 TFTP 交付；uboot 执行 mtd erase/write | tftpd 日志 |
| T4 | 12-05 | SSH 回读 bl2/fip 分区：哈希**双向精确命中**（`b7e19b2c` / `2821db8d`）；设备随后「正常」引导 run#11（DHCP/SSH/PassWall 全活）→ 误判「32MiB cap 翻案 + 新链工作正常」 | **此判定错误**，见 T6 |
| T5 | 12-05 | 用户断电 → 通电（fip-fit + stock BL2 首次真实运行）：**灯不亮、无 DHCP** | 冷启动 = 新链首跑 |
| T6 | 12-05 | 认知修正：T4 的「成功」是**官方 uboot 的 RAM 实例**执行完写入后顺手 `run boot_ubi`——走的仍是旧链，新链从未被执行过。软重启假象实锤 | 核心教训来源 |
| T7 | 12-05 | 两轮 failsafe 探测（断电→RESET 按住 20-30s 上电→持续探 192.168.1.1 ARP+TCP80，各 ~2 分钟）：**全静默**。fip-fit webui 亦未存活 | 挂点早于 failsafe 检测或 failsafe 路径本身挂 |
| T8 | 12-05 | 救援决策：CH341A 二合一（TTL 首选 + SOP8 兜底）；tftp-root 重排（官方 FIP 上位官方命名，fip-fit 改名隐退防误刷）；TTL runbook 建立 | 本文第六节 |

## 三、根因分析（三层洋葱）

### L1 直接触发（高概率假设，待 TTL 实锤）
fip-fit（bl-mt798x 2023-09）引导路径读 65MB fitblk 卷挂死（uboot 层静默挂）。旁证：
- 历史 mzwrt 时代同链引导 22.56/28.25 MiB 正常、48.37 MiB initramfs 全量加载截断（红灯循环）——大卷处理缺陷有前科
- 冷启动连 failsafe webui 都不活：若挂点仅在「读 production 卷」，failsafe 检测通常先于 bootcmd……两轮 RESET 探测静默说明挂点更早，或该构建的 failsafe 路径本身有恙。**精确挂点只能靠串口输出定位**
- 次要怀疑：官方 uboot 的 mtd 写入器与 bl-mt798x 血统 bl2 的 BMT 语义错位——但 bl2 写入数据=出厂原样、fip 挂死由 fip-fit 自身读路径解释更自洽，降为次要

### L2 认知误判（本次事故的直接放大器）
**软重启验证假象**：分区写入时官方 uboot 的 RAM 实例仍在运行，写入完成后它顺手执行的 `boot_ubi` 引导的是旧链（官方 uboot 引导 run#11 本就无任何障碍）。因此：
- 「引导成功」不代表新链可用
- 「哈希回读命中」只证明数据层无损，不证明可引导性
- 两个「成功信号」叠加，产生了错误的信心

### L3 结构性盲区（根）
**没有串口就做引导链手术**。新链首跑不可观测、不可干预、失败不可诊断；TFTP 交付到 mtd 写入窗口仅 ~5 秒，写入后唯一验证手段是冷启动——一锤子买卖。12-04 切官方链同样属于盲换，只是官方链恰好能引导 65MB 卷（运气好而非方法对）。

## 四、cap 假设演化史（知识资产，防止后人再走弯路）

| 版本 | 时点 | 内容 | 状态 |
|---|---|---|---|
| v1 | 11-29（c091498 失败时） | fip-fit 读卷有 ~32MiB 上限（22.56/28.25 过、48.37 截断、64.99 放弃） | 近似正确的经验值，机制解释错误 |
| v2 | 12-05 14:40 | 「cap 翻案」：官方链引导 65MB 成功 → 认为无上限 | 错误：官方 uboot RAM 实例 ≠ fip-fit |
| **v3（最终）** | 12-05 冷启动实证 | **fip-fit「大卷挂死」**：65MB fitblk 卷读取挂死（本事故触发点）；48MB initramfs 全量加载截断；≤28MB 安全（mzwrt 时代实证）。官方链 `ubi read` 读整卷无限制 | 在役结论，TTL 后可再验证 |

工程含义：run #12 瘦镜像 <28MB 方向维持；fip-fit 的 web 刷写路径（initramfs 全量加载）同样受限；fip-fit 回归的先决条件 = 在役卷 ≤28MB。

## 五、影响评估

| 对象 | 影响 |
|---|---|
| K2P 主路由 | 零影响（养家正常，端口转发/DDNS 均在 K2P） |
| 家庭网络 | 零感知 |
| RAX3000M | 挂死；软通道全关；ubi 卷数据层完好，硬件无损 |
| 项目进度 | Phase D 交接推迟（本来就未开始）；run #12 构建与设备解耦，不受阻 |
| 调试资产 | 全部在位：PC 1.254 secondary、tftp-root 弹药（官方三件+recovery+改名后的 fip-fit）、TFTP server 脚本、2024-01 全片备份 |

## 六、恢复方案

**首选：TTL 串口**（runbook：`ch341a-ttl-rescue-runbook-20261205.md`）
- CH341A UART 模式，115200 8N1，uboot CLI 窗口 → TFTP 拉官方 FIP（`a519e353`，1,062,988B）→ `mtd erase fip && mtd write fip $loadaddr $filesize` → 拔电冷启动
- **只写 fip，bl2 全程不碰**（出厂原样）→ 无论写成什么样串口可无限重来，无砖死风险
- 串口输出同时完成 L1 挂点定位（诊断价值独立于救援成败）

**兜底：SOP8 编程器**（CH341A 夹具 + NeoProgrammer，W25N01GV 裸 page 读写）
- 先整片读出与 2024-01 全片备份（sha256 `710300c8`，见 §八）比对坏块映射，再线性写头部 bl2/fip 区域

**恢复后验证门**：冷启动 LED 正常时序 → PC（RAX LAN）拿 3.x DHCP → SSH 进 run#11 → PassWall 出口金标准（代理出口 ≠ 直连出口）。

**防复发（Phase 2 铁律）**：在役卷 ≤28MB（run #12 瘦镜像）之后，fip-fit 才允许回归；任何 bootloader 写入的前置条件 = 串口已在位并验证过输出。

## 七、教训清单（泛化）

1. **冷启动铁律**：分区写入后的软重启引导成功毫无证明力——写入者的 RAM 实例会掩盖新链的一切问题。必须拔电重插验证。
2. **数据层验收 ≠ 引导层验收**：哈希回读命中只证明字节写对了，不证明能启动。两层验收不可互相替代。
3. **引导链手术前必须有「体外循环」**：串口或编程器先到位、先验证，再动 bootloader。没有退路的写入窗口不值得开。
4. **环境注入 bootcmd 是单发武器**：本次唯一按预期工作的保险丝是 `reset_factory` 自动清 env 防循环——防循环设计必须保留。
5. **uboot TFTP 绑定 LAN 口**：PC 位置错误 = TFTP 静默不达（反而触发安全短路救了一次）；TFTP 阶段 PC 必须在目标口上。
6. **Windows 网络运维坑**：`netsh set address static` 锁死 DHCP 模式；secondary IP 随接口 down/接口事件蒸发，每次用前必查。
7. **bl2 分区尾部**：出厂 bl2 数据比 OpenWrt 官方切片长（230,232B 之后仍有 ~8KB 非 FF 数据）；写 bl2 应写分区全量或先确认尾部语义。
8. **固件备份窗口**：「现役态重备份全片」在待办里躺了一天，没能赶在挂死前完成——备份窗口不等人（所幸 2024-01 全片备份兜住了最坏情况）。

## 八、资产快照（本档案时点）

| 资产 | 位置 | 指纹 |
|---|---|---|
| **2024-01 全片备份**（出厂态，SOP8 终局参照） | `01_full-flash-backup/mtd0_spi0.0.bin.gz`（51,105,379B） | gz: `e27567f2…`；解压 128MB: `710300c8…`（/tmp/mtd0.bin 为其解压副本，**易失**） |
| 官方 FIP（救援主目标） | `download/selfbuild-9a7401d/…nand-ddr4-bl31-uboot.fip`（1,062,988B）+ tftp-root 官方命名副本 | `a519e353` |
| 官方 preloader | 同目录 `…nand-ddr4-preloader.bin`（230,232B） | `50aa4a8c` |
| stock BL2 | tftp-root `…nand-preloader.bin` / `bl2.bin` | `b7e19b2c` |
| fip-fit（已改名隐退） | tftp-root `mt7981-cmcc_rax3000m-nand-fip-fit.bin`（251,452B） | `2821db8d` |
| mzwrt recovery（官方链可引导的备用活系统） | tftp-root `…initramfs-recovery.itb`（23,658,496B） | — |
| run #11 刷机件 | `download/selfbuild-9a7401d/…squashfs-sysupgrade.itb`（68,157,710B） | `496212bf` |
| TFTP server 脚本 | `C:\Users\anyon\AppData\Local\Temp\opencode\tftpd.js`（绑 0.0.0.0:69，root=tftp-root；后台 2h 强杀，用时现启） | — |
| TTL runbook | `build/docs/ch341a-ttl-rescue-runbook-20261205.md` | — |
| PC 侧 | 192.168.1.254 secondary（ifIndex 18，每次用前重查）；网线位置=uboot TFTP 口（RAX LAN） | — |

## 九、交叉引用

- `run11-flash-findings-20261205.md` §八：执行实录与当时点判定（含两次误判的原始记录）
- `ch341a-ttl-rescue-runbook-20261205.md`：TTL 救援操作手册
- `rax3000m-flash-and-upgrade.md` §八/§九：实机现状快照与 bootloader 恢复体系
- `20261204-mainrouter-cutover-plan.md`：Phase C/D 交接计划（Phase D 未开始，不受本故障影响）

---

## 结案（2026-12-07）

本故障闭环：mtk_uartboot 注入（BROM 免 strap）→ RESET 按钮 bootmenu 入口 → mzwrt 官方 Flash-NAND 两段式安装（preloader + fip-fit + recovery → recovery 内刷 sysupgrade），冷启动 x3 复验通过，设备恢复 mzwrt 稳态（LAN 192.168.10.1）。

根因定案：T0 halt = stock preloader DDR 训练冷态敏感（非数据层）；「直刷 sysupgrade 无配置」= uboot 菜单直刷绕过了 recovery→sysupgrade 两段式导致无 rootfs_data overlay。

完整时间线、踩坑实录、弹药清单见 ch341a-ttl-rescue-runbook-20261205.md §十一 与 download/tftp-root/README.md。
