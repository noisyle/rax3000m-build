# RAX3000M · MTK 闭源驱动栈分支设计笔记

状态：**实施完成、已推送，未触发构建**。分支 `rax3000m-nand-mtk` 从 `main@756107d` 创建（2026-12-12 由 `rax3000m-nand-immortalwrt` 改名），本地工作树 `/d/demo/rax3000m-iw`。分支名 `mtk` 指整条 MTK 闭源驱动栈（无线、HNAT、WARP、conninfra 等），不是某个发行版分支。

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

用户 2026-12-12 跳过三问，按推荐默认选 **路线 B** 深化设计。分支名最终定为 `rax3000m-nand-mtk`（用户指定，替代初稿的 `rax3000m-nand-immortalwrt`）：`mtk` 表示整条 MTK 闭源驱动栈，而非发行版。技术基座是官方 OpenWrt fork，须在 README 与 docs 中如实写明。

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
- Release：独立 tag `rax3000m-nand-mtk-latest`（默认），不覆盖 `rax3000m-nand-latest`。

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
3. **Release tag**：已默认 `rax3000m-nand-mtk-latest`。

任一默认不符预期，随时推翻——当前尚未改动任何源码/工作流。

## 六、当前状态

- 分支 `rax3000m-nand-mtk` 与工作树 `/d/demo/rax3000m-iw` 已创建，基于 `main@756107d`。
- 仅新增本文档（commit `2d9dc81`）；源码/配置/工作流**未改动**，未推送、未触发构建。
- main / n1 / k2p 三分支未受影响。

## 七、方案核实（2026-12-12 21:17，逐项实测；本节结论优先于上文）

背景：main 的基线（官方 v25.12.6 = commit `64900e7`）与 shiyu fork 的基线相同，因此提出「不换底座，把闭源驱动改动套到 main 上」。逐项核实如下。

### 7.1 成立的结论

| 断言 | 证据 |
|---|---|
| 两边基线同一 commit | shiyu 相对 `64900e75…` 做 diff；main 的 Clone 步取 `v25.12.6`，解引用后同为 `64900e7` |
| 全量 diff 可干净套用 | `git diff --binary` 生成 31MB patch，在 `64900e7` 上 `git apply --check --binary` 通过 |
| 驱动包可下载且哈希一致 | `mt79xx_20250408-705eb4.tar.xz`（18.15MB）HTTP 200，sha256 = `b029d7b4…`；`mt79xx_conninfra_20250408-f2fa25.tar.xz` HTTP 200，sha256 = `3a82cfa6…` |
| shiyu 不改动 mt76 包 | `package/kernel/mt76` 差异为 0 文件，与 main 的 txpower 补丁步骤不冲突 |
| 沿用 `cmcc_rax3000m` 时产物名不变 | shiyu 仍保留 `Device/cmcc_rax3000m`（`DEVICE_DTS := mt7981b-cmcc-rax3000m`，走 common 模板：`sysupgrade.itb` + `-recovery.itb`）。§4.2 所述 `sysupgrade.bin` 是 `-nand` 独立变体的情况，不适用于本设备 |

### 7.2 被推翻的结论

**「只搬子集，改动量比换 fork 小得多」不成立。** 闭源驱动与内核侧改动深度耦合：

- `target/linux/mediatek/patches-6.12/` 新增 408 个补丁，其中 406 个是 `999-*`（重写 `mtk_eth_soc`、WED、PPE、HNAT、隧道卸载、DSA、PHY 等）。shiyu 自带的 152 个官方 mediatek 补丁与上游逐个哈希一致，**没有一个被 shiyu 修改**（见 §7.6，修正本条旧说法）。
- `target/linux/generic/` 下另有 27 个 shiyu 独有的补丁（backport 24 个、hack 3 个），纯新增；官方的 hack/pending/backport 补丁同样与上游逐个一致。内核版本由 6.12.112 升到 6.12.121 是**上游自己的升级**，不是 shiyu 改的（见 §7.6）。
- 新增 `files-6.12/drivers/net/ethernet/mediatek/mtk_hnat/` 等源码，并修改 `filogic/{target.mk,config-6.12,platform.sh}`、`02_network`、`04_set_netdev_label`。
- `package/mtk/` 之外另有改动：iwinfo 换成 mtk 版并新增 `iwinfo-ucode`，wifi-scripts、netifd、firewall4、nftables 均有改动。

shiyu 只验证过全集，没有任何「最小子集」经过验证。因此可行方式只有**全量**：要么直接以 shiyu 源码树为源码（钉 commit `f2a62c9`），要么在 CI 中把全量 patch 套到官方源码上。两者产物等价，前者少一步 31MB patch 的维护，更稳妥。

### 7.3 全量引入会连带改变的行为（与 main 现状冲突）

