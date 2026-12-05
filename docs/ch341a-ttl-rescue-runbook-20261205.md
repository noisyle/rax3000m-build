# CH341A TTL 救砖 Runbook（2026-12-05）

> 配套文档：`run11-flash-findings-20261205.md` §八（挂死实录与根因）。
> 状态：设备挂死（fip-fit + stock BL2 + 65MB run#11 卷），本文为 TTL 救援执行手册。

## 一、目标与安全逻辑

**NAND 现状**（12-05 实测回读哈希）：

| 分区 | 在役内容 | 哈希 | 判定 |
|---|---|---|---|
| bl2 | 出厂 stock preloader | `b7e19b2c…` | ✓ 完好，**不碰** |
| fip | fip-fit（bl-mt798x 2023-09） | `2821db8d…` | ✗ 挂死元凶，**要换** |
| ubi | run#11 sysupgrade（65MB fit 卷） | — | ✓ 数据层完好 |

**救援动作 = 仅重写 fip 分区为官方 OpenWrt FIP（`a519e353…`）**。

- 目标链 `stock BL2 + 官方 FIP` = 12-04～12-05 实测成功引导 65MB run#11 的已验证组合
- 官方链 `ubi read` 读整卷无大卷 bug，run#11 可直接复活
- **安全性论证**：bl2 从不被触碰（出厂原样）→ 无论 fip 写成什么，串口会话都可重进重来；TTL 可用后 fip 分区成为「可无限次重写」的资源，**不存在砖死风险**
- uboot CLI 写 fip 走 mtd 分区层（含 BMT 坏块管理），完全绕开挂死的「读 65MB fit 卷」路径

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

## 三、驱动与终端

1. 装 **CH341SER** 驱动（WCH 官网）→ 设备管理器出现 `USB-SERIAL CH340 (COMx)`，记下 COM 号
2. **PuTTY** 设置：Connection type=Serial；Serial line=`COMx`；Speed=`115200`；Data bits 8 / Stop 1 / Parity None；**Flow control = None（关键，XON/XOFF 或 RTS/CTS 都会卡死输出）**
3. 顺序：插 CH341A → 开 PuTTY 连上 → **再给 RAX 上电**（否则错过启动输出）

## 四、上电观察里程碑

| 里程碑 | 串口现象 | 判定 |
|---|---|---|
| M1 | 出现输出（哪怕是乱码或 `F0: xxxx` 类代码） | 接线通 ✓ |
| M2 | preloader/DRAM 训练输出（`F0:/F1:/K0:` 之类代码行） | BL2 活 ✓（出厂件正常） |
| M3 | `U-Boot 2022.10 ...` banner | fip-fit 活 ✓ |
| M4 | `Hit any key to stop autoboot: 3` / bootmenu 倒计时 | **按住 Enter 狂敲** → 进 CLI 或 bootmenu |
| M5 | 倒计时错过 → autoboot 继续 → **中途永久静默**（读 65MB fit 卷挂死） | 挂点实锤 |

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
| `mt7981_cmcc_rax3000m-fip-fixed-parts.bin` | **bl-mt798x master 自构建 fip**（756,465B，U-Boot 2023.07 + mainline FIT + webui；与上者成对，NMBM 同血统配对） | `c30c0494` |

TFTP server：`node C:\Users\anyon\AppData\Local\Temp\opencode\tftpd.js`（绑 0.0.0.0:69，root 即 tftp-root；后台命令 2 小时会被强杀，用时现启）。PC 侧 `192.168.1.254` secondary 已补回（ifIndex 18）。

## 八、失败分支

| 现象 | 处置 |
|---|---|
| 串口完全无输出 | 对调 TX/RX → 查 GND/COM/波特率 → 仍无 = BL2 层挂，转 SOP8 |
| 乱码 | 波特率/地线/接线松动 |
| TFTP 超时 | PC 防火墙放行 UDP 69（node.exe）；确认网线在 RAX LAN 口；确认 1.254 在位 |
| `mtd` 命令不存在 | 停手，截图串口输出给指挥端 |
| 写完仍挂 | 串口输出定位新挂点（此时 bl2 仍出厂原样，可无限重来） |

## 九、Phase 2（救回后，按用户既定优先级）

1. run #12 瘦固件构建（<28MB，findings §四/§六 清单）——**CI 已就绪**（build.yml 瘦镜像路线 + passwall artifact + 体积门禁）
2. 瘦镜像刷入（经 run#11 sysupgrade 或 TFTP recovery）
3. **瘦卷到位后**才把 fip 换回 fip-fit 家族（≤28MB 卷读取已实证安全）——两种选择：
   a. **bl-mt798x master 自构建对**（tftp-root `mt7981_cmcc_rax3000m-{bl2,fip-fixed-parts}.bin`，2026-12-05 构建哈希见 §七）：U-Boot 2023.07 + mainline FIT（#80）+ webui 全套 + **大卷挂死疑似已修**（离线证据：FIT 命令集齐全；实测定论需 TTL/刷写后观察）；bl2+fip **必须成对刷**（NMBM 同血统）
   b. 旧 fip-fit（`mt7981-…fip-fit.bin`）：保守选项，无修复
   刷写通道：TTL `mtkupgrade bl2/fip` 或官方链软通道（fw_setenv 注入 + **冷启动验证铁律**）
4. webui 刷写通道回归 → 后续迭代零引导风险

### Phase 2 附录：uboot 自构建流水线（2026-12-05 建成）

- workflow：`.github/workflows/uboot.yml`（手动触发，ubuntu-24.04 + gcc-aarch64-linux-gnu）
- **产物 zip 大小假象教训**：artifact zip ≈462KB 是「fip 739K + bl2 233K 压缩合计」，并非产物残缺——run#1/#2 曾因此被误判假成功；判定真伪看 **Build 步骤日志的 `fip size:` 行与 sha256**（本例 fip 756,465B + 门禁 [600KB, 2MB] 通过 + 两次构建哈希确定性一致）
- build.sh 对前置失败 exit 0 静默放行的上游缺陷已用产物校验兜底（workflow f221115）
