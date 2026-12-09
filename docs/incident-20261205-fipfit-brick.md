# 故障档案 IR-20261205-01：RAX3000M 刷回 fip-fit 后整机挂死

> 性质：引导链手术失败 → 整机挂死（砖），软通道全关，待硬件救援。
> 本档案为正式沉淀：时间线、根因、教训、恢复方案。执行细节证据链见 findings §八；
> 恢复操作手册见 `ch341a-ttl-rescue-runbook-20261205.md`。

## 〇、元信息

| 项 | 值 |
|---|---|
| 设备 | CMCC RAX3000M NAND 版（MT7981A / SPI-NAND W25N01GV 128MB / DDR4 / RAM 512MB） |
| 故障日期 | 2026-12-05 |
| 触发动作 | 执行用户既定优先级第 1 步「刷回旧 web uboot（fip-fit）」：官方链下 fw_setenv 注入 bootcmd，TFTP 写入 fip-fit + stock BL2——在役的官方 ddr4 preloader `50aa4a8c` 被换成 stock 出厂件 `b7e19b2c`，两颗引导件同时更换，随后冷启动 |
| 故障期状态（2026-12-05） | **挂死**：LED 不亮、无 DHCP、192.168.1.1/10.1 ARP 全静默、failsafe webui 两轮探测无响应 |
| 影响范围 | 仅 RAX3000M 本机；K2P 主路由与家庭网络零感知 |
| 恢复路径 | TTL 诊断 + mtk_uartboot 注入 + mzwrt Flash-NAND 两段式重装（见结案章节），SOP8 编程器未动用 |
| 档案状态 | **已结案（2026-12-07）**：现役 = 官方 ddr4 preloader + fip-fit，冷启动 ×3 通过；根因定案与复盘见文末「结案」章节与 §三 |

## 一、故障摘要

一句话：**刷入大镜像本身没有变砖——run#11（65MB fit 卷）在官方链（preloader `50aa4a8c` + FIP `a519e353`）下稳定运行。变砖发生在随后"刷回 web uboot"的引导链手术：两颗引导件同时被换（官方 ddr4 preloader → stock 出厂件 `b7e19b2c`，官方 FIP → fip-fit `2821db8d`），而这次新链从未真正运行过——软重启的"成功"由官方 uboot 的 RAM 实例完成；冷启动首跑在 preloader 加载 FIP 阶段 `System halt!`（TTL 实测 §三），早于 U-Boot，整机静默。在没有串口的条件下做 bootloader 手术，最终失去一切软恢复通道。**

NAND 三层现状（回读哈希实证）：

| 层 | 内容 | 哈希前缀 | 状态 |
|---|---|---|---|
| bl2 | 出厂 stock preloader（2024-01 全片备份头部） | `b7e19b2c` | 完好；但**替换掉了在役且已验证的官方 ddr4 preloader `50aa4a8c`** |
| fip | fip-fit（bl-mt798x 2025-02-08 构建，含 mainline FIT #80，web uboot） | `2821db8d` | 数据层完好；12-07 换回官方 ddr4 preloader 后同颗 fip-fit 冷启动 ×3 通过 |
| ubi | run #11 sysupgrade.itb（65MB fit 卷） | `496212bf` | 数据层完好 |

软通道状态：webui/failsafe ✗、SSH ✗、官方 uboot（已被替换）✗、系统内 mtd ✗、RESET→TFTP 语义 ✗（fip-fit 的 RESET 语义是 webui 非 TFTP）。

## 二、时间线（含证据）