| 项 | main 现状 | shiyu 树 | 影响 |
|---|---|---|---|
| 内核 | 6.12.112 | 6.12.121 | 运行期禁止 `apk add kmod-*` 的约束同样适用（官方源 kmod 按 .112 编译） |
| 默认加密库 | `wpad-basic-mbedtls`、`libustream-mbedtls` | `wpad-openssl`、`libustream-openssl` | TLS 栈变化，需确认 PassWall 等依赖包是否受影响 |
| `DEFAULT_PACKAGES` | 含 `kmod-crypto-hw-safexcel` | 去掉该项，新增 `mtk-smp l1util hnat-detect` | — |
| 包转发 | netifd `packet_steering` | 该 init 脚本被删除 | 转发改走 HNAT/硬件路径 |
| 防火墙 | 标准 fw4 / nftables | 追加 fullcone 补丁 | 防火墙行为变化，补丁中有 `nft_flow_offload` 支持项，但与 fw4 的实际兼容性未验证 |
| 无线默认值 | 出厂关闭，由 overlay 开启并设 CN | 默认开启、`country=CN`、SSID 为 `ImmortalWrt` | 需在 overlay 中显式覆盖 SSID |
| 驱动互斥 | — | `mt_wifi` 与 `kmod-mt7915e` **无互斥声明** | 官方设备定义会自动带入 mt76 三件套，必须在 `.config` 显式排除并加门禁 |

### 7.4 未能核实的事项

- **未编译、未实机运行**：本地为 Windows 且缺少 xz，无法列出驱动包内容；所有结论限于静态核对。
- **许可未核实**：驱动 tarball 的授权条款无法从包内确认。闭源 blob 随固件公开发布到 Release 前需要确认再分发许可。
- `warp` 包的下载地址与哈希取自 Makefile，未实际下载校验。

### 7.5 结论

在 main 基础上引入闭源驱动是可行的，但形态是「**沿用 main 的构建流程与产物纪律，源码树整体换成 MTK 闭源基座@f2a62c9**」，并逐项处理 §7.3 的行为差异；「只取闭源驱动子集」不可行。

### 7.6 内核 6.12.121 与 400 个 `999-*` 补丁的来源（2026-12-12 21:25 实测）

- **没有 v25.12.7。** 上游 `openwrt/openwrt` 的 `v25.12.*` tag 到 `v25.12.6` 为止。
- **6.12.121 来自上游 `openwrt-25.12` 分支的未发布提交**：`a77c3888`（2026-12-07，kernel: bump 6.12 to 6.12.121）。shiyu 的 `target/linux/generic/kernel-6.12` 与上游分支 HEAD（`ebdd3223`）逐字相同，版本号与哈希一致。
- **shiyu 的快照等于「上游 `openwrt-25.12` 分支 HEAD + 自己的补丁」**。官方内核补丁对照上游分支 HEAD 的结果：

| 目录 | shiyu | 上游分支 | 同名同内容 | 仅 shiyu | 说明 |
|---|---|---|---|---|---|
| `mediatek/patches-6.12` | 560 | 152 | 152 | 408 | 406 个 `999-*`，另有 `437`、`613` 两个 |
| `generic/hack-6.12` | 60 | 57 | 57 | 3 | `299`、`312`、`990` |
| `generic/pending-6.12` | 152 | 152 | 152 | 0 | — |
| `generic/backport-6.12` | 294 | 270 | 270 | 24 | `743-0x` mt7530、`91x`/`92x`/`93x` testmgr 与 safexcel、`990` sign-file |

- 相对 main 的基线 v25.12.6（`64900e7`，内核 .112）少掉的 13 个官方补丁（backport 11 个、pending 1 个、mediatek 1 个）是**上游在 .112 → .121 期间自己删除的**，shiyu 原样跟随。
- **406 个 `999-*` 与 27 个 generic 补丁不是 OpenWrt 的**，在 upstream 与 immortalwrt 的历史中都不存在，是 shiyu 为 mtk 闭源驱动加入的内核侧改动（EIP197 加速、mt753x/AN8855 DSA、clk critical、wifi utility rbus 等）。
- 影响：若钉 shiyu `f2a62c9`，等于同时接受上游一段**未随 release 发布的内核**（.121），不是 v25.12.6，也没有对应的 v25.12.7 版本号可引用。

### 7.7 shiyu 新增代码的恶意代码排查（2026-12-12 21:34，模式级初筛）

范围：`64900e7..f2a62c9` 全量 1343 个文件。方法：按目录归类、拆出非补丁改动（4.5MB）与内核补丁（4.9MB），对新增行做可疑模式匹配，逐个查看会进入固件的脚本和全局配置。**这是模式级初筛，不是逐行审计。**

