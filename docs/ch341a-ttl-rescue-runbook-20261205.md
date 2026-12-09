# CH341A TTL 救砖 Runbook（2026-12-05）

> 配套文档：`run11-flash-findings-20261205.md` §八（挂死实录与根因）。
> 状态：已结案（2026-12-07），现役 = 官方 ddr4 preloader + fip-fit + mzwrt 稳态，冷启动 ×3 通过（见 §十一）。本文为挂死态下的 TTL 救援执行手册。

## 一、目标与安全逻辑

**NAND 现状**（12-05 实测回读哈希）：

| 分区 | 在役内容 | 哈希 | 判定 |
|---|---|---|---|
| bl2 | 出厂 stock preloader（替换掉在役的官方 ddr4 `50aa4a8c`） | `b7e19b2c…` | **本次事故关键变量：需换回官方 ddr4 preloader** |
| fip | fip-fit（bl-mt798x 2025-02-08 构建，含 mainline FIT #80） | `2821db8d…` | 数据层完好；12-07 换回官方 ddr4 preloader 后同颗 fip-fit 冷启动 ×3 通过 |
| ubi | run#11 sysupgrade（65MB fit 卷） | — | ✓ 数据层完好 |

**根因定位**：12-07 TTL 实测挂点在 preloader 阶段 `System halt!`（§四 M2.5），早于 U-Boot 读卷代码。对照 = 官方 ddr4 preloader `50aa4a8c` + fip-fit `2821db8d` 冷启动 ×3 通过。故救援目标是恢复这条已验证配对，不是更换 fip 本身。

- 目标链 `官方 ddr4 preloader 50aa4a8c + fip-fit 2821db8d` = 12-07 实测冷启动 ×3 通过的组合
- 官方 ddr4 preloader 与两颗 FIP（官方 `a519e353` / fip-fit `2821db8d`）分别实证过，均无需更换 BL2
- **安全性论证**：串口可用后 bootloader 分区可反复重写，无砖死风险；但必须冷启动验证，软重启无证明力
- 65MB 大镜像不是砖因：官方链 `ubi read` 读整卷完整引导成功

## 二、接线（先断电，后接线）

| CH341A 板 | RAX3000M UART 焊盘 | 说明 |
|---|---|---|
| TXD | RX（或 TX，见下） | **交叉** |
| RXD | TX（或 RX，见下） | **交叉** |
| GND | GND | 必须，共地 |
| 3V3 / 5V / VCC | **绝对不接** | RAX 用自身 12V 供电 |

- CH341A 的 UART 电平是 3.3V，MT7981 UART 也是 3.3V，安全
- **TX/RX 方向拿不准就直接接**——接反只会没输出，无任何损害；没输出时对调重试即可
- **焊盘定位**：主板上找一排 4 个空焊盘（常见丝印 `GND / RX / TX / 3V3` 或 `J1/J2` 附近）：
  - GND 通常是方形焊盘或与金属屏蔽罩/天线馈点通 0Ω
  - 3V3 pad 上电后应有 3.3V（万用表确认）
  - 找不到/无丝印 → **拍主板正反面照片**给指挥端定位
- 接线必须焊（或稳固压接），上电期间线材不得触碰邻近焊点
- **免焊可能**：焊盘若为通孔（空插件孔），公头杜邦线直接插入孔内压稳即可接触；SMD 平贴焊盘才需要焊或按住
- **硬件前置检查（✅ 2026-12-05 已确认）**：用户 CH341A 板有 `GND/RX/TX` 引出 + 跳线切 TTL 模式，无需补购 CH340。注意：①跳到 TTL 后 NeoProgrammer 不可用（SPI/TTL 分时复用，互不冲突）；②若曾为 NeoProgrammer 装 WinUSB 驱动，TTL 模式不出 COM 口，需重装 CH341SER；③两头裸孔场景用**公对公**杜邦线直接插孔（母头插不了裸孔）。TTL 全程无需万用表，错接只会「无输出」，对调重试即可

