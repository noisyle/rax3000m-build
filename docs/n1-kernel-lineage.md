# N1 内核谱系与打包器原理（2026-12-11 调研）

> 本文澄清三个容易混淆的问题："内核最新版本"的几个层次、官方为何不追主线、flippy 内核改了什么。
> 结论已落实到 `n1-build-design.md` 的基座四元组。本文只记录依据与推理，无构建动作。

## 一、"最新版本"的三个层次

| 层次 | 含义 | OpenWrt 25.12 的做法 |
|---|---|---|
| 主线版本 | Linux 7.3 / 7.4（开发中，非 LTS） | **不跟随**；主线 7.3/7.4 仍在各 target 移植阶段 |
| LTS 系列 | 6.18（支持至 2028-12）、6.12（支持至 2028-12）、6.6 | **锁定 6.12**；25.12 发布时选定，整个系列生命周期不换 |
| LTS 内点版本 | 6.12.112 → 6.12.122 | **跟随**；通过 service release 批量吸收 |

官方 25.12.6（2026-10-19 发布）的发布说明明确写：

> Linux kernel: update from 6.12.94 to 6.12.112, pulling in the upstream 6.12.95 through 6.12.112 stable releases, which fix multiple security vulnerabilities.

25.12.7（2026-12-21 发布）测试期论坛帖列的是 `Linux 6.12.121`，**最终发布版落到 6.12.122**（源码 `target/linux/generic/kernel-6.12` 实证：`LINUX_VERSION-6.12 = .122`），另含 `mac80211 from 6.18.67`。

**因此"官方不跟随最新内核"只在 LTS 系列层面成立**，点版本层面官方一直在跟。

## 二、为什么不追主线或换 6.18

1. **LTS 周期**：6.12 LTS 支持到 2028-12，稳定性优先。
2. **适配成本**：换内核大版本要把全部 target 的补丁、设备树、驱动适配重做一遍。
3. **kmod ABI**：ABI 哈希决定第三方 kmod 能否安装。`main` 文档有实证——官方 ABI `f0a7348f` ≠ 自建 ABI `0b9832e8`。大版本切换会让 PassWall 一类外部包全部失效。
4. **维护资源收缩**：OpenWrt 2026-12-08 宣布只对最新稳定版与主开发分支提供安全支持，旧版无过渡期。
5. **替代路径是 backport**：25.12.7 把 mac80211 从 6.18.67 回移植到 6.12 基座，而不是换基座。

## 三、6.12.120 / 121 / 122 的差别

三者都是 6.12 LTS 的连续点版本，没有面向 N1 的新功能，差别是上游 stable 回移植的修复批次：

| 版本 | 发布 | 主要内容 |
|---|---|---|
| 6.12.120 | 2026-11-30 | netfilter `nft_ct` expectation 系列修复、TCP `unhashed_state`、cpufreq boost、bootconfig、9p |
| 6.12.121 | 2026-12-06 | **folio refcount / `mmu_gather` 提前 flush 安全修复**、回退一个 hugetlb 重构、nvme-tcp TLS 记录处理、gpiolib 标签泄漏 |
| 6.12.122 | 2026-12-14 | **CoW 前刷旧 TLB（`mm: flush stale TLB entries before installing a CoW'ed folio`）、`mmu_gather` 在 UP 上也延迟 rmap 移除**（121 修复线的续篇）、netfilter conntrack / nftables 一批、`ipv6: Implement limits on extension header parsing`、stmmac / xfrm / io_uring / Bluetooth 若干；共 591 个提交 |

选 122 的理由有两条：① 25.12.7 自带的就是它（rootfs 与 flippy 同点，模块目录一致）；② 它承接 121 的 **CVE-2026-143556**（High，CVSS 7.0）修复线：

- 121 引入：`mm/mmu_gather: flush pending references early before the folio limit`
- 122 续修：`mm: flush stale TLB entries before installing a CoW'ed folio`、`mm/mmu_gather: delay rmap removal on UP as well`
- 问题：大规模映射拆除（如 `MADV_DONTNEED`）时 folio 引用跨 VMA 延迟释放，页面故障重引同一 folio，引用计数堆积甚至溢出；CoW 路径上旧 TLB 条目还会让已失效映射被短暂命中。
- 对 N1 旁路由的实际触发面很小（日常转发不做这类内存映射操作），但既然钉一个版本，没有理由明知新点修了 High 级问题还选旧的。

**回退路径**：122 若出现 N1 专属异常，改 `KERNEL_VER`（镜像名断言与 packer 参数同源，一处改动）为 `6.12.121` 即可，rootfs 不用重编——打包器会替换 `/lib/modules`。回退序列：122 → 121 → 120。⚠️ 注意 rootfs 若停在 25.12.7（自带 6.12.122），回退内核会让两套模块跨点；模块仍由打包器整包注入，功能可用，但 build-info 里会留下「rootfs .122 / 运行 .121」的记录。

## 四、flippy 内核的来源与修改（重点纠偏）