| # | 时点 | 事件 | 证据/备注 |
|---|---|---|---|
| T0 | 12-04～12-05 午前 | 官方三件套（preloader `50aa4a8c` + FIP `a519e353`）+ run#11 稳定运行于二级路由调试态；PassWall 出口金标准通过 | 铺垫态，一切正常；65MB 大镜像在官方链上无引导问题 |
| T0.5 | 12-04～12-05 午前之前 | 自编 c091498 / run#11 大镜像在旧链下刷入未生效 → 怀疑 bootloader 不匹配 → 换装官方 ddr4 链后 run#11 上线 | 「大镜像不生效」是先发问题，也是换链的动因；其失败链未留存串口证据 |
| T1 | 12-05 午后 | 用户定优先级：刷回 web uboot > 瘦固件 > …；发现官方 uboot env **内嵌 bl2/fip 写入器**（`boot_tftp_write_fip` / `boot_tftp_write_bl2`，尾部自动 `reset_factory` 防循环）→ `fw_setenv` 注入 `bootcmd=run boot_tftp_write_fip ; run boot_tftp_write_bl2 ; run boot_ubi` | 武器化官方 env，免串口免交互 |
| T2 | 12-05 | 第一次 reboot：TFTP 零请求——PC 网线在 K2P，而 **uboot TFTP 只绑 LAN 口**。安全短路生效（未写分区、env 注入保留），设备回到 run#11 | 塞翁失马：短路保住了后续重试机会 |
| T3 | 12-05 | PC 网线换回 RAX LAN + 补 1.254 → 第二次 reboot：fip-fit 251,452B（4.1s）+ stock BL2 230,232B（0.1s）两次 TFTP 交付；uboot 执行 mtd erase/write。**两颗引导件同时更换**：在役已验证的官方 ddr4 preloader `50aa4a8c` 被 stock 出厂件 `b7e19b2c` 取代 | tftpd 日志；这是本次事故的关键变量 |
| T4 | 12-05 | SSH 回读 bl2/fip 分区：哈希**双向精确命中**（`b7e19b2c` / `2821db8d`）；设备随后「正常」引导 run#11（DHCP/SSH/PassWall 全活）——该引导由官方 uboot 的 RAM 实例执行，新链并未运行（见 T6） | 哈希命中只证明数据层无损 |
| T5 | 12-05 | 用户断电 → 通电（fip-fit + stock BL2 首次真实运行）：**灯不亮、无 DHCP** | 冷启动 = 新链首跑；12-07 TTL 实测此状态为 preloader 阶段 `System halt!`，早于 U-Boot |
| T6 | 12-05 | T4 的「成功」是**官方 uboot 的 RAM 实例**执行完写入后顺手 `run boot_ubi`——走的仍是旧链，新链从未被执行过 | 核心教训来源 |
| T7 | 12-05 | 两轮 failsafe 探测（断电→RESET 按住 20-30s 上电→持续探 192.168.1.1 ARP+TCP80，各 ~2 分钟）：**全静默**。fip-fit webui 亦未存活 | 与 halt 早于 U-Boot 一致：webui/failsafe 根本没机会运行 |
| T8 | 12-05 | 救援决策：CH341A 二合一（TTL 首选 + SOP8 兜底）；tftp-root 重排（官方 FIP 上位官方命名，fip-fit 改名隐退防误刷）；TTL runbook 建立 | 本文第六节 |

## 三、根因分析

### L1 直接触发：BL2 替换后引导链在 preloader 阶段 halt

12-05 同时更换了 BL2 与 FIP。12-07 TTL 串口给出唯一直接观测：preloader 码块（`F0: 102B / FA / F9 / V0 / 00-02 / BP / EC / T0`）打印完整后 **`System halt!`**——挂在 BL2 加载 FIP 阶段，**早于 U-Boot**（runbook §四 M2.5）。因此 U-Boot 层的读卷代码根本还没运行。

对照实证锁定变量为 BL2：12-07 救援后恢复为**官方 ddr4 preloader `50aa4a8c` + 同一颗 fip-fit `2821db8d`**，冷启动 ×3 通过。同一颗 fip-fit 在两种 BL2 状态下一个 halt、一个正常（stock 侧在救援期另见一次成功后复挂的间歇记录，runbook §11.1.4），排除 fip-fit 本身为挂死元凶；stock 出厂 BL2 `b7e19b2c`（含其切片写入方式，见下段）与 fip-fit 的组合是直接故障区间——具体机制候选：①配对语义不兼容；②bl2 出厂尾部数据被整分区擦除清除（见下段）；③stock preloader DDR 训练冷态敏感（runbook §11.2，仅解释更早的 T0 间歇挂）。三者未分离定案。

「官方 uboot 的 mtd erase/write 写 bl-mt798x 引导件」也在此列：字节哈希精确命中 ≠ 物理布局语义一致。本次 bl2 写入宏 = `mtd erase bl2 && mtd write bl2`（官方 FIP 内 env 宏实证，2026-12-09 复核）——**整分区擦除**把出厂 bl2 尾部 8,018B 非 FF 数据一并清除，故 12-05 分区态 = stock 切片 + FF 尾，与 11-29 全量 1MB 写入（尾部完好、曾正常运行一周）**并不等价**；「尾部数据缺失」由此升级为根因候选之一（教训 §七.7 同步升格）。工程规则不变：保持官方 preloader、bl2 写分区全量、串口先行。