| 检查项 | 结果 |
|---|---|
| `.github/` | 21 个文件全部是删除，没有新增工作流；我们的构建不使用他的 CI |
| 全局配置 | `base-files` 只改了日志大小（128→512）；`include/target.mk` 把 `libustream-mbedtls` 换成 `libustream-openssl`；feeds 四个源 commit 不变，只是换成 GitHub 镜像地址 |
| 工具链 | `toolchain/gcc/Config.version` 注释掉 `imply KERNEL_WERROR`（内核告警不再当错误，属质量项，非安全项） |
| 运行期脚本 | 抽查 11 个 init/hotplug/uci-defaults/sh 脚本：无外联下载、无 base64/远程执行、无写 `authorized_keys`/`passwd`/crontab |
| 下载地址 | 新增 4 个 tarball 与 1 个 git 源，均钉了 commit 或 sha256：`mt79xx_20250408-705eb4`、`mt79xx_conninfra_20250408`、`warp_20250408`、`mt79xx_20231229`（hanwckf / immortalwrt-mt798x 的 `dl` 目录）和 `chasey-dev/l1parser` |
| 仓库内二进制 | 71 个 `.bin` 共 59.5MB：MT7981/MT7986 无线固件多版本 + 2 个 Airoha AN8811HB PHY 固件（后者在上游 25.12 分支同路径下不存在） |
| 默认包 | `filogic` 的 `DEFAULT_PACKAGES` 追加 `mtk-smp l1util hnat-detect`；他的 `defconfig/` 含 ssr-plus、passwall 等代理包（我们不沿用他的 defconfig） |

发现的风险点（非恶意，但需处置）：

- **`autocore-arm` 含一个改 root 口令的 rpcd 方法**（`luci` 脚本 `setPassword`，经 `shellquote` 后调 `busybox passwd`）。该包来自 ImmortalWrt 上游，不在默认包内，纯基线不选即不进固件。
- **闭源部分无法审计**：`mt79xx*.tar.xz` 与仓库内 69 个无线固件 blob 只能做完整性校验，不能读源码。这是选闭源路线的固有代价，信任对象是 MediaTek / hanwckf，shiyu 只是转存。

未覆盖：`package/mtk` 下约 180 个 `.c/.h` 与 406 个 `999-*` 补丁的逐行阅读；二进制 blob 与 hanwckf 原始发布件的哈希比对。

## 八、实施记录（2026-12-12 21:45，分支 rax3000m-nand-mtk）

按 §四/§七 定案开始实施，改动范围仅限本分支：

| 文件 | 变更 |
|---|---|
| `.github/workflows/build.yml` | 整体改写为闭源码分支专用流水线：源码按 `f2a62c9` 钉死（SHA 拉取 + 断言，tag 仅作回退）；新增源码/驱动锚点门禁；不接 passwall feed；两遍 defconfig + 钉线改为关 `kmod-mt7915e`/`mt76`/`autocore-arm`；Verify 门禁换成闭源驱动包集合；下载后逐件验 3 个驱动 tarball 的 sha256；kit 只收 2 件固件 + 4 件溯源；独立 Release tag `rax3000m-nand-mtk-latest` |
| `.config` | 以 shiyu CI 验证过的 `config/config-apk` 为底，改为 `cmcc_rax3000m` 设备、补显式 target/apk 符号、剔除 `my-default-settings` 与 `autocore-arm`、钉 off 开源 mt76、补 `kmod-tcp-bbr`；**保留 shiyu 的 openssl/devcrypto 选择**，不套 main 的 /dev/crypto 黑名单 |
| `.github/closed-driver-kit-README.md` | 新增本分支 kit 模板：说明基座非 ImmortalWrt、kit 不含 preloader/fip（沿用现役引导）、闭源/开源栈互斥、独立 release tag、运行期禁装 kmod |

关键源码实证（修正 §4.2 的待验证项）：shiyu `Device/cmcc_rax3000m` 仍走 common 模板，产物名与 main 一致（`*-squashfs-sysupgrade.itb` / `*-initramfs-recovery.itb`）；但其 `filogic.mk` **已删除** main 的 `nand-ddr4-*` ARTIFACT 定义，所以本 kit 不再收 preloader / fip 两件。

体积闸与 main 保持一致（sysupgrade 29MB / recovery 30MB 硬上限）；若首编超线，走瘦身而不是抬闸门。

§7.7 未覆盖项的后续：仓库内固件 blob 与 hanwckf 当前 HEAD 比对——同名 50 个中 **49 个哈希一致、0 个不一致**，另有 21 个是 shiyu 独有的 20250408/20260601 固件版本（hanwckf 当前 HEAD 无对应路径）；这部分仍不能证明源自官方发布件，只能证明未发现「同名替换」。

**尚未编译、尚未实机**：所有门禁只在源码/CI 层面实现，第一次构建需重点观察 defconfig 是否静默丢设备、驱动 tarball 下载、体积闸、以及闭源栈首启无线是否自动拉起。