## 三、驱动与终端

1. 装 **CH341SER** 驱动（WCH 官网）→ 设备管理器出现 `USB-SERIAL CH340 (COMx)`，记下 COM 号
2. **PuTTY** 设置：Connection type=Serial；Serial line=`COMx`；Speed=`115200`；Data bits 8 / Stop 1 / Parity None；**Flow control = None（关键，XON/XOFF 或 RTS/CTS 都会卡死输出）**
3. 顺序：插 CH341A → 开 PuTTY 连上 → **再给 RAX 上电**（否则错过启动输出）

## 四、上电观察里程碑

| 里程碑 | 串口现象 | 判定 |
|---|---|---|
| M1 | 出现输出（哪怕是乱码或 `F0: xxxx` 类代码） | 接线通 ✓ |
| M2 | preloader/DRAM 训练输出（`F0:/F1:/K0:` 之类代码行） | BL2 活 ✓（出厂件正常） |
| M2.5 | **2026-12-07 实测新增**：preloader 阶段码块（`F0: 102B / FA / F9 / V0 / 00-02 / BP / EC / T0`）打印完整后 **`System halt!`**——halt 在 BL2 加载 fip 阶段，**早于 U-Boot**。同款日志见 bl-mt798x issue #90（CMCC XR30）：preloader 读 NAND 下一级失败 → halt。（2026-12-09 补核：该 issue 结案归因 = NAND 硬件烧毁、CPU 加电找不到 NAND——同签名异根因，佐证 M2.5 halt 属「引导介质/下阶段装载失败」族；不影响本项目三候选未定案口径）含义：①接线通 ✓ ②BL2 活 ✓ ③**stock BL2 `b7e19b2c` + fip-fit 的配对在裸读路径下失败**（对照 = 官方 ddr4 preloader `50aa4a8c` + 同颗 fip-fit 冷启动 ×3 通过）④**TTL-CLI 路线（§五）当前不可达**（没有 uboot 可进）→ 走 mtk_uartboot 注入（实际有效路径，§十一）|
| M3 | `U-Boot 2022.07 ...` banner（fip-fit 编译日期 Feb 08 2025） | fip-fit 活 ✓ |
| M4 | `Hit any key to stop autoboot: 3` / bootmenu 倒计时 | **按住 Enter 狂敲** → 进 CLI 或 bootmenu |
| M5 | 倒计时错过 → autoboot 继续 → **中途永久静默**（潜在的大卷加载问题） | 仅适用于 BL2/FIP 已正常引导的场景；本次 12-05 挂死在 M2.5 更早阶段，不走此路径 |

**无任何输出**：对调 TX/RX 重试 → 检查 GND/COM 号/波特率 → 仍无 = BL2 层挂死（TTL 不可救）→ 转 SOP8 兜底。

## 五、CLI 救援命令（到 `CMCC RAX3000M #` 类提示符后）

**优先**：bootmenu 若直接有「Upgrade fip via TFTP」类菜单项 → 选它（文件名以 tftpd 日志为准，缺文件改名即可）。

**通用路线**（逐行粘贴，回车执行）：

```
setenv serverip 192.168.1.254
setenv ipaddr 192.168.1.1
tftpboot $loadaddr openwrt-mediatek-filogic-cmcc_rax3000m-nand-bl31-uboot.fip
mtd erase fip
mtd write fip $loadaddr $filesize
```

- `tftpboot` 传输成功会显示收到的字节数（应为 1,062,988）；失败会 `Retry count exceeded` → 查 PC 侧
- `mtd erase fip` / `mtd write fip` 若提示未知命令 → 停手，把串口输出原文发给指挥端（**不要**退而用裸 `nand` 命令）
- **不要 `saveenv`**（可能触发 ubi attach 走挂死路径；RAM env 够用）
- **不要写 bl2 / factory**
- mtkupgrade 变体：`mtkupgrade fip` 等价（若 env 有）；它抓取的文件名看 tftpd 日志，404 就把官方 FIP 改成它要的名字

