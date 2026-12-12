# N1 参考项目对比与基座选择（2026-12-11 调研）

> 调研对象：`nantayo/N1-OpenWrt` 与 `huangqian8/Cloud-N1-OpenWrt`。
> 目的：为 `n1-s905d-minimal` 分支选基座、定借鉴边界。结论已落实到 `n1-build-design.md`。

## 一、nantayo/N1-OpenWrt

当前 master 上的 `.github/workflows/armsr_armv8.yml`、`armsr/armv8/diy/diy.sh`、`armsr/armv8/N1/.config`：

| 维度 | 情况 |
|---|---|
| 基座 | ImmortalWrt `openwrt-25.12` 分支（跟踪分支，不钉 commit） |
| 结构 | 仓库内存 `.config` + `files/` overlay；Actions clone → feeds → 配置 → `defconfig` → `make download` → 编译 → 打包 → 上传 |
| 打包 | `ophub/amlogic-s9xxx-openwrt@main`；内核 `6.12.y` 浮标 |
| 第三方包 | `diy.sh` 替换/补丁 dae、PassWall、podman、amlogic、samba，基本不钉 commit |
| 触发 | 手动 + 每月 1/16 日定时 |
| 发布 | 自动 `gh release`，只保留 2 个版本 |

**可借：** `diy.sh` 的包替换组织方式、`files/` overlay 保留、旁路由轻量包集思路。

**不可继承：** 跟分支不钉版、`@main` action、浮标内核、无断言、自动 release 公开分发。

## 二、huangqian8/Cloud-N1-OpenWrt

仓库状态：328 star / 188 fork / GPL-2.0 / 2020 创建 / 2026-12-06 仍 push / 0 open issue；独立仓库非 fork；无 `curl|sh`、base64、后门、挖矿等恶意模式。

| 维度 | 情况 |
|---|---|
| 基座 | `coolsnowwolf/lede` master（Lean，opkg）——与现役 R24.01.26 同生态不同代 |
| 构建链 | armsr/armv8 generic rootfs → `ophub/flippy-openwrt-actions@main` → 内部调 `unifreq/openwrt_packit` 的 `mk_s905d_n1.sh` → s905d.img |
| 内核 | 6.12.y / latest 动态解析；关闭 `AUTO_LATEST` 后可固定 |
| 插件集 | docker / adguardhome / ssr-plus / opentomcat 等全家桶 |
| 发布策略 | 保留 5 个 Release / 5 次成功构建，清理失败的 |

**可借（工程纪律层）：**

- git clone / feeds update 三次重试
- defconfig 后 target + 必需包正向门禁
- erofs-utils 下载 sha256 校验 + 镜像回退
- paths 限定触发 + schedule + 手动
- 依赖冲突显式处理（ksmbd × 内核 6.12 不兼容 → 显式删包，隐性依赖审计实例）

**不可继承（与"保留工程记录"目标相反）：**

- 全链路不钉版：lede master / feeds 不钉 commit / action `@main` / `KERNEL_VERSION=latest`
- Organize 步主动 `rm -rf manifest sha256sums version.buildinfo feeds.buildinfo` → 溯源件被丢弃
- 无体积门禁、无镜像哈希校验
- 插件集与 RAX 极简路线不符

## 三、基座四候选评估

| 候选 | 评估 | 结论 |
|---|---|---|
| **OpenWrt 官方 v25.12.6 `armsr/armv8`** | 与 RAX `main` 同源（tag、apk、manifest、Verify、体积闸可直接迁移）；官方 25.12 armsr 默认内核 6.12，与 flippy 6.12 同代；不引入 fork 漂移面 | ✅ **首选** |
| ImmortalWrt 25.12 钉 tag | 更接近 nantayo，本地化包多，`diy.sh` 可借；但 25.12 起转 apk、仍为 fork，若跟分支即违背可复现 | ⏸ 备选（功能丰富路线时） |
| Lean / coolsnowwolf + flippy 生态 | 与现役 N1 同生态、配置迁移省；但 master/feeds 不钉版、溯源件被删、opkg 旧线 | ❌ 仅借经验细节 |
| 现役 flippy R24.01.26 快照 | 2024-01 二进制，内核 5.15.148-flippy-87+o，无源码坐标 | ❌ 仅作回滚基线/配置对照 |