### 8.1 分支与标识改名（2026-12-12 21:55）

用户要求：分支名应标识「引入 MTK 闭源驱动栈（不止无线）」，且标识中不出现个人或项目名。落实如下：

| 项 | 改名后 | 说明 |
|---|---|---|
| 分支 | `rax3000m-nand-mtk` | 替代 `rax3000m-nand-immortalwrt`，`mtk` 指无线 / HNAT / WARP / conninfra 等整条闭源栈 |
| Release tag | `rax3000m-nand-mtk-latest` | 仍与 main 的 `rax3000m-nand-latest` 独立 |
| artifact | `rax3000m-nand-mtk-kit` | 不再用泛化的 `closed-kit` 名 |
| 设计笔记 | `docs/rax3000m-mtk-build-notes.md` | 原文件名含发行版名，随分支改名 |
| 工作流 name / step name / kit README | `MTK closed stack` / `Clone pinned MTK closed-stack source` / 去掉个人与项目名 | 用户可见标识统一；源码 clone URL 与技术溯源（commit 哈希）属事实记录，保留 |

改名时未触发过构建、未创建过 release tag 或 artifact，因此无历史产物需要迁移。

## 九、构建前工作流初筛（2026-12-12，触发构建前最后一轮静态检查）

方法：workflow 全文通读 + 全部锚点（源码文件、包名、Kconfig 符号、产物名）对 shiyu 树 `f2a62c9` 远程逐字核对 + `.config` 种子逐符号核对 + main 成熟细节对照。**全部断言只在静态层验证，未编译。**

### 9.1 已实证通过（无需改动）

| 检查项 | 证据 |
|---|---|
| 驱动三件 tarball 的 `PKG_SOURCE`/`PKG_HASH` 锚点逐字一致 | `package/mtk/drivers/{mt_wifi,conninfra,warp}/Makefile` 远程抓取比对 ✓ |
| 内核版本锚 | `target/linux/generic/kernel-6.12` = `LINUX_VERSION-6.12 = .121` ✓ |
| 设备定义与产物名 | `image/filogic.mk` `Device/cmcc_rax3000m` 走 common 模板（`sysupgrade.itb` + `-recovery.itb`）；`nand-ddr4` ARTIFACT 已删（kit 不收引导件的前提成立）✓ |
| mt_wifi 依赖链四包全部真实存在 | `kmod-mt_wifi`（`define KernelPackage/mt_wifi`）；`wifi-dats`（`drivers/wifi-profile/Makefile` L63 同文件多包）；`l1util`（`applications/l1parser/Makefile` L31）；`kmod-mediatek_hnat`（shiyu 追加进官方 `package/kernel/linux/modules/netdevices.mk` L2319——目录名搜不到、全树 .mk 搜到的最后一处）✓ |
| mt_wifi 的 MTK Kconfig 符号 | `CONFIG_MTK_MT_WIFI_DRIVER_VERSION_7673`（Makefile 内嵌 config 段 L294/L312）与 `CONFIG_MTK_MT_WIFI_FIRMWARE_PATH_MT7981`（install 段 L361 引用）✓ |
| feeds | 与官方同 commit（packages/luci/routing/telephony/video），仅 URL 正常化 ✓ |
| Download/Compile/kit/体积闸/Release 各步 | 与 main run#25/26 成熟写法一致 ✓ |
| 钉线机制可行性 | target DEFAULT_PACKAGES（`fitblk wpad-openssl uboot-envtools mtk-smp l1util hnat-detect`）与设备 DEVICE_PACKAGES（`kmod-usb3 automount f2fsck mkf2fs`）都**不含 mt76 三件套**——mt76 是普通可选包，`.config` 显式 not-set 即真实排除，不存在 `select` 强制回填路径 ✓ |
| PARTSIZE | 两边种子都不写、同走 target 默认 = 与 main 刷入实证布局对齐 ✓ |
| `wpad-openssl`/`libustream-openssl` 等 target 默认包 | target.mk `DEFAULT_PACKAGES` 自动带入，种子无需显式行 ✓ |

### 9.2 发现并已修复

