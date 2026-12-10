# Flash-NAND kit —— 自构建产物包（瘦镜像路线）

对应 [mzwrt Flash-NAND 刷机指南](https://github.com/mzwrt/mzwrt-25-12/tree/main/Flash-NAND)
的「三件套」形态：**preloader + recovery + sysupgrade**，另附 OpenWrt 自产官方链 fip。
构建管线：`noisyle/rax3000m-build`（OpenWrt v25.12.6，瘦镜像路线，参见仓库 `docs/`）。

## 文件清单与用途

| 文件 | 角色 | 刷写入口 |
|---|---|---|
| `openwrt-mediatek-filogic-cmcc_rax3000m-nand-ddr4-preloader.bin` | BL2 / preloader（本机 = DDR4 / 512MB） | Flash-NAND 第①步（web uboot `bl2.html`）；官方链 uboot 菜单 bl2 项 |
| `openwrt-mediatek-filogic-cmcc_rax3000m-initramfs-recovery.itb` | recovery：initramfs 内存运行的完整 LuCI 系统（含全部功能），rootfs 在 RAM、掉电清空、配置不落盘 | 正常刷机：现役 fip-fit 的 **uboot webui**（`uboot.html` 上传）；救援：fip-fit 菜单 6「Load image」/ 官方链 TFTP recovery |
| `openwrt-mediatek-filogic-cmcc_rax3000m-squashfs-sysupgrade.itb` | 系统卷（瘦镜像，run#19 实测 12.5 MiB） | Flash-NAND 第④步（**必须在 recovery/webui 内 sysupgrade**，直刷无 overlay）；uboot 菜单 ubi 写入项 |
| `openwrt-mediatek-filogic-cmcc_rax3000m-nand-ddr4-bl31-uboot.fip` | OpenWrt 官方链 fip（NMBM/BMT 语义） | ⚠️ **非现役 fip**——现役 fip = fip-fit（`2821db8d`，drive.wrt.moe 1715173329 改版，非 `uboot.yml` 自构建的 upstream 原版）。本件仅作官方链弹药归档 |

> 刷写入口口径：正常刷机全程走 fip-fit 的 webui（`bl2.html` / `uboot.html`，RESET 键进 `192.168.1.1`），
> **不需要** TTL/SSH/TFTP 菜单；现役改版 fip-fit 支持 DHCP 自动下发，PC 无需静态 IP 即可进 webui
> （上游原版 bl-mt798x 无 DHCP、需静态 `192.168.1.100`，`uboot.yml` 自构建产物属后者）。
> 菜单 6「Load image」是 TFTP 救援口径，非正常刷机路径。
> recovery 后台 IP 双口径：mzwrt recovery = `192.168.10.1`；run#19 自构建 recovery 受
> `files/etc/uci-defaults/99-rax3000m-custom` overlay 影响为 `192.168.3.1`（以实机为准）。

⚠️ **preloader DDR 变体铁律**：本机 NAND 版 = **DDR4**。kit 只装 ddr4 两件；
ddr3 / emmc 变体留在构建 `bin/targets/` 里（未随 kit 发布）。刷错 DDR 变体不启动。

## BL2 × FIP 配对（实证矩阵）

kit 的官方 ddr4 preloader（`50aa4a8c`）是唯一被两颗 FIP 分别实证的 BL2：

| BL2 | 官方 FIP `a519e353`（本 kit） | fip-fit `2821db8d`（现役） |
|---|---|---|
| 官方 ddr4 `50aa4a8c` | ✅ T0 稳定态：run#11 实跑，DDR4 512MB 物理验证 | ✅ 现役：12-07 冷启动 ×3，连续运行 |
| 自构建 master `59414d69` | 未实测（无必要） | ❌ `System halt!`（M2.5：preloader 码块后 halt 于 BL2 加载 fip 阶段，早于 U-Boot） |

- 判据是**分区布局语义**（NMBM/BMT 尾部表），不是项目血统——跨来源组合照样成立。
- 自构建 master bl2 只配自家 `fip-fixed-parts`（`c30c0494`，fixed-parts 配套）；该对 12-07 已清场删除。
- ⚠️ `59414d69` + fip-fit 的 halt 实测**未留逐字串口记录**（12-07 会话内完成、产物随即清场）；如需复测，按 `uboot.yml` 流水线重新生成后验证。
- 实操：**两颗 FIP 都留在 `50aa4a8c`，不要换 BL2**。切官方 FIP 只换 FIP 本身，但会失去 webui；
  绝不可用 `59414d69` 配现役 fip-fit（M2.5 实测 halt）。证据原文见
  `docs/incident-20261205-fipfit-brick.md` §结案 与 `docs/ch341a-ttl-rescue-runbook-20261205.md` §四 M2.5 / §十一。

## 安装路径铁律（两段式）

uboot 菜单直刷 sysupgrade = 无 rootfs_data overlay（无配置无网络，2026-12-05 救援实证）。
正规安装永远是：**recovery 先行 → recovery / webui 里刷 sysupgrade**。

完整救援/刷写路线与弹药指纹清单见：

- `download/tftp-root/README.md`（tftp-root 弹药库，取货牌 + 指纹）
- `build/docs/ch341a-ttl-rescue-runbook-20261205.md` §十一（标准修复路线）
- `build/docs/rax3000m-flash-and-upgrade.md`（刷机、升级与回滚纪律）

## TFTP 取货牌对照（tftp-root 弹药库）

文件名只对 TFTP 消费方（uboot 菜单 / fip-fit）有意义；网页刷写（`bl2.html` 等）
上传不挑名字。kit 文件对号入座方式：

| kit 文件 | tftp-root 取货牌 | 操作 |
|---|---|---|
| `…-initramfs-recovery.itb` | 同名 | 直接覆盖替换 |
| `…-squashfs-sysupgrade.itb` | 按消费方实际提示名复制 | 覆盖前先核对现牌用途 |
| `…-nand-ddr4-preloader.bin` | `…-nand-preloader.bin`（菜单 bl2 项） | 复制改名（DDR4 内容本就正确） |
| `…-nand-ddr4-bl31-uboot.fip` | `…-nand-bl31-uboot.fip`（菜单 fip 项） | ⚠️ 该牌现役内容 = **fip-fit**，默认不要动；要换官方链 fip 时想清楚再覆盖 |

## 瘦镜像说明

sysupgrade 只含官方默认包集 + LuCI + ddns/upnp（预算 ≈20MB，≤28MB 为体积级联观测下的风险规避纪律，非精确技术边界）。
**PassWall 供给分层（2026-12-10 定案，反转自 12-08「只烤三件」）**：烤入
chinadns-ng / dns2socks / tcping（`passwall_packages` 钉版 `1ad2270`，~286KB）+
**luci-app-passwall / luci-i18n-passwall-zh-cn**（`passwall_luci` 钉版
`26.12.1-1` = `7b42a315`，与 12-09 实机运行时装机同版）。烤入 app 的动机 =
页面可装性实测：LuCI 软件页对第三方签名 apk 拒装（`UNTRUSTED signature`，
`package-manager.js` 无 `--allow-untrusted` 开关），app 是重刷恢复路径上唯一
无法页面化的步骤。INCLUDE_ 组件全钉 off（aarch64 上 SingBox/Xray 等 default y
会 select 官方核心包拖 kmod-inet-diag 死路）；连带 ip-tiny→ip-full 反转（app
`LUCI_DEPENDS` 含 `+ip-full`）。**unzip 亦烤入**（官方 feed 6.0-r9 ~170KB）：
App Update 页解 xray zip 的唯一工具（api.lua 写死 `command -v unzip` 无
fallback，busybox 无此 applet）。**重刷后页面恢复路径（2026-12-10 晚定稿，
核心改 xray）**：geo 数据走 LuCI 软件页（官方源官方签名，`v2ray-geoip`/
`v2ray-geosite` 直接装）→ **xray 走 PassWall「App Update」页在线拉取**
（26.11.9 实机全页面验证；sing-box App Update 为结构性死路——87MB 二进制 >
overlay df 上限 ~80M 的裸 df pre-check 永不通过，机制见 proxy-integration
§七勘误）→ 订阅/节点 PassWall 页导入（vless 订阅默认链 xray 优先，重拉订阅
节点自动 type=Xray）。dnsmasq-full 与 kmod-nft-tproxy/-socket/-nat/kmod-tun
仍烤入底座；USB 存储组（kmod-usb-storage/-uas + fs ext4/vfat/exfat/ntfs3 +
block-mount）2026-12-10 起烤入（kmod 运行时渠道不可得：官方 feed 无 kmod 供体
且 ABI 失配；12-10 实机插盘全链路验证 + 整盘 ext4 格式化/挂载/读写压测 PASS）。
完整配方与装机坑实录见仓库 `docs/rax3000m-proxy-integration.md` §七（2026-12-09
七项实机复核全通过；12-09 晚透明代理经上游纯净对照实锤）；历史 `=m` 清单与
feed 钉版记录见 git 历史（119c9a8）。

## 溯源

- `manifest` / `sha256sums` / `config.buildinfo` / `feeds.buildinfo`：OpenWrt 构建原生溯源件
  （`sha256sums` 覆盖 bin/targets 全量；`feeds.buildinfo` 记录实际使用的 feed commit）
- `kit-sha256sums.txt`：本 kit 文件指纹（GNU sha256sum 格式，在 kit 目录内 `sha256sum -c` 验证）
- 构建参数：OpenWrt v25.12.6 + 仓库根 `.config` + `files/` overlay（commit / run 号见 README 首行）
