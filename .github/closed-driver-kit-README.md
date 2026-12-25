本 kit 是 RAX3000M NAND 的 MTK 闭源驱动栈产物：源码钉在 `@10a032bd`（shiyu1314/openwrt-source
tag `v25.12.7`），内核 6.12.122；
闭源部分包括无线 `mt_wifi` 7673（固件 `mt7981-fw-20260601`）、HNAT、WARP、conninfra 等。

**本 kit 对应整条 MTK 闭源驱动栈（无线 `mt_wifi` / HNAT / WARP / conninfra），不是某一发行版分支。**
2026-12-25 起该栈在 **main 分支**维护（原 `rax3000m-nand-mtk` 分支已并入 main 并删除）。
基座是官方 OpenWrt `v25.12.7` 加 MTK 闭源驱动补丁（2026-12-25 由 `f2a62c9` / 25.12.6 升到此版：
uhttpd /ubus 未认证 RCE GHSA-788h-w5m4-j5xv 等安全修复随 25.12.7 发布）。

## 文件清单与用途

| 文件 | 角色 | 用途 |
|---|---|---|
| `openwrt-mediatek-filogic-cmcc_rax3000m-initramfs-recovery.itb` | recovery：initramfs 内存运行的完整 LuCI 系统，掉电清空 | 先启动它，再在其中刷 sysupgrade |
| `openwrt-mediatek-filogic-cmcc_rax3000m-squashfs-sysupgrade.itb` | 系统卷 | 在 recovery / webui 内 sysupgrade 写入；直刷无 overlay |
| `manifest` / `sha256sums` / `config.buildinfo` / `feeds.buildinfo` | 溯源件 | 包清单、全量哈希、配置与 feed commit |
| `kit-sha256sums.txt` | 本 kit 文件指纹 | kit 目录内 `sha256sum -c` 校验 |

## 与历史开源线（mt76）kit 的差异

- **不含 preloader / fip。** 闭源码树的 `filogic.mk` 没有 `cmcc_rax3000m` 的
  `nand-ddr4-*` ARTIFACT 定义。引导继续使用现役 ddr4 preloader + fip-fit
  （从本仓库 `uboot.yml` 的 artifact 取用），不要把本 kit 与历史开源线 kit 混刷。
- **闭源驱动栈**：`mt_wifi` / `conninfra` / `warp` / HNAT + `mtwifi-cfg-ucode`；
  镜像中不含 `kmod-mt7915e`，两者互斥。
- **Release tag 独立**：`rax3000m-nand-mtk-latest`，不覆盖历史开源线 tag
  `rax3000m-nand-latest`（后者 r34 的 release 已删除，tag 保留为引入闭源驱动前
  最后一个开源版本的历史里程碑，勿再从该 tag 找现成下载件）。

## 使用注意

- 两段式安装：先启动 recovery，再在其中刷 sysupgrade；webui 直刷 sysupgrade 无 overlay。
- **运行期禁止 `apk add kmod-*`**：官方源 kmod 按内核 6.12.122 编译，本固件内核同为 6.12.122
  但为闭源栈自编译，ABI/配置哈希未必一致，仍不建议混装；需要新功能请重新编译固件。
- 首次启动需确认无线是否被 `mtwifi-cfg-ucode` 自动拉起；overlay 的 `99-custom`
  只把已有 wireless 段的 `disabled` 置 0 并设 `country=CN`，不会替闭源栈新建配置。
- 体积闸沿用原 main 纪律（sysupgrade 29MB 硬上限 / recovery 30MB 硬上限），超线即构建失败。

构建参数：shiyu1314/openwrt-source tag `v25.12.7`（`10a032bd`）+ 仓库根 `.config` + `files/` overlay（run 号见标题行）。