**flippy 内核不是从 OpenWrt 25.12.7 的源码派生的。** 二者是同源兄弟：

```text
kernel.org Linux 6.12.122 stable（2026-12-14）
  ├─ OpenWrt 25.12.7（2026-12-21 发布，内核 6.12.122）
  └─ unifreq/linux-6.12.y（flippy）→ ophub/kernel kernel_flippy 6.12.122
```

- `unifreq/linux-6.12.y` 的源码树是标准 Linux 内核树，最新提交直接叫 `up to 6.12.122`、`up to 6.12.121`——跟踪的是 **kernel.org 上游 stable**，不是 OpenWrt 源码。
- ophub/kernel README 明确：`kernel_flippy` 是 flippy 制作分享的"稳定版主线内核"，源码来自 unifreq 仓库，适用 Amlogic / Allwinner / Rockchip 盒子。
- 6.12.122 是上游 LTS 正式版本（2026-12-14），不是 OpenWrt 测试版。OpenWrt 25.12.7 跟到同一个点，属同源同步而非派生。

**flippy 树在上游基础上加的内容**（据 `unifreq/linux-6.12.y` 近期提交）：

| 类别 | 实例 |
|---|---|
| 盒子生态 WiFi 驱动 | SmartChip S9082C SDIO WiFi 驱动 v1.0.1 引入，v1.1.1 修 TX FIFO 死锁（SDIO_HISR_AVAL 中断缺失导致 `alloc xmitbuf fail`），加分级 TX 轮询退避 |
| 交换芯片支持 | Realtek RTL8367B / RTL8365MB 的 LED 指示模式配置、DSA 驱动与 dt-bindings |
| 开发板 DTS 修复 | Radxa E54C 的 256MB CMA、Type-C USB、RJ45 LED 定义 |
| 编译配置 | ophub `kernel-config` 按盒子需要开启更多支持选项；`kernel_beta` 支持第三方驱动补丁，`kernel_flippy` 走保守路线 |

这些是"让电视盒子跑起来"的板级适配，**不涉及内核核心调度/网络栈改造**；安全修复来自上游 stable 合入，flippy 只是传递者。

## 五、为什么需要打包器

官方 `armsr/armv8/generic` 只产出 `rootfs.tar.gz`，不含：

- S905D 的 device tree
- 适配 Amlogic 的 U-Boot
- 能在 N1 启动的内核及模块
- eMMC / USB 启动所需分区表与引导区

`ophub/amlogic-s9xxx-openwrt` 的 `remake` 就是补这一层：

1. 从 `ophub/kernel` 下载内核三件套 `boot-*.tar.gz` / `dtb-*.tar.gz` / `modules-*.tar.gz`。
2. **先删除 rootfs 自带 `/lib/modules/*`，再注入 `modules-6.12.122.tar.gz`**（25.12.7 起 rootfs 自带也是 6.12.122，目录同名，这一步从"清理旧点版本"变成"清理同名目录"，仍然是必需的）。
3. 拼 bootfs（内核 + dtb + U-Boot 脚本）与 rootfs 为完整镜像，分区由 `-s 384/2048` 控制。
4. 按 `-b s905d` 选设备参数，注入默认 IP、builder 签名。
5. 输出 `openwrt_xxx.img.gz`。

血统上由 `unifreq/openwrt_packit` 发展而来，是盒子社区事实标准。

## 六、RAX / K2P 有类似的东西吗

**没有等价物，但有三层功能对照：**

| 层 | N1（规划） | RAX `main` | K2P |
|---|---|---|---|
| 适配时机 | 打包器运行时 | 构建前 | 构建前 |
| 做法 | `-b s905d` + 外挂内核/dtb | 官方 target 已含设备定义 + `.config` + `files/` overlay | 官方 target 含设备定义 + 直接覆盖源码树 DTS 适配 breed 布局 |
| 镜像产出 | 打包器出 `img.gz` | OpenWrt `make` 直出 `.itb` 四件套 | OpenWrt `make` 直出 `sysupgrade.bin` |
| 归档整理 | build-info + kit | Flash-NAND kit 收集（复制官方产物 + manifest/sha256/体积闸） | 直接上传 `bin/targets/ramips/mt7621/` 全目录 |

关键区别：

- RAX/K2P 的设备定义、DTS、分区布局都在 OpenWrt 源码树内（mediatek/filogic、ramips/mt7621），`make` 出来就是可刷镜像，无需二次封装。
- RAX 的 kit 收集只做归档与自检，**不改动镜像内容与格式**。
- K2P 的 DTS override 是构建前适配，与打包器在时机上相反。

一句话：**N1 需要打包器是因为官方只给通用 rootfs；RAX/K2P 不需要是因为官方 target 把设备做到位了。** 内核点版本方面，2026-12-25 起三条线第一次落在同一个点：N1 注入 flippy `6.12.122`、RAX 闭源栈 v25.12.7（`10a032bd`）为 `6.12.122`、K2P 官方 25.12.7 也是 `6.12.122`。此前 N1 曾领先（flippy .121 vs 官方 .112）。
