本 kit 为 OpenWrt v25.12.6 自构建产物，对应 K2P A2（ramips/mt7621，phicomm_k2p），
采用 breed/OpBoot 公版布局（firmware@0x50000）。构建管线：`noisyle/rax3000m-build`（k2p-a2-minimal 分支）。

## 文件清单与用途

| 文件 | 角色 | 用途 |
|---|---|---|
| `openwrt-ramips-mt7621-phicomm_k2p-squashfs-sysupgrade.bin` | 系统卷（squashfs + rootfs_data overlay） | LuCI sysupgrade 或 OpBoot 直刷（0x50000 公版布局） |

## 使用注意

- **布局互斥**：本固件为 0x50000 公版布局，与上游官方 0xa0000 布局不可 sysupgrade 互刷；跨布局须经 OpBoot `upgrade.html` 选布局。
- **刷前备份**：`sysupgrade -b` 配置备份 + firmware 区转储；factory 分区（无线校准 64K）勿动。
- **首启预置**：时区 / apk 源 / LAN 192.168.3.1（2026-12-12 定编，旧 2.254 废止）/ 无线开启（MT7615 整栈，出厂开放网络需自行配置加密）/ NTP 由 `files/etc/uci-defaults/` 自动落地。

## 溯源件

| 文件 | 说明 |
|---|---|
| `manifest` / `sha256sums` / `config.buildinfo` / `feeds.buildinfo` | OpenWrt 构建原生溯源件：`sha256sums` 覆盖 bin/targets 全量，`feeds.buildinfo` 记录实际使用的 feed commit |
| `kit-sha256sums.txt` | 本 kit 文件指纹（GNU sha256sum 格式，kit 目录内 `sha256sum -c` 校验） |

构建参数：OpenWrt v25.12.6 + 仓库根 `.config` + `files/` overlay + 源码树 DTS 覆盖（commit / run 号见标题行）。