| # | 问题 | 后果（若不修） | 修复 |
|---|---|---|---|
| 1 | `.config` 种子缺 `CONFIG_TARGET_ROOTFS_INITRAMFS=y` | Verify 断言依赖它；依赖「default y if USES_INITRAMFS」的默认值推断（main 同款断言跑绿过、官方与 shiyu 的 `config/Config-images.in` 逐字一致，大概率会过，但一旦不过就是红灯） | 种子显式补行（对 main 种子「没写行、靠默认值」的加固），Verify 断言保留 |
| 2 | overlay `99-custom` #6 miniupnpd 两行无 `[ -x ]` 防卫，而纯基线不含 miniupnpd 包 | 首启 `/etc/init.d/miniupnpd disable` 127 退出 → 脚本中断：**#7 硬件转发、#8 chrony 全部失效**，且脚本不自删、每次开机重试（同文件 #3 sysntpd 有防卫，注释自己写了这个机制） | #6 整段收进 `if [ -x ]`；`.config` 同时补 `miniupnpd-nftables=y`（main 主路由身份定编同名包，「烤入但默认关」） |
| 3 | `.config` 缺 `kmod-nft-offload`（overlay #7 `flow_offloading_hw` 的 fw4 flowtable 内核支撑；main 种子有、main Verify 有断言） | 构建不红，但刷机后 #7 硬件转发静默无效 | `.config` 补行 + Verify 补断言 |
| 4 | `.config` 缺 `kmod-nft-fullcone`（`luci-app-turboacc-mtk` 的 `LUCI_DEPENDS +kmod-nft-fullcone` 硬依赖，包在 `package/emortal/nft-fullcone`） | DEPENDS 会自动带入，不补不炸；但「种子显式 + Verify 断言」是本仓库纪律，自动带入的符号无早失败守门 | `.config` 补行 + Verify 补断言 |
| 5 | `.config` 缺 `chrony`/`luci-app-chrony`（overlay #3「NTP 交给 chrony」+ #8 境内上游全引用它；main 定编烤入件） | #3 的 sysntpd 停用失效（busybox NTP 继续跑，NTP 体验回退）、#8 写孤儿配置 | `.config` 补两行 + Verify 补 chrony 断言 |
| 6 | concurrency group 残留旧名 `build-rax3000m-nand-imrt-`（immortalwrt 改名遗漏） | 无功能影响，纯标识漂移 | 改为 `build-rax3000m-nand-mtk-` |

### 9.3 记录在案、不改动（行为待实机验证项）

- **fw4 `flow_offloading_hw` 与闭源 HNAT 的叠加**：#7 同时开 fw4 flowtable 与闭源 mtk_hnat，社区已知两者共存有路径混淆风险；§7.3 已列「shiyu firewall4 补丁与 fw4 兼容性未验证」。首刷后观察 `hw_ptr` 命中与吞吐，异常则 `flow_offloading_hw=0` 关闭（HNAT 独立生效）。`luci-app-turboacc-mtk` 页面即开关。
- **`zz-rax3000m-passwall` overlay 与 rc.local 的 passwall 段保留**：全程 `-q` 防卫、无包时静默跳过，为阶段 2（烤 PassWall）省一步；与「首版纯基线」口径不冲突——基线指不含 PassWall 本体。
- **INITRAMFS 默认值机制未追到根**（`USES_INITRAMFS` 的赋值来源未定位）；判定依据是「官方树与 shiyu 树 config/ 逐字一致 + main 同款断言 20+ 次绿」两个实证，风险已由种子显式行消除。

### 9.4 初筛后状态

四个文件改动（`.config` +15、workflow +6/-1、overlay +8/-2），未触发构建。下次构建重点观察项不变（§八末段），另加：defconfig 后 Verify 的 4 条新断言、`kmod-nft-fullcone` 是否如 DEPENDS 预期出现在 manifest。

## 十、r35 首启实测收尾（2026-12-13，commit 86fce2e）

run#35（88c77b6）刷入实机后的 overlay 落地核对与修复。无线/射频侧实测
数据见 path-b 文档（main 分支 docs/mt7981-txpower-path-b-20261212.md
§4.3），本节只记分支工程面。

### 10.1 overlay 首启落地核对（全部通过）

| 项 | 结果 |
|---|---|
| #3 sysntpd 停用 + chrony 接管 | ✓ chronyd 在跑，上游 = 阿里×3 + 腾讯 |
| #6 miniupnpd 预置关（含 `[ -x ]` 防卫路径） | ✓ disabled |
| #7 flow_offloading_hw | ✓ =1 |
| 调优文件 | ✓ /etc/sysctl.d/99-rax3000m-tuning.conf 在位，bbr 模块已装载可用 |
| #8 chrony 境内上游 | ✓（system.ntp.server 的 openwrt 池属已停用 sysntpd 的孤儿配置，勿混淆） |

### 10.2 发现并已修复

1. **turboacc 把 BBR 盖回 cubic**：闭源基线的 `luci-app-turboacc-mtk`
   预置 `turboacc.config.tcpcca='cubic'`，其 init 时序晚于 sysctl.d，
   出厂即 cubic（bbr 模块可用但不被选）。实机已改
   `turboacc.config.tcpcca='bbr'` 修复（走 turboacc 自己的配置键，与其
   init 同源持久）；overlay 增 #9 固化（带 `[ -f ]` 防卫）。与 main 的
   BBR 定编对齐。
