# Flash-NAND kit —— 自构建产物包（瘦镜像路线）

对应 [mzwrt Flash-NAND 刷机指南](https://github.com/mzwrt/mzwrt-25-12/tree/main/Flash-NAND)
的「三件套」形态：**preloader + recovery + sysupgrade**，另附 OpenWrt 自产官方链 fip。
构建管线：`noisyle/rax3000m-build`（OpenWrt v25.12.6，瘦镜像路线，参见仓库 `docs/`）。

## 文件清单与用途

| 文件 | 角色 | 刷写入口 |
|---|---|---|
| `openwrt-mediatek-filogic-cmcc_rax3000m-nand-ddr4-preloader.bin` | BL2 / preloader（本机 = DDR4 / 512MB） | Flash-NAND 第①步（web uboot `bl2.html`）；官方链 uboot 菜单 bl2 项 |
| `openwrt-mediatek-filogic-cmcc_rax3000m-initramfs-recovery.itb` | recovery（RAM 工具车，不落盘） | Flash-NAND 第③步；fip-fit 菜单 6「Load image」；官方链 TFTP recovery |
| `openwrt-mediatek-filogic-cmcc_rax3000m-squashfs-sysupgrade.itb` | 系统卷（瘦镜像，预算 ≈20MB） | Flash-NAND 第④步（recovery/webui 内 sysupgrade）；uboot 菜单 ubi 写入项 |
| `openwrt-mediatek-filogic-cmcc_rax3000m-nand-ddr4-bl31-uboot.fip` | OpenWrt 官方链 fip（BMT 坏块管理） | ⚠️ **非现役 fip**——现役 fip = fip-fit（`2821db8d`，`uboot.yml` 产物）。本件仅作官方链弹药归档 |

⚠️ **preloader DDR 变体铁律**：本机 NAND 版 = **DDR4**。kit 只装 ddr4 两件；
ddr3 / emmc 变体留在构建 `bin/targets/` 里（未随 kit 发布）。刷错 DDR 变体不启动。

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

sysupgrade 只含官方默认包集 + LuCI + ddns/upnp（预算 ≈20MB，fip-fit 大卷安全线 ≤28MB）。
PassWall 全家为 `=m`：编好 `.apk` 随 **`passwall-apk` artifact** 发布，**运行时**安装：

```sh
scp -O passwall-apk/*.apk root@<LAN>:/tmp/
apk add /tmp/chinadns-ng-*.apk /tmp/dns2socks-*.apk /tmp/sing-box-*.apk /tmp/v2ray-geo*.apk
apk add /tmp/luci-app-passwall-*.apk
```

geo 离线首装件（v2ray-geoip/geosite）也在 passwall-apk 里；在线更新源已由 rc.local
幂等预置为 jsdelivr CDN。核心 sing-box 亦可直接官方源 `apk add sing-box`（清华可达）。

## 溯源

- `manifest` / `sha256sums` / `config.buildinfo` / `feeds.buildinfo`：OpenWrt 构建原生溯源件
  （`sha256sums` 覆盖 bin/targets 全量；`feeds.buildinfo` 记录钉死的 passwall feed commit）
- `kit-sha256sums.txt`：本 kit 文件指纹（GNU sha256sum 格式，在 kit 目录内 `sha256sum -c` 验证）
- 构建参数：OpenWrt v25.12.6 + 仓库根 `.config` + `files/` overlay（commit / run 号见 README 首行）