### L2 软重启验证假象（放大器）
分区写入时官方 uboot 的 RAM 实例仍在运行，写入完成后它顺手执行的 `boot_ubi` 引导的是旧链（官方 uboot 引导 run#11 本就无任何障碍）。因此：
- 「引导成功」不代表新链可用
- 「哈希回读命中」只证明数据层无损，不证明可引导性
- 两个「成功信号」叠加，产生了错误的信心

### L3 触发动因：大镜像在旧链下不生效
先发事件是 c091498 / run#11 大镜像在旧链下刷入未生效（T0.5），当时归因于 bootloader 不匹配，才引出换链手术。65MB 镜像本身不是 brick 原因：它在官方链上完整引导、DHCP/SSH/PassWall 全活。此前的「fip-fit 读大卷挂死」判断缺少串口证据，且与 L1 的 halt 阶段矛盾——大卷现象的记录见 §四，不再作为本事故根因。

### L4 结构性盲区（根）
**没有串口就做引导链手术**。新链首跑不可观测、不可干预、失败不可诊断；TFTP 交付到 mtd 写入窗口仅 ~5 秒，写入后唯一验证手段是冷启动——一锤子买卖。

## 四、体积级联观测与证据等级

实测记录（保留为现象，非根因）：22.56 MiB（mzwrt 24.10 recovery）✓ / 28.25 MiB（mzwrt 25.12 sysupgrade）✓ / 48.37 MiB（自编 recovery）内核起但 init 死循环（红灯闪）/ 65 MB（run #11、c091498）在旧链下未生效；官方链 `ubi read` 读整卷无此问题。

关于「32MiB 上限」的证据来源与等级：
- 该数字来自 bl-mt798x issue #153 **他人设备**的串口日志：FIT 加载点 `0x460000cc`、kernel 解压目标 `0x48000000`、34.5 MiB initrd 从 `0x4641b098` 起越过解压区 → `ERROR: new format image overwritten`。差值 `0x2000000` = 32MiB 是内存布局常量推导，**不是分析本项目源码得出**，也未标定为精确阈值。
- 报告者注明「20241115 老版无此问题」，方向与「老版 fip-fit 缺 FIT 支持导致大卷挂死」相反；现役 fip-fit 构建日期为 2025-02-08（晚于 #80 的 2024-09 合并），故该归因不成立。
- issue #153 场景为 initramfs 全量加载溢出，与本项目 fitblk 卷读取是两条路径，不能直接外推。

工程含义：瘦镜像 ≤28MiB 作为**风险规避纪律**保留（run#19/#21 实机验证），不再解释为「fip-fit 大卷挂死」的硬性技术边界。CI 的 28/29MB 门禁为保守余量策略。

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
- CH341A UART 模式，115200 8N1，先读串口确认挂点（实际为 preloader 阶段 `System halt!`，CLI 不可达）→ `mtk_uartboot` 注入 BROM 建立通道 → RESET 键进 bootmenu
- 实际有效路径：Flash-NAND 两段式重装 preloader（官方 ddr4 `50aa4a8c`）+ fip-fit（`2821db8d`）+ recovery → recovery 内刷 sysupgrade → 冷启动 ×3
- **保持官方 ddr4 preloader，不再用 stock 出厂 BL2**——这是本次事故的关键变量
- 串口输出同时完成 L1 挂点定位（诊断价值独立于救援成败）

**兜底：SOP8 编程器**（CH341A 夹具 + NeoProgrammer，W25N01GV 裸 page 读写）
- 先整片读出与 2024-01 全片备份（sha256 `710300c8`，见 §八）比对坏块映射，再线性写头部 bl2/fip 区域

**恢复后验证门**：冷启动 LED 正常时序 → PC（RAX LAN）拿 3.x DHCP → SSH 进 run#11 → PassWall 出口金标准（代理出口 ≠ 直连出口）。

**防复发（Phase 2 铁律）**：保持官方 ddr4 preloader `50aa4a8c`，它与 fip-fit 的配对已冷启动 ×3 实证；BL2 更换须视为独立高风险动作，即便字节哈希命中也要冷启动验证。任何 bootloader 写入的前置条件 = 串口已在位并验证过输出。瘦镜像 ≤28MiB 作为风险规避纪律继续执行。

