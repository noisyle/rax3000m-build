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
| **OpenWrt 官方 v25.12.7 `armsr/armv8`** | 与 RAX `main` 同源（tag、apk、manifest、Verify、体积闸可直接迁移）；官方 25.12 armsr 默认内核 6.12，与 flippy 6.12 同代；不引入 fork 漂移面 | ✅ **首选**（2026-12-25 由 v25.12.6 升到此版） |
| ImmortalWrt 25.12 钉 tag | 更接近 nantayo，本地化包多，`diy.sh` 可借；但 25.12 起转 apk、仍为 fork，若跟分支即违背可复现 | ⏸ 备选（功能丰富路线时） |
| Lean / coolsnowwolf + flippy 生态 | 与现役 N1 同生态、配置迁移省；但 master/feeds 不钉版、溯源件被删、opkg 旧线 | ❌ 仅借经验细节 |
| 现役 flippy R24.01.26 快照 | 2024-01 二进制，内核 5.15.148-flippy-87+o，无源码坐标 | ❌ 仅作回滚基线/配置对照 |

## 四、基座四元组（最终选择）

```text
rootfs:   openwrt/openwrt  v25.12.7  tag
target:   armsr / armv8 / generic
images:   tar.gz only
kernel:   ophub/kernel flippy 6.12.122（固定，auto_kernel=false）
packer:   ophub/amlogic-s9xxx-openwrt @54b80383（不用 @main）
amlogic:  ophub/luci-app-amlogic @27eb5fe5（26.12.2401）
board:    s905d
role:     旁路由，沿用单 eth0 现状
```

**打包器选 `amlogic-s9xxx-openwrt` 而非 `flippy-openwrt-actions`：** 前者对 OpenWrt 官方 / ImmortalWrt rootfs 支持描述更明确，参数化更清晰（`openwrt_path` / `openwrt_board` / `openwrt_kernel` / `auto_kernel` / `openwrt_files`），更适合"官方 rootfs + flippy 内核"组合；后者更贴近 Lean/flippy 生态，若走备选 ImmortalWrt 或延续 Lean 可再评估。

## 五、借鉴边界（工程纪律对照）

| 来源 | 借鉴项 | 必须加上的本项目纪律 |
|---|---|---|
| nantayo | 第三方包替换组织、`files/` overlay、旁路由轻量包集 | commit 钉版 + 断言 |
| Cloud-N1 | clone/feeds 重试、内核版本解析后固定、依赖冲突显式处理、构建记录保留策略 | 四元组全钉、溯源件全留、镜像 sha256 + 内核版本 + packer commit 写进 kit README、Verify、隐性依赖审计、U 盘先行 runbook |

## 六、两个参考项目与本项目工作流的关系

nantayo 只在"GitHub Actions 云编译骨架"层面更接近（基座同属 OpenWrt 生态、结构相同、旁路由/代理路线），工程纪律层面并不接近。Cloud-N1 版本管理更松，且主动删溯源件。

**结论：不切过去。** 只借局部做法，不替换现有工作流形态。N1 分支继续保留手动触发、钉版、强门禁、artifact-only 口径。nantayo 的每月定时只适合作上游漂移哨兵，对刻意钉版的项目价值低。

## 七、专项：`kmod-tcp-bbr` 兼容性三方对比（2026-12-11 源码核查）

### 风险机理（N1 两段式特有）

rootfs 编译期选 `kmod-tcp-bbr=y`，编出的 `tcp_bbr.ko` 属于官方 armsr 内核（25.12.7 = 6.12.122；定稿时 25.12.6 为 6.12.112）。但 packit 打包时按源码 `public_funcs` 会：

1. `tar --exclude="./lib/modules/*" -xzf "$OPWRT_ROOTFS_GZ"` —— rootfs 自带模块不进镜像；
2. `rm -rf ./lib/firmware/* ./lib/modules/*` —— 即使进镜像也清空；
3. 释放 `modules-${KERNEL_VERSION}.tar.gz`（flippy 内核包，本分支为 6.12.122）重建 `/lib/modules`。