2. **luci-app-upnp 缺页**：miniupnpd 守护已烤而 LuCI 页面缺（§九初筛
   只补了 daemon）。`.config` 补 `luci-app-upnp` + 中文，Verify 补断言。

### 10.3 新增待实机验证项

- **fw4 flow_offloading_hw + mtkhnat 叠加**（9.3 首条，仍未验证）：已确认
  两者同时激活（fw4 hw=1 且 mtkhnat 模块装载；turboacc 预置
  `fastpath='mediatek_hnat'` + `fullcone=1`）。需网关态（NAT）吞吐压测
  分流验证——当前二级路由形态测不了转发路径，待 RAX 回网关位后做。
- **LuCI mtwifi-cfg 页面**：nginx 下已验证 ✓（2026-12-13）；uhttpd 切换后
  待复核（同一页面代码，预期无差）。
- **无线默认值开放无加密**：SSID OpenWrt-2.4G/5G、encryption=none，已见
  陌生客户端搭载。分支 overlay 有意不烤无线（密码不入仓库纪律）；每次
  刷机后需手动设 SSID/加密/信道（ch1 / ch161 已在设备 pin，重刷回退）。

## 十一、阶段 2 启动：PassWall 烤入（2026-12-13）

用户拍板直接进入阶段 2，EIP197 硬件加密链暂缓（用户态 TLS 核心不走
/dev/crypto 零收益；将来 IPSec 需求再补，main 已验证同硅片可行）。体积
测算：nginx 退场 -1MB、passwall 全家 +1.5MB，预计 ~21.5-22MB，28MB 纪律
闸内余量充足。

实现照抄 main 的踩坑定案（run#12→#23 演进史，详见
docs/rax3000m-proxy-integration.md）：

| 项 | 内容 |
|---|---|
| 烤入 | luci-app-passwall + i18n + Nftables_TP 显式 + unzip（App Update 解包锚） |
| 永不烤 | geo 数据（静态快照静默过时，软件页官方源直装）、xray/sing-box 核心（kmod-inet-diag 死路依赖，App Update 页在线拉取） |
| INCLUDE_ 钉 off | 16 项全显式 not set（aarch64 default y 陷阱），Verify 循环断言守门 |
| feeds | passwall_packages@1ad2270 / passwall_luci@7b42a315(26.12.1-1)，scoped install 只装 6 个引用包（防同名覆盖官方版） |
| 门禁 | Verify 新增 4 组：INCLUDE_ 16 项循环、Iptables_TP 反向、ipt2socks 兜底（run#22 静默忽略实证）、geo/核心负向 |
| 预置 | zz-rax3000m-passwall overlay + rc.local passwall 段（9.3 保留项）随包到位自动激活 |

与 main 的刻意差异（不搬）：OPENSSL_ENGINE 关闭门禁——mtk 刻意走
openssl+devcrypto（闭源基线 TLS 栈选择），libopenssl 在选，该门禁无对象。

**首刷观察项（下次构建）**：① passwall 全家包在 manifest（luci-app-passwall/
ipt2socks/chinadns-ng/dns2socks/tcping/unzip）② INCLUDE_ 无一漏网 ③ 预置
overlay 首启生效 ④ **passwall 的 nftables 规则在 shiyu 补丁版 firewall4 上
的实际行为**（§7.3 兼容性注记首次实测）⑤ 体积闸读数核对测算。

## 十二、#36 构建核对 + r36 实机首启核对（2026-12-13，全绿）

### 12.1 run#36 构建核对（rax3000m-nand-mtk @ f52bd33，success）

产物基线归档 `download/run36-kit/`（双镜像 sha256 MATCH，总包 296）。

| # | 检查项 | 结果 |
|---|---|---|
| 1 | passwall 6 件套 + unzip | ✓ 26.12.1-r1（与 main 实机同版）+ i18n + ipt2socks/chinadns-ng/dns2socks/tcping + unzip |
| 2 | INCLUDE_ 16 钉 off | ✓ 构建期 16/16 断言过；终态 9/16——7 符号因组件包不存在被 Kconfig 剔除＝等效钉死，零回填 |
| 3 | geo / xray-core / sing-box | ✓ 零出现（App Update / 软件页渠道就位） |
| 4 | nginx 全家退场 | ✓ 零出现；uhttpd + uhttpd-mod-ubus 在位 |
| 5 | 阶段 1 工具面 | ✓ ddns 全家 / curl 8.22 / ip-full / luci-app-upnp + 自动依赖 |
| 6 | USB 存储驱动 | ✓ usb-storage/uas/exfat/nls 全家 |
| 7 | BBR | ✓ kmod-tcp-bbr |
| 8 | cryptodev 命中 | ✓ 非泄漏——r35 基线原样同版本（闭源基线 openssl-devcrypto 栈） |
| 9 | feeds 钉版 | ✓ passwall_packages@1ad2270 / passwall_luci@7b42a315 |
| 10 | 体积闸 | ✓✓ sysupgrade 21.0MB / recovery 18.0MB（nginx 退场几乎抵消 passwall 增量：r35 20.8→r36 21.0） |
| 11 | 主路由要件补核（12-13 追加） | ✓ ppp 全家（kmod-ppp/pppoe/pppox + ppp + ppp-mod-pppoe + luci-proto-ppp）、odhcp6c + odhcpd-ipv6only、dnsmasq-full 2.93、firewall4 shiyu 版、miniupnpd-nftables、ddns 全家、ip-full——r36 具备直接网关化条件 |

