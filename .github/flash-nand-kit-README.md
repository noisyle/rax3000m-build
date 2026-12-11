本 kit 为 OpenWrt v25.12.6 自构建产物，采用 mzwrt Flash-NAND「三件套」形态：
**preloader + recovery + sysupgrade**，另附 OpenWrt 官方链 fip 一件。
构建管线：`noisyle/rax3000m-build`。

## 文件清单与用途

| 文件 | 角色 | 用途 |
|---|---|---|
| `openwrt-mediatek-filogic-cmcc_rax3000m-nand-ddr4-preloader.bin` | BL2 / preloader（DDR4） | NAND 启动链刷入项（web uboot `bl2.html`） |
| `openwrt-mediatek-filogic-cmcc_rax3000m-initramfs-recovery.itb` | recovery：initramfs 内存运行的完整 LuCI 系统，掉电清空、配置不落盘 | 先启动它，再在其中刷 sysupgrade（webui `uboot.html` 上传） |
| `openwrt-mediatek-filogic-cmcc_rax3000m-squashfs-sysupgrade.itb` | 系统卷（瘦镜像） | 在 recovery / webui 内 sysupgrade 写入；直刷无 overlay |
| `openwrt-mediatek-filogic-cmcc_rax3000m-nand-ddr4-bl31-uboot.fip` | OpenWrt 官方链 fip（NMBM/BMT 语义） | 仅作官方链归档；⚠️ 非现役 fip-fit，勿用它替换现役 fip |

## 使用注意

- **DDR4 变体**：kit 只含 ddr4 两件；刷错 DDR 变体不启动。
- **两段式安装**：须先启动 recovery，再在其中刷 sysupgrade；uboot 菜单直刷 sysupgrade 无 rootfs_data overlay（无配置、无网络）。
- **FIP 口径**：kit 的 fip 属 OpenWrt 官方链，现役机用的是 fip-fit（带 webui）；两者不要互换。

## 溯源件

| 文件 | 说明 |
|---|---|
| `manifest` / `sha256sums` / `config.buildinfo` / `feeds.buildinfo` | OpenWrt 构建原生溯源件：`sha256sums` 覆盖 bin/targets 全量，`feeds.buildinfo` 记录实际使用的 feed commit |
| `kit-sha256sums.txt` | 本 kit 文件指纹（GNU sha256sum 格式，kit 目录内 `sha256sum -c` 校验） |

构建参数：OpenWrt v25.12.6 + 仓库根 `.config` + `files/` overlay（commit / run 号见标题行）。