因此**最终镜像里的 BBR 模块只来自 flippy 内核包，与 rootfs 是否勾选 kmod 无关**。若 flippy 6.12.122 未把 `tcp_bbr` 编进包（模块或 builtin），`tcp_congestion_control=bbr` 会 ENOENT。这是"声明 vs 实现"的典型分叉：`.config` 写了 `=y` 不等于最终镜像有模块。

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
| 结果 | 明确不用 | 薛定谔状态 | 闭环，但依赖 flippy 6.12.122 内核包确实含模块（.121 已实证，.122 由本轮构建断言复核） |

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
3. **不推荐 · 自建内核模块**：为 flippy 内核单独编 `tcp_bbr.ko` 补进内核包，违背「不自行维护内核」纪律，破坏四元组可复现性。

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
- 我们这边多了一层矛盾：packit 的 img **自带 U-Boot**（`u-boot-2015-phicomm-n1.bin` + `n1-u-boot.bin.sd.bin`，`write_uboot_to_disk`），整盘刷 img 必写；但宝盒安装是自己解包复制，写不写由参数决定。2026-12-12 复核上游后定为**两步法**（先不写，起不来再写），详见 §9.1/§9.3，runbook 铁律 3 已同步。

### 8.2 旁路由 DNS 上游

| 实现 | 处理方式 |
|---|---|
| nantayo | 预置 `files/etc/config/network`（lan/eth0 + `ipaddr 192.168.2.2/24` + `gateway 192.168.2.1`），**无 DNS 上游** |
| Cloud-N1 | **无 `files/` overlay**：什么都不预置，全靠装机后在 LuCI 里配 |
| 本分支（改造前） | 预置了 IP/网关/路由/DHCP，**漏了 DNS 上游** |
| 本分支（改造后） | `99-n1-custom` 注入 `noresolv=1` + `server=192.168.188.254` |

机理（run #30 rootfs 实证）：dnsmasq 的 `resolvfile=/tmp/resolv.conf.d/resolv.conf.auto` 由 netifd 从「带 DHCP/DNS 的接口」填充。单口旁路由的 lan 是 static、没有 WAN → 该文件恒为空 → 客户端虽拿到 N1 作 DNS，却**连国内域名都解析不了**。这条不会在「网关/DNS 指向 N1」的检查里暴露，必须单独 `nslookup` 验证（runbook 已加 7b 项）。

两个参考项目把这件事留给了用户，所以照抄它们不会发现这个坑；我们因为预置了整套旁路由形态，反而必须自己补齐。

## 九、专项：写 bootloader 的砖风险、运行期补 kmod（上游解法核查，2026-12-12）

背景：§八 之后仍挂着两个"能装但会疼"的问题——①宝盒写 bootloader 有变砖风险；②装好之后不能靠 `apk` 补内核模块。用户问其他项目怎么解决，故把上游源码/文档/产物元数据逐条挖了一遍。**结论：上游既没有消除这两个风险，也没有打算消除；它们的做法是「把风险挪到可选分支 + 提供回滚通道」，以及「根本不走包管理器」。**

### 9.1 写 bootloader：上游是「可选 + 先备份」，不是安装前置

| 证据 | 位置 | 事实 |
|---|---|---|
| 插件默认值 | `luci-app-amlogic/root/etc/config/amlogic` | `option amlogic_write_bootloader '0'` —— **上游默认不写** |
| 参数语义 | `root/usr/share/rpcd/ucode/luci.amlogic:149` `auto_write_bootloader()` | 空值或非 0 → `yes`；`0` → `no`。即配置成 `0` 时脚本收到 `no` |
| 装前备份 | `root/usr/sbin/openwrt-install-amlogic:224` | `dd if=/dev/$EMMC_NAME of=/root/BackupOldBootloader.img bs=1M count=4`，**仅当文件不存在时执行**（重复安装不会刷新备份） |
| 写/不写分支 | 同文件 `:430-469` | `AUTO_MAINLINE_UBOOT=yes` 才 `dd bs=1 count=444` + `bs=512 skip=1 seek=1`；`=no` 直接打印 `Did not change the original bootloader.` |
| 镜像自带 U-Boot | packit `public_funcs:1900` `write_uboot_to_disk()` | 打包时已把 `n1-u-boot.bin.sd.bin` 写进 img 的 1 扇区起 + MBR 前 444 字节。**整盘刷 img 必写；宝盒安装才有得选** |
| 上游冲突 | 英文 README「Automatically write bootloader: Recommended to enable」vs 默认值 `0` | 声明与实现不一致：嘴上推荐，出厂关掉 |