### 12.2 r36 实机首启核对（192.168.3.1，全部通过）

| 项 | 结果 |
|---|---|
| overlay #9（BBR） | ✓ tcp_congestion_control = bbr（turboacc 盖写已防） |
| overlay #10（uhttpd 切换） | ✓ uhttpd 进程在跑、:80/:443 监听；/etc/nginx 目录已清；页面 200，LuCI 403＝登录要求（正常） |
| 时区/LAN | ✓ CST-8 / 192.168.3.1 |
| fw4 | ✓ ucode 版（shiyu 补丁 2025.03.17~b6e51575-r2），fw4 检测链可用（`command -v fw4` → /sbin/fw4）；passwall 环境三前提全绿（has_fw4=1 / dnsmasq nftset / kmod-nft-tproxy·nat·socket 已装载） |
| passwall | ✓ 6 件套 + unzip + Lua 运行时全在；**enabled=0 未配节点**（按计划：节点配置留到网关化时） |
| 无线 | mtwifi-cfg 正常（近场 iperf 5G 423Mbps）；**信道残留同频化实验态 ch1/ch157**——主路由切换时定稿 ch13/ch60（或 36-48） |
| 安全 | ⚠ 开放网络又见陌生客户端（82:8D:6A:67:AB:57 @ -79dBm 挂 RAX 2.4G）——网关化时随 WiFi 定稿（psk2 同名漫游）一并解决 |

### 12.3 关联落档

- 无线四驱动实测对比（含当日信道实验与近/远端 iperf 全量数据）：
  `docs/wireless-driver-comparison-20261213.md`
- 主路由切换 checklist：仓库外执行文档
  `../20261213-mainrouter-cutover-checklist.md`（含凭证指针，不入 git）

### 12.4 主路由切换实测（2026-12-13 当晚，r36 直接网关化）

r36 刷机当天即完成二级路由→主路由切换（用户手动 LuCI 操作 + 助手补配），
全部验收明细见 checklist Phase D。工程面三条结论：

1. **§9.3 挂账项（fw4 flow_offloading_hw + mtkhnat 叠加）实测关闭**：
   两机制共存下 4 流 94Mbps（联通 100M 跑满）CPU ~1.5% busy，无路径混淆
   症状；passwall PSW 链同时挂在同规则集上亦无冲突。带宽上限由资费决定，
   提速后可复测。
2. **passwall 在 shiyu 版 firewall4 上工作正常**（§7.3 兼容性注记关闭）：
   PSW_DNS/NAT/DIVERT/MANGLE/OUTPUT 全链挂接、三态分流与 LAN 透明代理
   双路径验证通过。运行期核心供给路径实证：xray 26.11.9 经 gh-proxy 镜像
   PC 侧下载 scp 安装（GitHub 直连超时确认），geo 用 Loyalsoldier 同路。
3. 切换形态：K2P 冷备（断电、配置零修改＝回滚态），编址沿用
   192.168.2.0/24、RAX 网关 192.168.2.1、设备 IP/转发目标零修改（用户 D0）。
   IPv6 出网被 passwall filter_proxy_ipv6 防泄漏拦截（by design，阶段 4
   再议）；温度 73.8°C 观察项。

### 12.5 分支拓扑变更：mtk 分支并入 main（2026-12-13，r36 试运行期）

- 合并 commit `6ee575f`（零冲突，ort 策略；切出点 `756107d` 后两侧文件
  零重叠实证）。合并前 main 末班车 tag `rax3000m-oss-final`（`b35e747`，
  开源栈最后可构建点）。
- 拍板：boost 补丁 `patches-openwrt/mt76/999-rax3000m-txpower-boost.patch`
  **保留不删**——闭源栈下 mt76 不编译（.config 显式 `# CONFIG_PACKAGE_mt76
  is not set`），属惰性文件；workflow 亦零引用。
- 合并后 main 与 mtk tip 的树差异仅 `docs/mt7981-txpower-path-b-20261212.md`
  （main 侧 5 个 docs 提交流入），全部构建输入（.config/workflow/files/
  patches）与 mtk 分支一致——此后从 main 构建的输入与 mtk 分支完全相同，
  无需重建对照。