## 六、写完后的冷启动验收（铁律）

1. **拔电源 → 重插**（软重启不算数——12-05 教训）
2. 预期：LED 走完正常时序 → PC（RAX LAN 口）拿到 192.168.3.x DHCP → 指挥端 SSH `root@192.168.3.1` 验收 run#11 复活

## 七、tftp-root 弹药清单（2026-12-05 重排后）

| 文件 | 内容 | sha256 前缀 |
|---|---|---|
| `openwrt-…nand-bl31-uboot.fip` | **官方 FIP（救援主目标）** | `a519e353` |
| `fip.bin` | 同上别名 | `a519e353` |
| `openwrt-…nand-preloader.bin` | stock BL2（备用，不计划写） | `b7e19b2c` |
| `bl2.bin` | 同上别名 | `b7e19b2c` |
| `openwrt-…nand-ddr4-preloader.bin` | 官方 preloader（备用） | `50aa4a8c` |
| `openwrt-…initramfs-recovery.itb` | mzwrt recovery（官方链可引导，备用活系统） | — |
| `mt7981-…fip-fit.bin` | fip-fit（**改名隐退**，Phase 2 才用） | `2821db8d` |
| `mt7981_cmcc_rax3000m-bl2.bin` | **bl-mt798x master 自构建 bl2**（238,432B，ATF BL2 含 DDR4 训练参数；与原厂 preloader 不同源，实机训练需 TTL 实测） | `59414d69` |
| `mt7981_cmcc_rax3000m-fip-fixed-parts.bin` | **bl-mt798x master 自构建 fip**（756,465B，U-Boot 2023.07 + mainline FIT + webui；与上者成对，NMBM/fixed-parts 配套） | `c30c0494` |
| `programmer-fip-part-2mib-padded.bin` | **编程器专用**：官方 FIP + 0xFF 补齐至恰好 2MiB（fip 分区整镜像，写物理偏移 0x380000；⚠️ 不可走 TFTP） | `5c4aeeaf` |
| `run12-sysupgrade.itb` | **run#12 瘦镜像**（12,845,326B = 12.25MiB，fip-fit 兼容线内大幅冗余；manifest 148 包 vs run#11 334 包，-56%；sha256 与构建自带校验和对账一致） | `91925355` |
| `run12-initramfs-recovery.itb` | **run#12 瘦 recovery**（10,747,904B；比 run#11 版 23.66MB 小一半多，官方 uboot bootmenu TFTP 引导首选） | `7ca2eee6` |

**run#12 passwall-apk 弹药**（2026-12-05 验收，`download/passwall-run12/`，9 件）：luci-app-passwall
26.11.23-r1 + i18n-zh-cn + sing-box 1.13.21 + v2ray-geoip/geosite + chinadns-ng + dns2socks +
ipt2socks + tcping。依赖闭包已验证：microsocks 官方源在线解析 ✓；lyaml 为死符号（feed 不存在，
defconfig 丢弃 + 依赖被忽略）→ apk 元数据不含它，安装不受影响（仅 Clash-YAML 订阅解析不可用）。
运行时安装：`scp passwall-run12/*.apk root@192.168.3.1:/tmp/ && apk add /tmp/*.apk && apk add /tmp/luci-app-passwall-*.apk`。

TFTP server：`node C:\Users\anyon\AppData\Local\Temp\opencode\tftpd.js`（绑 0.0.0.0:69，root 即 tftp-root；后台命令 2 小时会被强杀，用时现启）。PC 侧 `192.168.1.254` secondary 已补回（ifIndex 18）。

## 八、失败分支