上游的"砖后救援"链条（`documents/README.cn.md`）：

- 10.6：`opkg upgrade` 不碰 kernel/kmod（标记保留）；装包失败时**强烈建议在编译时直接集成**。
- 10.8.1：装前用 `openwrt-ddbr` 全盘备份安卓系统，`/ddbr/BACKUP-arm-64-emmc.img.gz`。
- 10.8.2：黑屏/不进 U 盘 → USB Burning Tool + 短接点，擦 flash + 擦 bootloader 回安卓。
- 10.9：写了主线 u-boot 后极少数设备停在 `=>`，需 TTL 焊 5–10K 上拉/下拉电阻。**上游承认写 u-boot 有独立故障模式，且解法是硬件级。**

对我们的意义：

1. 我们原先预置 `amlogic_write_bootloader '1'` 是照抄 nantayo 的选择，不是上游默认；Cloud-N1 与上游一致保持 `0`。现已改为 `0`（见 §9.3）。
2. 「允许写」和「必须写」是两件事。现役 U-Boot 与 packit 同谱系（`u-boot-2015-phicomm-n1`），先不写、起不来再写，是一条**只用一次重启就能验伪**的路径；写坏了才是不可逆那一步。
3. 上游只备份主区 4MB（`bs=1M count=4`），不含 `boot0`/`boot1`；我们 runbook 额外要求 dump boot0/boot1 + sha256，覆盖比上游更全，这条不要退。
4. 无论写不写，TTL 与 ddbr 备份都在前置条件里——上游的救援链同样是"先有备份，再谈安装"。

### 9.2 运行期补 kmod：上游根本不走包管理器

产物元数据实证（run #30 rootfs，`lib/apk/db/installed`）：

```
P:kernel
V:6.12.112~352671a966232af16d8469d81bc0a99a-r1
--
P:kmod-tcp-bbr
V:6.12.112-r1
D:kernel=6.12.112~352671a966232af16d8469d81bc0a99a-r1
```

而镜像里真正运行的内核是 packit 注入的 `6.12.121-flippy-95+o`（`tcp_bbr.ko` 的 vermagic 原文：`vermagic=6.12.121-flippy-95+o SMP preempt mod_unload aarch64`）。三重错位：

1. **依赖钉死 kernel hash**：kmod 包依赖 `kernel=6.12.112~352671a9…-r1`，这个 hash 由本仓库 `.config` 决定；官方源按 `kmods/6.12.112-1-67e205f2…/` 分目录，hash 不同 → 跨源求解直接失败（`unsatisfiable constraints`）。
2. **版本错位**：apk 数据库认为内核是 6.12.112，实际跑 6.12.121-flippy。即使强行把官方 ko 塞进去，`/lib/modules/6.12.112/` 也不是 `uname -r` 会去找的路径。
3. **ABI 错位**：flippy 内核是自定义 config 编译，官方 ko 的 vermagic/符号 CRC 都对不上，`insmod` 会拒绝（`invalid module format`）。

上游的解法（`unifreq/openwrt_packit` 的 `files/openwrt-kernel`）：

```sh
kernel_list=("boot" "modules")        # amlogic 还多一个 dtb-amlogic
...
rm -rf /lib/modules/*
tar --no-same-owner -xf ${P4_PATH}/modules-${kernel_name}.tar.gz -C /lib/modules
```

即**内核三件套整包替换**：`boot-<ver>.tar.gz` → `/boot`、`dtb-amlogic-<ver>.tar.gz` → `/boot/dtb`、`modules-<ver>.tar.gz` → `rm -rf /lib/modules/*` 后全量解开。模块从来不是"装"进去的，是"跟着内核一起换"进去的。

配套事实：