## 四、基座三元组（最终选择）

```text
rootfs:   openwrt/openwrt  v25.12.6  tag
target:   armsr / armv8 / generic
images:   tar.gz only
kernel:   ophub/kernel flippy 6.12.121（固定，auto_kernel=false）
packer:   ophub/amlogic-s9xxx-openwrt @57230c29（不用 @main）
board:    s905d
role:     旁路由，沿用单 eth0 现状
```

**打包器选 `amlogic-s9xxx-openwrt` 而非 `flippy-openwrt-actions`：** 前者对 OpenWrt 官方 / ImmortalWrt rootfs 支持描述更明确，参数化更清晰（`openwrt_path` / `openwrt_board` / `openwrt_kernel` / `auto_kernel` / `openwrt_files`），更适合"官方 rootfs + flippy 内核"组合；后者更贴近 Lean/flippy 生态，若走备选 ImmortalWrt 或延续 Lean 可再评估。

## 五、借鉴边界（工程纪律对照）

| 来源 | 借鉴项 | 必须加上的本项目纪律 |
|---|---|---|
| nantayo | 第三方包替换组织、`files/` overlay、旁路由轻量包集 | commit 钉版 + 断言 |
| Cloud-N1 | clone/feeds 重试、内核版本解析后固定、依赖冲突显式处理、构建记录保留策略 | 三元组全钉、溯源件全留、镜像 sha256 + 内核版本 + packer commit 写进 kit README、Verify、隐性依赖审计、U 盘先行 runbook |

## 六、两个参考项目与本项目工作流的关系

nantayo 只在"GitHub Actions 云编译骨架"层面更接近（基座同属 OpenWrt 生态、结构相同、旁路由/代理路线），工程纪律层面并不接近。Cloud-N1 版本管理更松，且主动删溯源件。

**结论：不切过去。** 只借局部做法，不替换现有工作流形态。N1 分支继续保留手动触发、钉版、强门禁、artifact-only 口径。nantayo 的每月定时只适合作上游漂移哨兵，对刻意钉版的项目价值低。

## 七、专项：`kmod-tcp-bbr` 兼容性三方对比（2026-12-11 源码核查）

### 风险机理（N1 两段式特有）

rootfs 编译期选 `kmod-tcp-bbr=y`，编出的 `tcp_bbr.ko` 属于官方 armsr 内核（6.12.112）。但 packit 打包时按源码 `public_funcs` 会：

1. `tar --exclude="./lib/modules/*" -xzf "$OPWRT_ROOTFS_GZ"` —— rootfs 自带模块不进镜像；
2. `rm -rf ./lib/firmware/* ./lib/modules/*` —— 即使进镜像也清空；
3. 释放 `modules-${KERNEL_VERSION}.tar.gz`（flippy 内核包，本分支为 6.12.121）重建 `/lib/modules`。

因此**最终镜像里的 BBR 模块只来自 flippy 内核包，与 rootfs 是否勾选 kmod 无关**。若 flippy 6.12.121 未把 `tcp_bbr` 编进包（模块或 builtin），`tcp_congestion_control=bbr` 会 ENOENT。这是"声明 vs 实现"的典型分叉：`.config` 写了 `=y` 不等于最终镜像有模块。

### 两个参考仓库的实际处理

| 仓库 | `.config` / `config.sh` | `files/` overlay | 最终 BBR 状态 |
|---|---|---|---|
| **nantayo/N1-OpenWrt** | `.config` 中**无** `kmod-tcp-bbr`，也无任何 `tcp_congestion_control` | 仅 `etc/config/{amlogic,network}`，无 sysctl / rc.local | **明确不用**。重心在 dae + eBPF/BTF（`CONFIG_KERNEL_DEBUG_INFO_BTF=y`、`vmlinux-btf-builtin`），不动拥塞控制；兼容性问题不存在 |
| **huangqian8/Cloud-N1-OpenWrt** | README 写「禁用 Include BBR CCA」；`config.sh` 实为 `# CONFIG_PACKAGE_luci-app-turboacc is not set` + `# ..._INCLUDE_BBR_CCA is not set`，但**单独保留** `CONFIG_PACKAGE_kmod-tcp-bbr=y` | 打包器注入 `99-custom.conf`，内容不含 `tcp_congestion_control=bbr` | **名义保留、实际架空**。裸 kmod 被 packit 删除；`adjust_turboacc_config()` 还强制写 `option bbr_cca '0'`。是否生效完全取决于 flippy 内核包碰巧有什么，项目本身无 sysctl 启用、无存在性断言 |