| 现象 | 处置 |
|---|---|
| 串口完全无输出 | 对调 TX/RX → 查 GND/COM/波特率 → 仍无 = BL2 层挂，转 SOP8 编程器路线（§十） |
| 乱码 | 波特率/地线/接线松动 |
| TFTP 超时 | PC 防火墙放行 UDP 69（node.exe）；确认网线在 RAX LAN 口；确认 1.254 在位 |
| `mtd` 命令不存在 | 停手，截图串口输出给指挥端 |
| 写完仍挂 | 串口输出定位新挂点（此时 bl2 仍出厂原样，可无限重来） |

## 九、Phase 2（救回后，按用户既定优先级）

1. run #12 瘦固件构建（<28MB，findings §四/§六 清单）——**✅ 已构建并验收**（2026-12-05，CI run#12：sysupgrade.itb 12.25MiB，门禁 [28/29MB] 零警告；manifest 148 包红线全净；双镜像 + passwall-apk 已入库，见 §七）
2. 瘦镜像刷入（经 run#11 sysupgrade 或 TFTP recovery）
3. **瘦卷到位后**才把 fip 换回 fip-fit 家族（≤28MB 风险规避纪律内）——两种选择：
   a. **bl-mt798x master 自构建对**（tftp-root `mt7981_cmcc_rax3000m-{bl2,fip-fixed-parts}.bin`，2026-12-05 构建哈希见 §七）：U-Boot 2023.07 + mainline FIT（#80）+ webui 全套；大卷能力未实测；bl2+fip **必须成对刷**（NMBM/fixed-parts 配套，仅限自构建 master 这一对）
   b. 现役 fip-fit（`mt7981-…fip-fit.bin`，2025-02-08 构建）+ 官方 ddr4 preloader `50aa4a8c`：保守选项，冷启动 ×3 实证通过
   刷写通道：TTL `mtkupgrade bl2/fip` 或官方链软通道（fw_setenv 注入 + **冷启动验证铁律**）；**不要换 BL2 为 stock 出厂件**
4. webui 刷写通道回归 → 后续迭代零引导风险

### Phase 2 附录：uboot 自构建流水线（2026-12-05 建成）

- workflow：`.github/workflows/uboot.yml`（手动触发，ubuntu-24.04 + gcc-aarch64-linux-gnu）
- **产物 zip 大小假象教训**：artifact zip ≈462KB 是「fip 739K + bl2 233K 压缩合计」，并非产物残缺——run#1/#2 曾因此被误判假成功；判定真伪看 **Build 步骤日志的 `fip size:` 行与 sha256**（本例 fip 756,465B + 门禁 [600KB, 2MB] 通过 + 两次构建哈希确定性一致）
- build.sh 对前置失败 exit 0 静默放行的上游缺陷已用产物校验兜底（workflow f221115）

## 十、SOP8 编程器路线（CH341A SPI 模式：数据层终审与物理恢复）

> 与 TTL 互补不替代：TTL 回答「引导到哪一步挂」（行为层），编程器回答「芯片上到底是什么字节」（数据层）
> 并提供不依赖任何引导链的物理恢复。同一块 CH341A 多功能板通常 UART/SPI 双模式；若板子只有
> UART 排针，需另购带 SPI 座的版本。

### 10.1 硬件现实（SPI-NAND ≠ SPI-NOR，三个坑先认清）

- 芯片 = 128MiB **SPI-NAND**（XTX XT26G01 类，WSON8 封装，以丝印为准）——指令集与
  Winbond W25N01GV 同族（JEDEC SPI-NAND 标准），8 脚引脚布局与 SPI NOR 兼容
  （1=CS / 2=DO / 3=WP / 4=GND / 5=DI / 6=CLK / 7=HOLD / 8=VCC），CH341A SPI 座直插可用
- **上位机软件**：flashrom 主线无 SPI-NAND 支持（别浪费时间）→ 用 **NeoProgrammer**
  （选 W25N01GV 型号即可驱动 XT26G01，先 Read ID 确认识别）；AsProgrammer 部分支持作备选