- mtk 分支保留至试运行观察期结束（D-j 收尾时再删）。此后现役线 =
  main（RAX）+ `k2p-a2-minimal`（K2P）；构建身份核对以 merge 后的 main
  提交为准。

### 12.6 旧分支与 r34 release 清理（2026-12-15）

- `rax3000m-nand-mtk` 分支已删除（远端 + 本地）：合并后其内容 100% 在 main
  （`rev-list main..mtk = 0`），main 的 build.yml 已是同一套闭源栈构建配置，
  r43 即从 main 构建成功（release 标注 commit `9bb0e53` = main tip）。
- 开源栈旧 release `rax3000m-nand-latest`（r34 / commit `756107d`）已删除。
  **其 git tag 刻意保留**，作为 main 引入闭源驱动前最后一个开源版本的历史
  里程碑；该 tag 现无 release 资产，勿再从它找现成下载件。
- 引导件（ddr4 preloader + 官方链 fip）在删除前已本地留底；现役机的引导
  继续沿用 `uboot.yml` artifact / kit 归档中的 preloader + fip-fit，闭源 kit
  不含引导件、不与 main 的 kit 混刷（见 `.github/closed-driver-kit-README.md`）。
- 前文 §60 / §91 / §228 的「不覆盖 `rax3000m-nand-latest`」是当时的 tag 命名
  设计陈述，tag 仍然存在，语义不变；r34 release 的删除状态以本节为准。

## 十三、闭源基座升级 v25.12.6 → v25.12.7（2026-12-25）

**动机**：uhttpd `/ubus` JSON-RPC `list` 未认证堆破坏 → root RCE
（GHSA-788h-w5m4-j5xv，CVSS 9.8；另有 DoS 7.5 与越界读 3.7）。修复 commit
`93b05e0b` 随 OpenWrt **25.12.7** 发布，同批还含 dnsmasq / odhcpd / busybox /
hostapd / procd / dropbear / libubox / ucode / mbedtls / openssl / curl 修复。
现役机（r36 出厂树）是 v25.12.6 源码编译，uhttpd 为漏洞版
`2026.08.24~373145f7-r1`；且**核心包来自源码树、不随 feeds 刷新**，故必须换基座
（或设备端 apk upgrade）才能带上修复。

**做法**：源码 pin `f2a62c9`（shiyu@v25.12.6，内核 6.12.121）→
`10a032bd`（shiyu@**v25.12.7**，内核 **6.12.122**）。shiyu 的 v25.12.7 tag
是轻量 tag，直接指向该 commit；workflow 仍按 SHA 拉取、tag 仅作回退。

| 项 | 变更 |
|---|---|
| workflow `PIN` | `f2a62c9…` → `10a032bd…`；tag 回退 `v25.12.6` → `v25.12.7` |
| 内核锚 | `LINUX_VERSION-6.12 = .121` → `.122` |
| 新增锚（供应链） | `PKG_SOURCE_VERSION:=93b05e0b…`（uhttpd Makefile）——基座一旦退回旧树，构建 1 分钟内红灯 |
| 驱动 tarball | 三件 `PKG_SOURCE`/`PKG_HASH` 在 v25.12.7 树中**逐字未变**（mt_wifi `mt79xx_20250408-705eb4`、conninfra `…-f2fa25`、warp `…-5f71ec`），已远程核对 |
| kit README / Release 文案 | 基座 SHA 改为变量 `${SOURCE_SHA:0:7}`（不再硬编码），内核文案 6.12.122 |
| 其它 | `package/mtk/{applications,drivers}` 结构、`luci-app-mtwifi-cfg`、feeds 钉版均照旧；树仍无 `.github/workflows`（门禁不变） |

**未做**：未编译、未刷机。下次构建要整轮验收（r36 那套核对：manifest /
passwall 6 件套 / INCLUDE_ 16 / 体积闸 / uhttpd 版本 + 实机 LuCI·无线·转发·
代理·出口 trace），内核换了 .121→.122，闭源驱动 tarball 未变但 ABI 与
kmod 一并重编，**不可沿用 r36 结论**。

**现役机**：用户手动 `apk update && apk upgrade`（25.12.6 feed 已回填
uhttpd `2026.11.05~93b05e0b-r3` 等修复包，85 包、无 kmod/kernel）。
本节只影响「下次从 main 构建出的镜像」，不改变现役机任何配置。

**与 §12.6 的关系**：升级动手时误推到已删除的 `rax3000m-nand-mtk` 分支（该分支在
§12.6 已清理），发现后把改动 cherry-pick 回 main，并把误建的远端分支再次删除；
本节的 PIN/锚点/文案改动以 main 为准，分支上那份已被丢弃。
