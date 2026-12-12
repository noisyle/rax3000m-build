# RAX3000M · ImmortalWrt 分支设计笔记

状态：**设计阶段（未推送、未触发构建）**。分支 `rax3000m-nand-immortalwrt` 从 `main@756107d` 创建，本地工作树 `/d/demo/rax3000m-iw`。

## 一、决定方案形态的核查结论（2026-12-12）

用户目标：基于 ImmortalWrt 25.12.2 构建 + 引入 RAX3000M 可用的闭源驱动。核查后两者**不能直接拼接**：

| 事实 | 证据 | 后果 |
|---|---|---|
| ImmortalWrt v25.12.2 主树**不含闭源驱动** | `git ls-tree -r HEAD \| grep -iE 'mtwifi\|mt_wifi\|wifi-dats\|dats'` = 0 条；`immortalwrt/packages` 同关键词 = 0 条 | 闭源驱动不在 ImmortalWrt 生态里，无法靠 `feeds install` 拿到 |
| 唯一现成的 6.12 闭源驱动基座是 `shiyu1314/openwrt-source@v25.12.6` | commit `f2a62c9`，`package/mtk/` 457 文件；相对官方 OpenWrt 25.12.6 有 **1343 文件差异**（1002 新增 / 306 修改 / 35 删除） | 这不是"加几个包"，而是**换整个源码树** |
| 闭源驱动依赖内核侧改动 | `target/linux/mediatek/files-6.12/drivers/net/ethernet/mediatek/mtk_hnat/` 整套驱动源码、`patches-6.12/999-dts-*-mtkhnat*`、`mt7915 use logan WED`、48 个 `patches-7673` | 必须与源码树一起切换，不能只搬 `package/mtk/` |
| `mt_wifi` 依赖链 | `DEPENDS:=+wifi-dats +kmod-conninfra +kmod-mediatek_hnat +kmod-warp` | `wifi-dats`、`conninfra` 同样不在 ImmortalWrt 生态 |
| 驱动 tarball 为外部下载 + SHA256 门禁 | `mt79xx_20250408-705eb4.tar.xz` @ `b029d7b4…`，来自 hanwckf/immortalwrt-mt798x 的 `dl` 分支；`conninfra` 另源 `mt79xx_conninfra_20250408-f2fa25.tar.xz` @ `3a82cfa6…` | 构建期下载可行，但依赖 GitHub raw 可用性 |
| `hanwckf/immortalwrt-mt798x` 只有 `openwrt-21.02` 分支，内核 **5.4** | `target/linux/mediatek/Makefile: KERNEL_PATCHVER:=5.4` | 不能作为 25.12 / 6.12 的基座 |
| ImmortalWrt v25.12.2 坐标 | commit `4fc16f2`，内核 6.12，`USE_APK=y`，feeds 指向 `immortalwrt/{packages,luci}` 钉版 | 与 main 的 apk 脚本体系同代，工作流可移植 |

**结论**：「ImmortalWrt 25.12.2」与「闭源驱动」目前没有现成交集。要闭源驱动就必须整体换到 shiyu 的 fork（它本质是官方 OpenWrt 25.12.6 + MediaTek 闭源栈）；要 ImmortalWrt 25.12.2 就只能保留开源 mt76。两条路互斥，需用户拍板（见 §四）。

## 二、三条候选路线

### 路线 A：ImmortalWrt 25.12.2 + 开源 mt76（最快落地）

- 基座切 `immortalwrt/openwrt@v25.12.2`，沿用 main 的 `.config` 与 overlay（apk、BBR、CN、PassWall）。
- 工作流改 Clone 步与 feeds 步：feeds 用 ImmortalWrt 自带钉版；PassWall feed 需确认与 ImmortalWrt 的兼容性（`/etc/apk/repositories.d/distfeeds.list` 路径、签名信任策略）。
- 产物名按 ImmortalWrt 实际输出收敛（需首构建实测：`nand-preloader.bin`、`nand-bl31-uboot.fip`、`emmc-gpt.bin` 等，与 main 的 `nand-ddr4-*` 不同）。
- 不带入 `999-rax3000m-txpower-boost.patch`（mt76 专用且只针对官方树，ImmortalWrt 树行号不同；且其 2.4G 合规已属灰色）。
- **无线信号问题不解决**——这正是用户最初的动机。