- **SOP8 测试夹对 WSON8 平贴焊盘夹持不稳**（无鸥翼引脚）：夹子垂直压紧试读 → 不稳焊
  4-6 根细线 → 热风取芯片到转接板（最后手段）
- **在路读取**：整机拔电（非仅关开关）→ SoC 引脚高阻，CH341A 独占总线通常可行；
  **读两遍 sha256 必须一致**才可信（不一致 = 接触/供电问题；CH341A 板载 3.3V LDO 偏弱，
  万用表量 VCC 稳定性，不稳外接 3.3V）
- 写前整片报错 → 用工具「解除块保护」（清 SPI-NAND Block Lock 寄存器）再试
- 排查清单里仅「量 VCC」一步需要万用表；其余（180° 翻转 / 垂直压紧 / 原始 ID 分叉 / 换已知良品 NOR 隔离测试）均徒手可做
- 速度预期（CH341A SPI ≈2MHz）：整片读 ≈1-2h；fip 分区（2MiB）擦写 ≈10 分钟；整片写 ≈2-6h

### 10.2 物理布局与出厂指纹（2024-01 全片备份考古 + OpenWrt main dtso 双重确认，2026-12-05 定案）

分区表权威来源：`openwrt/main target/linux/mediatek/dts/mt7981b-cmcc-rax3000m-nand.dtso`
（fixed-partitions）；边界已用备份签名实证（FIP 魔数 `01 00 64 aa 78 56 34 12` 恰在
0x380000，UBI# EC 头恰在 0x580000）：

| 偏移 | 大小 | 分区 | 出厂态切片指纹（考古实测） |
|---|---|---|---|
| 0x000000 | 1MiB | bl2 | 切片 `b91e55d4…`（前 230,232B = **出厂 stock preloader** `b7e19b2c` ✓——勿与 OpenWrt 官方件 `50aa4a8c` 混淆，两者同长不同内容；尾部另有 ~8KB 出厂数据〔实测 8,018B 非 FF〕，IR 教训#7） |
| 0x100000 | 512KiB | u-boot-env | 出厂无明文 `baudrate=`（空/嵌入式） |
| 0x180000 | 2MiB | **factory（WiFi eeprom + MAC）** | MAC 连续四段 `c8:75:f4:5c:e9:f1..f4` ✓ —— **全片唯一不可再生数据，任何操作不得触碰此区**（全片恢复除外，来源=备份） |
| 0x380000 | 2MiB | fip | 切片 `a75f4bfb…` = **CMCC 出厂 fip**（≠ OpenWrt 官方 `a519e353`） |
| 0x580000 | 114MiB | ubi | run#11 65MB fit 卷（数据层完好） |
| 0x7780000 | 8.5MiB | 尾部保留（MTK BMT 池） | 出厂即有 10,810B 数据（BMT 表） |

- 整片出厂备份：`01_full-flash-backup/mtd0_spi0.0.bin.gz`（gz `e27567f2…`），解压 128MiB
  sha256 = **`710300c83ccde05d6865cdec8454e299ab0e80f198d9c0f5d4ae5db56796b315`**
  （/tmp/mtd0.bin 为解压副本，**易失**——操作日前先 `gunzip -kc … > 工作副本` 并复核哈希）
- 编程器弹药已预生成：tftp-root `programmer-fip-part-2mib-padded.bin`（官方 FIP + 0xFF
  补齐至恰好 2MiB = 2,097,152B，sha256 `5c4aeeaf…`）——免现场拼装，写完读回对它哈希即可

### 10.3 操作阶梯（不要第一步就全片写！）

**Step A：只读对账（零风险，必做）**
整片读两遍（哈希一致才可信）→ 逐区与上表比对。「排除 bl2/fip 故障」的精确语义就是这个矩阵：