## 七、教训清单（泛化）

1. **冷启动铁律**：分区写入后的软重启引导成功毫无证明力——写入者的 RAM 实例会掩盖新链的一切问题。必须拔电重插验证。
2. **数据层验收 ≠ 引导层验收**：哈希回读命中只证明字节写对了，不证明能启动。两层验收不可互相替代。
3. **引导链手术前必须有「体外循环」**：串口或编程器先到位、先验证，再动 bootloader。没有退路的写入窗口不值得开。
4. **环境注入 bootcmd 是单发武器**：本次唯一按预期工作的保险丝是 `reset_factory` 自动清 env 防循环——防循环设计必须保留。
5. **uboot TFTP 绑定 LAN 口**：PC 位置错误 = TFTP 静默不达（反而触发安全短路救了一次）；TFTP 阶段 PC 必须在目标口上。
6. **Windows 网络运维坑**：`netsh set address static` 锁死 DHCP 模式；secondary IP 随接口 down/接口事件蒸发，每次用前必查。
7. **bl2 分区尾部**：出厂 bl2 数据比 OpenWrt 官方切片长（230,232B 之后仍有 ~8KB 非 FF 数据）；写 bl2 应写分区全量或先确认尾部语义。
8. **固件备份窗口**：「现役态重备份全片」在待办里躺了一天，没能赶在挂死前完成——备份窗口不等人（所幸 2024-01 全片备份兜住了最坏情况）。
9. **BL2 是独立变量**：换 FIP 时不要顺手换 BL2。字节哈希双向命中只证明写入无损，不证明这对 BL2/FIP 组合可引导；BL2 一旦更换，必须先有串口再冷启动验证。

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

- `run11-flash-findings-20261205.md` §八：执行实录与现场判定
- `ch341a-ttl-rescue-runbook-20261205.md`：TTL 救援操作手册
- `rax3000m-flash-and-upgrade.md` §八/§九：实机现状快照与 bootloader 恢复体系
- `20261204-mainrouter-cutover-plan.md`：Phase C/D 交接计划（Phase D 未开始，不受本故障影响）

---

## 结案（2026-12-07）

本故障闭环：mtk_uartboot 注入（BROM 免 strap）→ RESET 按钮 bootmenu 入口 → mzwrt 官方 Flash-NAND 两段式安装（preloader + fip-fit + recovery → recovery 内刷 sysupgrade），冷启动 x3 复验通过，设备恢复 mzwrt 稳态（LAN 192.168.10.1）。

根因定案：12-05 变砖 = 引导链手术同时更换 BL2 与 FIP，stock 出厂 BL2 `b7e19b2c` 与 fip-fit 组合在 preloader 阶段 `System halt!`（TTL 实测，早于 U-Boot）；对照 = 换回官方 ddr4 preloader `50aa4a8c` + 同一颗 fip-fit，冷启动 ×3 通过。救援中出现的间歇性 T0 halt 与 stock preloader DDR 训练冷态/温度敏感一致，属同一 BL2 变量的另一表现。65MB 大镜像本身无引导问题（官方链实跑通过），不是变砖原因。**2026-12-09 补注**：12-05 的 bl2 写入宏 `mtd erase bl2` 整分区擦除，清除了出厂尾部 8,018B 数据——12-05 分区态（切片+FF 尾）与 11-29 全量写入态（尾部完好、曾正常运行）不等价；「配对语义 / 尾部数据缺失 / DDR 冷态敏感」三候选机制未分离定案，工程结论（保持官方 preloader、勿混搭、串口先行）在任一候选下均成立。

「直刷 sysupgrade 无配置」= uboot 菜单直刷绕过了 recovery→sysupgrade 两段式导致无 rootfs_data overlay。

瘦镜像 ≤28MiB 保留为风险规避纪律（run#19/#21 实机验证）：体积级联现象真实存在，但其「fip-fit 读大卷挂死」的机制归因缺少串口证据、与 L1 矛盾，且 32MiB 数字来自 issue #153 他人日志的内存布局推导而非本项目源码；现役 fip-fit 为 2025-02-08 构建、晚于 #80，原「老版缺 FIT 支持」解释不成立。

完整时间线、踩坑实录、弹药清单见 ch341a-ttl-rescue-runbook-20261205.md §十一 与 download/tftp-root/README.md。
