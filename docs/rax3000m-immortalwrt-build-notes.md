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

## 四、需用户拍板的三点

1. **路线选择**（决定一切）：A / B / C。
2. **首版包集合**：纯基线（不加 PassWall）还是对齐 main。
3. **Release tag**：独立 `rax3000m-nand-immortalwrt-latest` 还是复用现有 tag。

## 五、当前状态

- 分支与工作树已创建，无任何源码/配置改动，未推送。
- main / n1 / k2p 三分支未受影响。
- 待用户拍板后再进入实施阶段。