### 路线 B：shiyu1314/openwrt-source@v25.12.6 + 闭源 mt_wifi（真正解决信号）

- 基座整体换成 shiyu fork（1343 文件改动一次性到位，闭源栈完整可用）。
- 弱点：不是 ImmortalWrt，与用户字面要求不符；需重新审计该 fork 的 feeds 钉版、PassWall 兼容性、产物名、内核 6.12 具体小版本。
- 优势：闭源驱动、wifi-dats、mtwifi-cfg-ucode、LuCI 配置页、regdb、WED/HNAT 全套现成；这是唯一经过实机验证的 RAX3000M 闭源方案。

### 路线 C：ImmortalWrt 25.12.2 + 手工移植闭源栈（不推荐）

- 把 shiyu 的 `package/mtk/` + `target/linux/mediatek/files-6.12/**` + 48 个 patch + wifi-scripts 改造，逐项 rebase 到 ImmortalWrt 树。
- 风险：1343 文件差异、两边 mac80211/hostapd/feeds 实现不同（ImmortalWrt 的 `package/kernel/mac80211` 与官方不同），冲突面大；首版构建极可能多轮失败。
- 除非用户坚持 ImmortalWrt 品牌且必须闭源驱动，否则不建议。

## 三、工作流纪律移植清单（三路线通用）

从 main 完整保留：

1. `concurrency` 防并发、`run-name` 带分支名、`permissions.contents: write`。
2. Free disk space、apt 三次重试、`python3-setuptools`。
3. 两次 defconfig + 钉线循环；**最后一次写 .config 的必须是钉线循环**（run#16 教训：defconfig 会让符号整行消失）。
4. 肯定式 Verify 门禁：设备符号、`USE_APK`、BBR kmod、新增包 `=y`、`ipt2socks`（select 静默忽略）、体积闸。
5. 逐件 kit 校验、`sha256sums`/`config.buildinfo`/`feeds.buildinfo`、artifact + Release 滚动 tag。
6. 负向门禁：passwall/dae/docker 冲突项。

按路线调整：

- Clone 步 URL/ref（ ImmortalWrt tag 或 shiyu branch）。
- feeds 步（ImmortalWrt 钉版 vs 官方 + shiyu 自带）。
- txpower patch 步（路线 A/C 不套；路线 B 不需要，闭源栈有自己的 RF 调校 `wifi-dats`）。
- kit 收集步的产物名（按实测）。
- Release tag 独立化，避免覆盖 `rax3000m-nand-latest`。

## 四、路线 B 实施规格（默认推进，用户跳过选择）

用户 2026-12-12 跳过三问，按推荐默认选 **路线 B** 深化设计。注意：分支名仍叫 `rax3000m-nand-immortalwrt`（用户指定），但技术基座是 shiyu 的官方 OpenWrt fork，非 ImmortalWrt——**这是命名与事实的偏差，须在 README 与 docs 显式说明，不得含糊**。

### 4.1 源码坐标（全部可钉 commit）

| 项 | 值 |
|---|---|
| 源码仓库 | `https://github.com/shiyu1314/openwrt-source.git` |
| 分支/tag | `v25.12.6`（两者同指 `f2a62c97866fffeabd2a349e7324f8d3e7bb5862`） |
| 内核 | 6.12（closed driver 7673 + `mt7981-fw-20260601`） |
| 参考实现 | `shiyu1314/openwrt-rax3000m@25.12` 的 `.github/workflows/op.yml` + `config/config-common` |

### 4.2 工作流骨架（保留 main 纪律 + shiyu 关键机制）