| Step A 结果 | 结论 |
|---|---|
| bl2 区 [0,0x100000) 读出 = 备份切片 `b91e55d4…` | bl2 数据层清白（自出厂未变，与 12-05 SSH 回读 `b7e19b2c` 互证） |
| fip 区前 251,452B = fip-fit 文件逐字节（尾部全 FF） | fip 写入完整 → 挂点是 BL2/FIP 配对语义问题（M2.5 preloader 阶段 halt），非数据损坏 |
| fip 区 ≠ fip-fit 文件 | 写入当时损坏 → 数据层实锤，Step B 即修 |
| bl2 / factory 区与备份不符（意外） | 出厂数据损坏，直接跳 Step C |
| fip 区 16 块（2MiB/128KiB）全部可读无坏块 | Step B 原址写安全的物理前提 |

**Step B：只写 fip 分区（手术刀，~10 分钟）——主救援动作**
- 只对物理偏移 [0x380000, 0x580000) 执行：擦除 16 块 → 写
  `programmer-fip-part-2mib-padded.bin` → 读回 sha = `5c4aeeaf…`
- **不碰 bl2 / factory / env**；上电 = `stock BL2 + 官方 FIP + run#11 卷`（12-04~05 验证过的
  组合）→ **run#11 直接复活**，验收同 §六（DHCP 192.168.3.x → SSH）
- 工具不支持「按偏移区域擦写」时 → 退 Step C（有全片备份在手，整片线性写是最笨但最稳路径，
  只是时间成本）
- 写后同样执行 §六 冷启动铁律（拔电重插）

**Step C：全片恢复出厂（Step B 后仍挂才做，~3-6h）**
- 整片擦除 → **线性写** mtd0.bin（含尾部 BMT 池；⚠️ 工具若「跳坏块」写会全盘错位——必须
  线性整片写/不检查坏块标记模式，出厂坏块位置原样写回，OOB 工厂标记芯片自动保留）→
  读回整片 sha = `710300c8…` → 上电
- 恢复后 = **CMCC 出厂系统**（原厂固件，不是 run#11）——出厂 webui/系统全部可用，
  从那里重刷 run#12 走正常路线
- ⚠️ 写回时报某块 program/verify 失败 = 2024-01 后新增坏块 → 停手记录块号，改回 Step B
  或换芯片（热风 + 新 XT26G01，重写全片）
- 全片恢复后**仍挂** → 软件层全排除 = 硬件层故障（DRAM init / 供电 / 芯片老化），下一站
  示波器/换板——这是「排除法」的终点

### 10.4 路线选择决策树

```
CH341A 到货
├─ 找得到 UART 焊盘 → TTL 优先（§二~§六：先诊断挂点，再救）
├─ UART 焊盘找不到/不想焊 → SOP8 编程器 Step A（只读对账，兼诊断价值）
│   ├─ fip 数据损坏 → Step B → run#11 复活 ✓
│   ├─ fip 数据完好（BL2/FIP 配对问题）→ Step B（写官方 FIP 换血）→ run#11 复活 ✓
│   └─ Step B 后仍挂 → TTL 补接（挂点诊断）→ 仍无解 → Step C 全片 → 出厂系统
│       └─ 出厂系统仍挂 → 硬件层，换板/示波器
```

## 十一、救援完成档案（2026-12-07 实战闭环）

### 11.0 最终态（本节为验收基准）

| 分区 | 内容 | 说明 |
|---|---|---|
| bl2 | 官方 ddr4 preloader（run12 版 `50aa4a8c`，经 Flash-NAND 指南流程写入） | **冷启动 ×3 实证通过**（2026-12-07） |
| fip | fip-fit `mt7981-cmcc_rax3000m-nand-fip-fit.bin`（`2821db8d`） | 同 11-29 稳定态 |
| ubi | mzwrt 25.12（`MzWrt-20261128`，OpenWrt 25.12.6 r33311 主线 + Mz 定制，kernel 6.12.112） | **按官方 recovery→sysupgrade 流程正规安装**，卷布局 = kernel/rootfs + overlay |
| factory | 从未触碰 | WiFi eeprom + MAC 完好 |
| 运行态 | LAN 192.168.10.1/24，root 无密码，DHCP 正常 | mzwrt 出厂默认 |