- ophub 文档 10.6 原文：源里包的内核版本比本机新时安装会失败，**强烈建议编译时直接集成**；snapshot 下 kernel/kmod 被标记保留，`opkg upgrade` 不尝试升级。
- flippy `modules-6.12.121-flippy-95+o.tar.gz` 共 **2971 个 `.ko`**，自带 `modules.dep`/`modules.builtin`；`tun`、`wireguard`、`ntfs3`、`tcp_bbr`、`nf_tables`、`nft_ct`、`nft_nat`、`xt_NFQUEUE` 都在，`ext4`/`vfat`/`exfat`/`fuse`/`usb-storage`/`sd_mod` 是 builtin。也就是说常用能力**在镜像里已经齐了，缺的是"去查"，不是"去装"**。
- 生态里的另外两条路：官方/第三方固件自建**与固件同一次构建**的 kmod 源（hash 对得上，才能 `apk/opkg install`）；或 `CONFIG_ALL_KMODS=y` 全量编入（体积不可接受）。`--force-depends` 只是骗过求解器，加载仍会失败。

对我们的纪律（建议写入 runbook）：

1. 运行期缺模块，先 `find /lib/modules/$(uname -r) -name '<name>.ko*'`，再 `grep <name> /lib/modules/$(uname -r)/modules.builtin`；有就 `modprobe`，没有才是真缺。
2. 真缺 → 换含该模块的 flippy 内核 tag（整包升级），或自编同版本内核+模块；不要在设备上 `apk add kmod-*`。
3. 构建期 `.config` 里的 `kmod-*` 也不要当成"模块供给"：packit 会 `rm -rf ./lib/modules/*` 再注入 flippy 模块，烤进去的 `.ko` 全被丢掉，apk 记录却还留着 → `apk fix`/`apk upgrade` 可能把官方 6.12.112 的 ko 重新写回 `/lib/modules/6.12.112/`，凭空造出一个"旧模块目录"。这是比缺模块更隐蔽的坑。

### 9.2.1 2026-12-25 变化：两套内核变成同点版本

rootfs 升到 25.12.7 后，rootfs 自带内核与注入的 flippy 同为 `6.12.122`：apk 数据库里的 `kernel` 包版本从 `6.12.112~<hash>-r1` 变为 `6.12.122~<hash>-r1`，与运行内核 `6.12.122-flippy-…` 只差 vermagic 后缀。对 §9.2 三条错位的影响：

- **第 2 条「版本错位」消失**：`/lib/modules/6.12.122/` 正是 `uname -r` 会去找的目录；
- **第 1 条「依赖钉死 kernel hash」仍在**（hash 由 `.config` 决定，与官方 kmods 目录的 hash 不同）；
- **第 3 条「ABI 错位」仍在**（官方 ko 的 vermagic 没有 `-flippy` 后缀，`insmod` 照样拒绝），但它末尾说的「凭空造出一个旧模块目录」变成了**写回同名目录、与 flippy 模块混放**——更隐蔽，故障现象从"多一个没用的目录"变成"同名文件被覆盖/混装"。

结论不变：**运行期仍然不要 `apk add kmod-*`**，缺模块走「整包换内核」。

补充一条 2026-12-25 的实测（纠正 §9.3 旧推断）：官方 armsr **确实**发布 kmod —— `downloads.openwrt.org/releases/25.12.7/targets/armsr/armv8/kmods/6.12.122-1-a239bdf48854e0057928df5473b82f3c/` 里就有 `kmod-tcp-bbr-6.12.122-r1.apk`（`Depends: kernel=6.12.122~a239bdf48854e0057928df5473b82f3c-r1`）。但这恰好演示了两条错位怎么咬人：**ABI hash 是 `a239bdf4…`（官方 CI 构建），本仓库自建 rootfs 记录的是另一个 hash**（run #30 时为 `352671a9…`），依赖求解直接失败；强行 `--allow-untrusted` 装进去，`tcp_bbr.ko` 的 vermagic 也不带 `-flippy`，`insmod` 报 `invalid module format`。所以纪律不变，只是理由从「源里没有」改成「源里有但装不上」。

### 9.3 处置（2026-12-12 已定）

- `amlogic_write_bootloader` 由 `1` 改为 **`0`**：先不写装 eMMC，起不来再改 `1` 重装（两步法）。已同步 `files/etc/config/amlogic`、runbook 铁律 3 与阶段三、kit README、`n1-build-design.md`。
- runbook 新增「阶段四：运行期纪律」：禁止 `apk add kmod-*`、禁止全量 `apk upgrade`、缺模块先 `find`/`grep modules.builtin` 再 `modprobe`、内核升级只走三件套整包。
- 仍待实机验证：U 盘启动（本轮改动不影响）、eMMC 两步法第一步的实际启动结果。