- Clone：`git clone --depth 1 https://github.com/shiyu1314/openwrt-source.git openwrt && git -C openwrt checkout f2a62c9…`（**钉 commit，不用 `git tag --sort=taggerdate | tail -1` 的浮动逻辑**——main 纪律要求可复现）。
- Feeds：`./scripts/feeds update -a && ./scripts/feeds install -a`；PassWall 用 main 同款钉版 commit 追加（作为阶段 2，首版可先不加）。
- Defconfig：main 的两次 defconfig + 钉线循环必须保留；shiyu 的插件注入方式（`echo CONFIG_PACKAGE_${plugin}=y >> .config`）改为在钉线循环里统一处理，避免 defconfig 回填覆盖。
- 闭源驱动配置：直接复用 shiyu `config/config-common` 的 MTK 段（77 行 `CONFIG_MTK_*`，含 `CONFIG_MTK_MT_WIFI_DRIVER_VERSION_7673=y`、`CONFIG_MTK_MT_WIFI_FIRMWARE_PATH_MT7981="mt7981-fw-20260601"`），不自行拼装。
- Verify 门禁（新增，闭源栈专属）：
  - `CONFIG_PACKAGE_kmod-mt_wifi=y`、`CONFIG_PACKAGE_kmod-warp=y`、`CONFIG_PACKAGE_kmod-conninfra=y`
  - `CONFIG_PACKAGE_wifi-dats=y`、`CONFIG_PACKAGE_mtwifi-cfg-ucode=y`
  - `CONFIG_PACKAGE_kmod-mt7915e` 必须**缺席**（闭源与开源栈互斥）
  - 编译产物含 `mt_wifi.ko`、`mtk_warp.ko`、`conninfra.ko`、`/lib/firmware/MT7981_*`
- kit 收集：**不能沿用 main 的文件名清单**。源码实证差异：
  - main 的 `cmcc_rax3000m`（`common` 模板）→ `openwrt-mediatek-filogic-cmcc_rax3000m-{squashfs-sysupgrade.itb,initramfs-recovery.itb}` + `nand-ddr4-{preloader.bin,bl31-uboot.fip}`；
  - shiyu 的 `cmcc_rax3000m-nand` → `IMAGE/sysupgrade.bin := sysupgrade-tar | append-metadata`（**`sysupgrade.bin`，不是 `.itb`**），`KERNEL_INITRAMFS = fit lzma … with-initrd`（无 `-recovery.itb` 后缀）；`cmcc_rax3000m_common` 仍有 `-recovery.itb` 后缀；
  - shiyu 的 ARTIFACT 命名是 `nor-preloader.bin` / `snand-preloader.bin`（`filogic.mk:281-287`），**无 `nand-ddr4-*` 前缀**；
  - 结论：kit 步必须先跑一次构建、用 `ls bin/targets/mediatek/filogic/` 实录产物清单，再写收集数组；禁止按 main 的文件名硬编码。
- Release：独立 tag `rax3000m-nand-immortalwrt-latest`（默认），不覆盖 `rax3000m-nand-latest`。

### 4.3 首版包集合（默认纯基线）

按推荐走纯基线：不加 PassWall，先验证闭源驱动编译与打包成功、体积达标；PassWall 作为阶段 2 单独 PR。理由：闭源驱动体积未知，叠加 PassWall 会让首次排障复杂化。

### 4.4 风险与回退

- 闭源驱动 tarball 依赖 GitHub raw（`hanwckf/immortalwrt-mt798x` 的 `dl` 分支）可用性，带 SHA256 门禁；若下载失败，workflow 需在 `make download` 步显式报错，不能静默。
- 闭源栈无 main 的路径 B txpower patch（那是 mt76 专用）；信号改善靠 MediaTek 官方驱动 + wifi-dats 调校，不叠加自定义功率 hack。
- 现役 fip-fit / bootloader 不动，U 盘/recovery 阶段验证；eMMC/NAND 写入纪律沿用 main。
- 若闭源栈实机表现不如预期，回退到 main 的开源方案，本分支仅作对照。

## 五、需用户拍板的三点（跳过 = 按 §四默认执行）

1. **路线选择**：已默认 B（shiyu 闭源基座）。
2. **首版包集合**：已默认纯基线。
3. **Release tag**：已默认 `rax3000m-nand-immortalwrt-latest`。

任一默认不符预期，随时推翻——当前尚未改动任何源码/工作流。

## 六、当前状态

- 分支 `rax3000m-nand-immortalwrt` 与工作树 `/d/demo/rax3000m-iw` 已创建，基于 `main@756107d`。
- 仅新增本文档（commit `2d9dc81`）；源码/配置/工作流**未改动**，未推送、未触发构建。
- main / n1 / k2p 三分支未受影响。