> Cloud-N1 的 README 声明（禁用 BBR CCA）与 `config.sh` 实现（保留裸 kmod）并不完全一致，但两条路径在 packit 的模块清空机制下都不是有效启用路径——以代码为准的结论是：**该项目没有可靠的 BBR 启用链路**。

### 三方对比与本分支定位

| 维度 | nantayo | Cloud-N1 | 本分支 `n1-s905d-minimal` |
|---|---|---|---|
| `kmod-tcp-bbr` | 不选 | 选（打包时被删） | 选（Layer 0） |
| sysctl 启用 | 无 | 无 | 有，且把 bbr 置于 `99-n1-tuning.conf` 末尾防 ENOENT 阻塞前序键 |
| 打包换模块后的存在性断言 | 不适用 | 无 | **Verify 门禁断言镜像内 `tcp_bbr.ko` 存在，缺则告警不静默** |
| 结果 | 明确不用 | 薛定谔状态 | 闭环，但依赖 flippy 6.12.121 内核包确实含模块 |

**决定：保留本分支方案。** 依据：VLESS/Vision 类 TCP 代理收益明显、成本极低；sysctl 已按失败隔离排序，最坏情况只损失 bbr 一个键；Verify 提供显式告警，不会静默失败。两个参考仓库都没有可继承的更优做法（一个绕开、一个是断链）。

### run #30 实证结论（2026-12-11，commit `9fa4a63`）

前提验证完毕，BBR 链路闭合：

- `ophub/kernel` 的 `kernel_flippy` 发布 `6.12.121.tar.gz`（93.7 MiB），内含 `modules-6.12.121-flippy-95+o.tar.gz`（2971 个 `.ko`），其中**确有 `kernel/net/ipv4/tcp_bbr.ko`**；同目录另含 `tcp_bic/cdg/dctcp/hybla/illinois/...` 全套算法模块（`tcp_cubic` 不在列，属内建）。
- 构建产物镜像本体流式扫描命中 `tcp_bbr.ko` 与内核串 `6.12.121-flippy-95+o`，说明 packer 确实用该内核包重建了 `/lib/modules`。
- 因此 §七所述的"待验证前提"已解除：**无需启用退路**。

两个附带发现，均已修正：

1. **原断言空转**：写的是 `/opt/kernel/modules-6.12.121.tar.gz`，实际 remake 的 `kernel_path` 为 `${action_path}/make-openwrt/kernel/<tags>/<ver>/`，模块包名带 `-flippy-95+o` 后缀，且 `.tar.gz` 解压后立即被 `rm -f` 删除。run #30 的 warning 是"找不到文件"而非"缺 bbr"——断言从未真正检查过任何东西。现改为扫镜像本体（`gzip -dc | grep -a 'tcp_bbr\.ko'`），与 packer 内部布局解耦，并在真镜像/伪造负例上双场景验证通过。
2. **bbr 并非由我们的 99 文件首次启用**：`kmod-tcp-bbr` 包自带 `/etc/sysctl.d/12-tcp-bbr.conf`（内容即 `net.ipv4.tcp_congestion_control=bbr`），字典序排在 99 之前，它才是第一道；99 里的 bbr 行是冗余兜底。此前"放最后防阻塞前序键"的论证只对本文件内部成立，已在文件头更正。

### 构建失败时的退路（按优先级）

1. **首选 · 降回 cubic**：删掉 `files/etc/sysctl.d/99-n1-tuning.conf` 最后一行的 `tcp_congestion_control=bbr`（`default_qdisc=fq_codel` 保留）。其余 tuning 键在 bbr 之前，不受影响。`kmod-tcp-bbr` 可保留在 `.config`（会被打包器丢弃，无副作用）或从 Layer 0 移除。
2. **确认 builtin 情形**：若从 flippy 内核 config 或实机 `sysctl net.ipv4.tcp_available_congestion_control` 确认 bbr 已 builtin，则无需 `.ko`，删 kmod、保留 sysctl 即可。
3. **不推荐 · 自建内核模块**：为 flippy 内核单独编 `tcp_bbr.ko` 补进内核包，违背「不自行维护内核」纪律，破坏三元组可复现性。