设备复活。CH341A 编程器路线（§十）全程未动用，作为后备预案归档。

### 11.1 实战时间线（有效路径）

> **标准路线速记**：TTL 诊断挂点 → `mtk_uartboot` 注入（工具先起、后上电）→ **RESET 键进 bootmenu** → 菜单重刷 preloader + uboot(fip-fit) + recovery → recovery 系统内刷 sysupgrade → 冷启动 ×3 验收。弹药牌与指纹清单见 `download/tftp-root/README.md`。

1. **TTL 诊断**（§四 M2.5）：preloader 码块（F0/FA/F9/V0/00-02/BP/EC/T0）后 `System halt!`，早于 U-Boot。诊断时段多次冷启动均复现（「确定性」限于此时段；救援期另见一次成功后复挂的间歇记录，11.1.4），LED 不亮。
2. **mtk_uartboot 注入通道建立**（本 runbook 之前没有的武器）：
   - 工具：`emergency\mtk_recovery\mtk_uartboot.exe`（v0.1.1 Windows 版）
   - 命令：`.\mtk_uartboot.exe -s COM4 -p mt7981\mt7981-ddr4-bl2.bin --aarch64 -f <FIP文件>`
   - 顺序铁律：**先起工具再上电**（BROM 握手在上电瞬间）；PuTTY 必须先关（独占 COM4）
   - 成功序列：`hw code: 0x7981` → `EMI: DDR4 / 512MB / mem test passed` → `Received FIP @ 0x40400000`
   - **BROM download mode 无需任何 strap/焊盘**，flash 引导链坏死也能握手（issue #90 同款救援）
3. **RAM uboot 菜单写入**（官方 2025.10 bootmenu，选项 7/8/5 = fip/bl2/ubi 三分区重写；TFTP 文件名 = 固定取货牌，货由 PC 侧 tftp-root 决定）
4. **间歇性 halt 阶段**：全新擦写后曾一次冷启动成功，随后又 T0 → 定性为 stock preloader DDR 训练温度敏感（注入的同源 bl2 冷态 DDR4 训练 + memtest 通过）
5. **决定性发现：按住 RESET 重启 = 硬件级 bootmenu 入口**——不再依赖 bootdelay 倒计时（env 会被另一个 uboot 覆盖，见 11.3），100% 可复现
6. **mzwrt 官方 Flash-NAND 流程**（https://github.com/mzwrt/mzwrt-openwrt/tree/main/Flash-NAND）：
   uboot 刷 preloader + u-boot（`mt7981-cmcc_rax3000m-nand-fip-fit.bin`）+ recovery → recovery 系统内刷 sysupgrade → 正规卷布局 + overlay 建立 → 全功能恢复

### 11.2 根因定案

- **T0 halt 根因**：stock preloader 的 DDR 训练对冷态/温度敏感（12 月室温经典病），非数据层问题——⚠️ 此条属 stock BL2 时代的机制假设，未定案；12-09 统一口径见 incident §三。证据链：注入版 bl2（原记 `bacca82a8`；现存 zip 副本实测 `59fec922…`，或为先后两版 release）冷态 DDR4 训练 + 512MB memtest 通过；同字节冷启动一次过一次不过
- **mzwrt 直刷 sysupgrade 失败（无 config 无网络）的根因**：uboot 菜单直刷 sysupgrade.itb = 整包塞进静态 `fit` 卷，**无 rootfs_data overlay**，首次配置生成无处落盘（hostname `(none)`、无 br-lan、无 DHCP、无 logd）。必须走 recovery→sysupgrade 的官方两段式
- **fip 区单元退化**（12-05 疑似）降级为次嫌：全新擦写后曾冷启动成功，说明字节层可修复。救援期间反复卡住会话的是 T0 halt（DDR 训练敏感，上款）；12-05 变砖的直接挂点则是 M2.5 的 FIP 加载阶段（incident §三 L1）——两类 halt 同属 stock BL2 变量的表现，具体机制候选（配对语义 / bl2 尾部数据缺失 / DDR 冷态敏感）未分离定案