触发条件与验证口径见 `n1-build-design.md` 的 Verify 门禁与待办清单。

## 八、专项：eMMC 安装入口与旁路由 DNS（2026-12-12 源码核查）

背景：run #30 产物核对发现两个「镜像本身可用、但落地会卡住」的问题。用户问「其他项目怎么处理」，故逐一核查三份实现（含 flippy 原版）。**结论：eMMC 安装三家一致用晶晨宝盒；DNS 三家都没做，我们补上了。**

### 8.1 eMMC 安装入口

| 实现 | 是否烤 `luci-app-amlogic` | bootloader | 安装路径 |
|---|---|---|---|
| flippy 原版（现役，`R24.01.26 by flippy`） | 是，`3.1.217-1`；`/root/install-to-emmc.sh` → `usr/sbin/openwrt-install-amlogic` | `/etc/config/amlogic` 里 `write_bootloader '0'` | 宝盒 / `install-to-emmc.sh` |
| nantayo/N1-OpenWrt | 是。`diy.sh` 从 `ophub/luci-app-amlogic` clone 进 `feeds/luci/applications/` | **`amlogic_write_bootloader '1'`** | 宝盒 |
| huangqian8/Cloud-N1 | 是，`luci-app-amlogic` + `luci-i18n-amlogic-zh-cn`；`script.sh` clone 到 `package/lean/` | 默认 `0` | 宝盒 |
| 本分支（改造前） | **否**（负向门禁排除） | — | **无入口**（只能 U 盘跑，装不进 eMMC） |

关键事实：

- **官方 feed 无此包**，三家都是 `git clone ophub/luci-app-amlogic` 后把内层 `luci-app-amlogic/` 目录塞进 `package/`。我们照此实现，并按 `AMLOGIC_REF` 钉 commit（`git fetch --depth 1 origin <sha>` 实测可用）。
- 插件运行依赖 `/etc/flippy-openwrt-release`（`PLATFORM`/`SOC`/`BOARD`，白名单含 `amlogic`）。该文件**由 packit 生成**，run #30 镜像内已实证存在，故烤入插件不需要额外补文件。
- `amlogic_shared_fstype` 必须是 **`btrfs`**：packit 的 `mk_s905d_n1.sh` 用 `btrfs + compress=zstd` 建 rootfs。nantayo 写 `ext4` 与其自身打包实际不符（声明 vs 实现），我们按实现写。
- 我们这边多了一层矛盾：packit 的 img **自带 U-Boot**（`u-boot-2015-phicomm-n1.bin` + `n1-u-boot.bin.sd.bin`，`write_uboot_to_disk`），所以「允许宝盒安装」与「不动 bootloader」不可能同时成立。用户已裁决：**允许写 bootloader**，runbook 铁律 3 相应改写。

### 8.2 旁路由 DNS 上游

| 实现 | 处理方式 |
|---|---|
| nantayo | 预置 `files/etc/config/network`（lan/eth0 + `ipaddr 192.168.2.2/24` + `gateway 192.168.2.1`），**无 DNS 上游** |
| Cloud-N1 | **无 `files/` overlay**：什么都不预置，全靠装机后在 LuCI 里配 |
| 本分支（改造前） | 预置了 IP/网关/路由/DHCP，**漏了 DNS 上游** |
| 本分支（改造后） | `99-n1-custom` 注入 `noresolv=1` + `server=192.168.188.254` |

机理（run #30 rootfs 实证）：dnsmasq 的 `resolvfile=/tmp/resolv.conf.d/resolv.conf.auto` 由 netifd 从「带 DHCP/DNS 的接口」填充。单口旁路由的 lan 是 static、没有 WAN → 该文件恒为空 → 客户端虽拿到 N1 作 DNS，却**连国内域名都解析不了**。这条不会在「网关/DNS 指向 N1」的检查里暴露，必须单独 `nslookup` 验证（runbook 已加 7b 项）。

两个参考项目把这件事留给了用户，所以照抄它们不会发现这个坑；我们因为预置了整套旁路由形态，反而必须自己补齐。