### 11.3 踩坑实录（下次救援直接绕开）

1. **两个 uboot 共用 u-boot-env 分区但格式不同**：fip-fit 的 saveenv 会覆盖官方 uboot 的 bootdelay 等变量 → 依赖 bootdelay 抓菜单不可靠 → **用 RESET 按钮入口**
2. **PC 侧副 IP 不持久**：`netsh add address` 掉了要重加；接口名带后缀（本机 = `以太网 2`/ifIndex 18，用错名字加不上还报权限）；非管理员 shell 加 IP 会失败（UAC 弹窗 + `New-NetIPAddress -InterfaceIndex 18` 是解法）
3. **tftpd 服务器重传节奏 vs 客户端预算**：旧版 4 秒重发 + 忽略回退 ACK，fip-fit 老客户端（重试预算小）一次丢块就死（`-64`）。已补丁：1 秒重发 + 客户端回退即重传（`C:\Users\anyon\AppData\Local\Temp\opencode\tftpd.js`）。大文件传输用官方 uboot 客户端最稳（29.6MB 实测 12.2s）
4. **主线内核（25.12 系）mtd 无 BMT**：mtd 编号反转（mtd1=fip、mtd4=bl2），bl2/factory/fip 有 DT 只读标记，Linux 侧写不进，**写入必须走 uboot 侧**
5. **读回哈希验证会被退化单元骗过，只有冷启动是真理**（12-05 教训，11.2 佐证）
6. **scp 需 `-O`**（dropbear 无 sftp-server）；mzwrt 默认 LAN 192.168.10.1 与救援网段（192.168.1.x/192.168.3.x）不同，跨阶段切 IP

### 11.4 弹药与工具链（救援后归档位置）

- `emergency\mtk_recovery\`：mtk_uartboot.exe + mt7981 四款 bl2（ddr3/ddr4 各 UART 注入版）
- `download\tftp-root\`：全套取货牌 + 官方兜底 `bl2.bin`/`fip.bin`（清单与指纹见 `tftp-root/README.md`）
- `download\24.10\`：MzWrt recovery.itb（23.6MB，RAM 工具车）+ 24.10 全套
- `emergency\tools\uboot-envtools-2025.10-r2.apk`：fw_setenv 备用
- 自构建 bl2/fip 对（`59414d69`/`c30c0494`）已于 2026-12-07 随产物清场删除——现行 bl2（`50aa4a8c`）冷启动 ×3 实证后无留存价值；如需 DDR 修复件，按 §九 uboot 自构建流水线重新生成

### 11.5 遗留验收与后续

- [x] 冷启动 ×3 复验（2026-12-07 通过：三次均正常引导至 webui，**结案**）
- [x] ~~TTL 线留作观察，稳定一周后可拆~~ **已移出待办（2026-12-10）：TTL 日志落盘降级为「将来有机会再测」，不再作为计划动作**——现役引导链 run#19→run#21 已稳定换代运行，且 12-10 断电冷启动验证通过，观察目的已由日常使用覆盖；原始串口日志此前从未留档，将来接串口时如方便可顺手落盘
- [ ] run#13（ddns/upnp 烤入版）构建未触发——Actions 手动 Run workflow，产物经 mzwrt webui/sysupgrade 升级（同为 mediatek/filogic 主线 FIT，兼容互刷）
- [x] 时间线已同步 incident 档案（2026-12-07）
