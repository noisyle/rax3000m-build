# N1 旁路由固件编译设计（n1-s905d-minimal 分支）

> 本分支为斐讯 N1（S905D）旁路由固件的**工程记录与编译基线**，2026-12-11 从 `main` 切出。
> 基座为 OpenWrt 官方 **v25.12.7** 的 `armsr/armv8/generic` rootfs，内核由 `ophub` 打包器注入 flippy 6.12.122。
> （2026-12-25 四源同步升级；此前定稿为 25.12.6 + 6.12.121 + packer `57230c29` + 宝盒 26.11.2801。）
> 目标：继承 `main` 的工程纪律（钉版、Verify、溯源、体积门禁），以相对轻量包集换旁路由可用性；
> 代理方案 2026-12-14 定稿（PassWall+xray，照抄 RAX 阶段 2），详见 `n1-proxy-options.md`。
> 本文件是设计定稿；现状调研见 `n1-current-state.md`，参考项目对比见 `n1-project-comparison.md`，刷机纪律见 `n1-flash-runbook.md`。

## 用户五项确认（2026-12-11）

| # | 决策项 | 结论 |
|---|---|---|
| 1 | 设备角色 | **旁路由**，单 eth0，沿用现役拓扑（N1 `192.168.188.1`，上游主路由 `.254`） |
| 2 | 基座 | **跟随官方 OpenWrt 25.12**，不跟 fork 分支 |
| 3 | 包集 | **相对轻量**（N1 存储充足，不照搬 RAX/K2P 的极度精简）；仅引入必要、有明显收益、或无法在线安装的依赖。2026-12-14 补充：代理依赖按 RAX 阶段 2 配方烤入 |
| 4 | 晶晨宝盒在线升级 | **暂不考虑**（现役设备从未使用） |
| 5 | 分支形态 | **单独建立分支**，保留工程记录；分支名 `n1-s905d-minimal` |

## 为什么 N1 是两段式（与 RAX / K2P 的根本差异）

| 环节 | RAX3000M / K2P | N1（本分支） |
|---|---|---|
| 官方 target | `mediatek/filogic` / `ramips/mt7621`，设备定义完整 | `armsr/armv8/generic`，面向 Arm SystemReady（EFI）通用机器 |
| `make` 产物 | 直接产出可刷镜像（`.itb` / `.bin`） | 只产出 `*-rootfs.tar.gz`（纯 rootfs） |
| 设备内核与引导 | 官方源码树内含设备 DTS / 分区布局 | 官方不提供 S905D 的 dtb、U-Boot、分区布局 |
| 是否需要二次封装 | 否（buildroot 一步到位） | **是**——需要打包器注入盒子内核、dtb、U-Boot、分区布局 |

官方 `armsr` 只给 userspace。N1 是电视盒子而非 EFI 机器，必须用社区维护的、带盒子驱动与 DTS 的内核，再由打包器把 rootfs 与内核三件套缝合成可写镜像。因此"基座"在 N1 链路上是**四元组**（rootfs / 内核 / 打包器 / 宝盒），缺一不可复现。

## 基座四元组（精确钉版）

| 层 | 选择 | 钉版口径 |
|---|---|---|
| rootfs | `openwrt/openwrt` tag `v25.12.7` | clone 后记录 `git rev-parse HEAD` |
| target | `armsr / armv8 / generic` | 只出 `rootfs.tar.gz`，不出EFI/磁盘镜像 |
| 内核 | `ophub/kernel` `kernel_flippy` 的 `6.12.122.tar.gz` | 固定版本，`auto_kernel: false`；源码树 `unifreq/linux-6.12.y` |
| 打包器 | `ophub/amlogic-s9xxx-openwrt` | 钉 commit `54b803834d7648a971aacfc16ecb34c6f5c0ba09`（2026-12-25 main） |
| 宝盒 | `ophub/luci-app-amlogic` | 钉 commit `27eb5fe501e1607b7725aa6ffe38fb9597a92b1f`（26.12.2401，JS 变体） |
| Actions | `actions/checkout@v4`、`actions/upload-artifact@v4` | 钉大版本 tag，不用 `@main` |

**内核版本核对（2026-12-25 起）：** 官方 v25.12.7 的 armsr 内核是 `6.12.122`，注入的 flippy 也是 `6.12.122` —— **同点版本、目录同名**。所以「先 `rm -rf /lib/modules/*` 再注入」是唯一保证，不能靠版本号差异区分两套模块（旧版 25.12.6 是 6.12.112 vs flippy 6.12.121，天然两个目录）。Verify 重点是确认最终镜像 `/lib/modules/6.12.122/` 存在、`tcp_bbr.ko` 在位。

**为什么跟到 6.12.122：** 除 25.12.7 自带（官方 25.12.6 是 6.12.112，跳过了 .113–.121 一整段），也把 6.12.122 的 stable 例行修复带上：`mm: flush stale TLB entries before installing a CoW'ed folio`、`mm/mmu_gather: delay rmap removal on UP as well`（承接 6.12.121 的 CVE-2026-143556 修复线）、netfilter conntrack / nftables 一批、`ipv6: Implement limits on extension header parsing`、stmmac / xfrm / io_uring 若干（2026-12-14 发布，591 个提交）。回退位依次为 `6.12.121` → `6.12.120`。N1 内核与 rootfs 构建解耦，单独改内核版本**不需要重编 rootfs**；但改了内核点版本就必须同步 `KERNEL_VER`，否则 rootfs 自带模块与注入模块跨点。详见 `n1-kernel-lineage.md`。

### 基座版本史

| 定稿日 | rootfs | 内核 | 打包器 | 宝盒 | 变更动因 |
|---|---|---|---|---|---|
| 2026-12-11 | `v25.12.6` | `6.12.121` | `57230c29` | 26.11.2801 | 首次定稿；run #30 唯一一次真实构建 |
| 2026-12-25 | `v25.12.7` | `6.12.122` | `54b80383` | 26.12.2401 | uhttpd `/ubus` 未认证 RCE（GHSA-788h-w5m4-j5xv，CVSS 9.8）修复随 25.12.7 发布；内核与 rootfs 对齐同点；打包器/宝盒顺带跟上当日最新。因 N1 固件此前从未实机刷入，四源一次到位、同一轮验证 |

## Workflow 骨架（已落地于 `.github/workflows/build.yml`，2026-12-11）

```text
workflow_dispatch（仅手动）
  → concurrency 防并发
  → ubuntu-24.04 + 清盘 + apt 重试
  → clone v25.12.7（记录 commit）
  → feeds update/install -a（本阶段无第三方 feed）
  → clone ophub/luci-app-amlogic@AMLOGIC_REF 到 package/（官方 feed 无此包）
  → cp .config + files/ overlay
  → make defconfig + 正向/负向 Verify（含 uhttpd 93b05e0b / 内核 .122 基座锚）
  → make download（清 <1KB 残件）
  → make -j（排除 -targz- 后取唯一 rootfs，归一化为 packer-input/rootfs.tar.gz）
  → ophub packer（钉 commit，s905d，6.12.122，auto_kernel=false）
  → Verify img.gz（非空 + gzip -t + 镜像名含 s905d/k6.12.122 + sha256）
  → 收集 manifest / sha256sums / config.buildinfo / feeds.buildinfo
  → 生成 n1-flash-kit（build-info.txt / README / kit-sha256sums.txt）
  → upload-artifact@v4
```

> 落地时相对本规划的三处修正：
> ① **rootfs 产物两份（run #28 + #29 双次实证）**：v25.12 起同目录产出两份 targz（24.10 只有第一份）——
> `openwrt-armsr-armv8-generic-rootfs.tar.gz`（经典版，4.3MB）与 `openwrt-armsr-armv8-generic-targz-rootfs.tar.gz`（25.12 新增设备级版，5.6MB，按 `DEVICE_generic` 包集多带 ~69 个 kmod 与 `modules.d` 条目）。
> **关键：本地编译的产物名不含版本段**（我们没传 `VERSION_NUMBER`；官方下载目录里的 `openwrt-25.12.7-...` 是发布流水线带版本的结果）。run #29 曾按官方名硬编码，直接「目标级 rootfs 缺失」。
> 故改为：glob 后**排除 `*-targz-rootfs.tar.gz`，要求恰好余 1 份**，再把它归一化为 `packer-input/rootfs.tar.gz` 喂 packer（packer 侧 `head -n 1` 只剩一个候选，命名再变也不影响）；
> ② packer 产物在 `$PACKAGED_OUTPUTPATH`（action 缓存目录，非 workspace），Verify/收集均从该变量取；
> ③ `openwrt_path` 随之从 glob 改为精确路径（`packer-input/rootfs.tar.gz`）。

> **首次推送修复（2026-12-11，提交 `a7910f1` / `71a4d8d`）：**
> ① 依赖清单禁用 `distutils`——Ubuntu 24.04 的 Python 3.12 已移除该包，改用 `python3-setuptools`（对齐 main/k2p），并给 apt update/install 加三次重试；
> ② `build-info.txt` 原用 heredoc，正文顶格与 `run: |` 的 10 空格 block 冲突，触发 `Invalid workflow file`（run #27 实证）；改用 `{ echo ...; } > file` 逐行写。
> **纪律：workflow 改动推送前必须用真正的 YAML 解析器校验**（`pip install --target /tmp/yamlcheck pyyaml` 后 `yaml.safe_load()`）。`bash -n` 只验 shell 语法，验不出 YAML 结构——上述两个 bug 曾在本地潜伏整个落地期，首次推远端才暴露。PyYAML 1.1 把 `on` 读成布尔 `True` 是本地解析器差异，不影响 GitHub（YAML 1.2）。
>
> **触发方式：** main 与 n1 的 `build.yml` 均为 `workflow_dispatch` only。首次新建分支推送时 GitHub 会因 branch creation 自动跑一次（run #27），此后普通 push 不触发。测试构建须在 Actions 页手动 Run workflow，且弹窗「Use workflow from」默认 `main`——**必须切到 `n1-s905d-minimal`**，否则执行的是 RAX 的 workflow。run-name 会显示「Build n1-s905d-minimal · run #N」以区分。

打包步骤关键参数：

```yaml
- uses: ophub/amlogic-s9xxx-openwrt@54b803834d7648a971aacfc16ecb34c6f5c0ba09
  with:
    openwrt_path: packer-input/rootfs.tar.gz   # 编译步归一化的固定路径
    openwrt_board: s905d
    kernel_repo: ophub/kernel
    kernel_usage: flippy
    openwrt_kernel: ${{ env.KERNEL_VER }}      # = 6.12.122，单一来源防漂移
    auto_kernel: false
    openwrt_ip: 192.168.188.1
    openwrt_size: 384/2048
    builder_name: n1min
```

- `openwrt_kernel` 取 `${{ env.KERNEL_VER }}`：镜像名断言 `k${KERNEL_VER}` 也用同一变量，改内核只需改 env 一处（2026-12-25 起的写法）。
- `openwrt_size: 384/2048`：N1 eMMC 空间充裕，给代理/日志留余量；更保守可改 `384/1536`。
- **不传 `openwrt_files`**：overlay 已在 `openwrt/files/` 完成，避免双重覆盖。
- **烤 `luci-app-amlogic`（2026-12-12 决策变更）**：原按「无在线升级需求」排除，实测官方 armsr rootfs 不含任何 eMMC 安装工具，只靠 U 盘无法落地 → 改为烤入作为唯一安装/备份/恢复入口，同时用户授权**允许写 bootloader**。官方 feed 无此包，workflow 用 `AMLOGIC_REF` 钉 commit 克隆到 `package/`（必须早于 `make defconfig`，否则依赖解析不到）。实测 `git fetch --depth 1 origin <sha>` 可用，插件 `PKG_VERSION=26.12.2401`（PKG_RELEASE=2 → JS 变体，匹配 25.12 的 JS LuCI；2026-12-25 由 26.11.2801 升级，目录结构与 PKG_RELEASE 口径未变）。
  - 15 项依赖已在官方 25.12.6 源逐一核实存在；2026-12-25 升 25.12.7 后**按 release 索引逐项复查全在**（target feed 7：block-mount/fdisk/losetup/lsblk/blkid/uuidgen/e2fsprogs；packages feed 7：bash/curl/jq/pv/parted/dosfstools/perl；base feed 1：rpcd-mod-ucode），构建期仍由 Verify 的 `luci-app-amlogic` 依赖硬断言兜底。清单：bash/curl/block-mount(target feed)/fdisk/losetup/lsblk/blkid/rpcd-mod-ucode/jq/pv/parted/uuidgen/dosfstools/e2fsprogs/perl。
  - **`amlogic_shared_fstype` 必须是 `btrfs`**：packit 的 `mk_s905d_n1.sh` 用 btrfs + `compress=zstd` 建 rootfs，参考仓库写的 `ext4` 与其自身实际不符（声明 vs 实现）。
  - 插件运行前提由打包器满足：packer 会在镜像内写 `/etc/flippy-openwrt-release`（`PLATFORM=amlogic / SOC=s905d / BOARD=n1`），插件白名单含 `amlogic`；run #30 镜像内已实证存在该文件。
  - 在线升级**刻意不可用**：`amlogic_firmware_tag` 设为永不命中的关键字，避免误把 ophub/flippy 通用镜像升级上来。

## Layer 0 `.config` 基线（Layer 1 代理见下节）

```text
CONFIG_TARGET_armsr=y
CONFIG_TARGET_armsr_armv8=y
CONFIG_TARGET_armsr_armv8_DEVICE_generic=y
CONFIG_TARGET_ROOTFS_TARGZ=y

CONFIG_TARGET_ROOTFS_INITRAMFS=n
CONFIG_TARGET_ROOTFS_SQUASHFS=n
CONFIG_TARGET_ROOTFS_EXT4FS=n
CONFIG_TARGET_ROOTFS_CPIOGZ=n

CONFIG_USE_APK=y
CONFIG_PACKAGE_luci=y
CONFIG_PACKAGE_dnsmasq-full=y
CONFIG_PACKAGE_chrony=y
CONFIG_PACKAGE_kmod-tcp-bbr=y
```

| 包 | 理由 |
|---|---|
| `luci` | 重刷后仍有 Web 恢复路径 |
| `dnsmasq-full` | nftset 支持，现役 DNS 链底座 |
| `chrony` | 替代 busybox sysntpd，iburst + 平滑驯服，TLS 证书校验前提 |
| `kmod-tcp-bbr` | VLESS/Vision 类 TCP 代理收益明显、成本极低；若改纯 UDP/eBPF 再撤。⚠️ 打包器会丢弃 rootfs 自带模块，最终 BBR 取决于 flippy 6.12.122 内核包——run #30 已实证 6.12.121 包含 `tcp_bbr.ko`，6.12.122 由本轮构建的镜像扫描断言复核（缺失只告警，退路见 `n1-project-comparison.md` §七） |
| `luci-app-amlogic` + `luci-i18n-amlogic-zh-cn` | eMMC 安装/备份/恢复的唯一入口（官方 armsr rootfs 无安装工具）。三个参考实现（flippy 原版、nantayo、Cloud-N1）全部以该插件为安装入口，nantayo 更显式 `amlogic_write_bootloader '1'`。来源与依赖见上节 |

**明确不烤：** docker/podman/samba/dae/ssr-plus、geo 数据、代理核心（详见 Layer 1）。
USB 存储 / 无线 / LED 驱动无需在 `.config` 处理——flippy 6.12.122 内核整包已含全部 .ko
（37 种 USB 网卡、brcmfmac、openvfd 等），打包器清空 rootfs 模块后整包注入；用户已确认
保持单口旁路由（不启用 USB 网卡 / AP6255），前面板仅 PHICOMM 单色指示灯、无可编程屏
（2026-12-14 实测确认），故不引入任何 LED 驱动。有效控制层是运行期 `modules.d` 加载清单。

## Layer 1：PassWall 代理（2026-12-14 定稿）

照抄 RAX `main` 阶段 2 实机验证配方（完整取舍与隐性依赖审计见 `n1-proxy-options.md`）：

```text
CONFIG_PACKAGE_luci-app-passwall=y
CONFIG_PACKAGE_luci-i18n-passwall-zh-cn=y
CONFIG_PACKAGE_luci-app-passwall_Nftables_Transparent_Proxy=y
CONFIG_PACKAGE_unzip=y
CONFIG_PACKAGE_ip-full=y
CONFIG_PACKAGE_ca-certificates=y
# INCLUDE_ 16 项 + Iptables_TP 全钉 not set
```

- **供料**：`build.yml` 的 Setup feeds 步追加两个钉版 feed（scoped）——
  `passwall_packages@1ad2270`（chinadns-ng/dns2socks/tcping/ipt2socks，官方源无）、
  `passwall_luci@7b42a315`（app + i18n，26.12.1-1）。unzip/ip-full/ca-certificates 官方源。
- **app 烤入理由**：LuCI 软件页对第三方签名 apk 拒装（UNTRUSTED signature，无
  `--allow-untrusted` 开关），app 是重刷恢复路径唯一无法页面化步骤。
- **unzip 烤入理由**：App Update 解 xray zip 唯一工具（api.lua 硬探测，busybox 无 applet）。
- **ip-full 烤入理由**：app 的 `LUCI_DEPENDS` 含 `+ip-full`，不显式选则与 ip-tiny world 冲突。
- **INCLUDE_ 16 项钉 off**：aarch64 上 SingBox/Xray 等 default y 会 select 官方核心包
  （拖 kmod-inet-diag 死路）+ 数 MB 组件。Verify 逐项断言。
- **geo/核心不烤**：geo 静态快照会静默过时（软件页官方源直装）；核心走 App Update 页。
- **首启预置**：新增 `files/etc/uci-defaults/zz-n1-passwall`（geo 源 jsdelivr + 每日 4:00），
  `zz-` 前缀保证在 passwall 自带 uci-defaults 之后执行。
- **Verify 门禁**：app/i18n/Nftables_TP/unzip/ip-full/ca-certificates 正检、16 项 INCLUDE_ off、
  ipt2socks 在位、geo/核心/容器负检、Iptables_TP 回填检测。

## 旁路由首启预置 `files/etc/uci-defaults/99-n1-custom`

1. `network.lan`：静态 `192.168.188.1/24`，`device=br-lan`，br-lan 只含 `eth0`。
2. 不创建 WAN，`eth0` 不跑 DHCP client。
3. `ip_forward=1`；firewall LAN → LAN forward ACCEPT（OpenWrt 默认只放 LAN→WAN，这是现役旁路由关键）。
4. `dhcp.lan`：启用，地址池 `192.168.188.2–101`，12h；**不写 `dhcp_option=3`**，下发网关 = N1 自身。
5. DNS：dnsmasq 监听 53；**注入兜底上游 `192.168.188.254` + `noresolv=1`**。原因（run #30 rootfs 实证）：单口旁路由无 WAN，dnsmasq 的 `resolvfile=/tmp/resolv.conf.d/resolv.conf.auto` 由 netifd 从「带 DHCP/DNS 的接口」填充，lan 是 static → 该文件恒空 → 不写这两行则客户端拿到 N1 作 DNS 却**全域名解析失败**（连国内域名都不行）。Layer 1 定稿后由 PassWall 接管 conf-dir 分流，`zz-n1-passwall` 预置 geo 更新，不改这一处兜底上游。
6. 默认路由：`192.168.188.254` 写入 `/etc/config/network` 的 route 段；沿用现役两条额外内网静态路由（脱敏，网段与下一跳按实机填）。
7. apk 源切清华镜像（`/etc/apk/repositories.d/distfeeds.list`）。
8. 时区 `Asia/Shanghai`，chrony 多源 + iburst。
9. `files/etc/config/amlogic`：预置 `amlogic_write_bootloader=0`（两步法：先不写，起不来再写；上游默认亦为 0）、`shared_fstype=btrfs`、`kernel_tags=kernel_flippy/kernel_branch=6.12`，并把 `firmware_repo` 指到本仓库、tag 关键字设为永不命中（在线升级刻意关闭）。
10. 注释说明：现役 `/etc/config/{network,dhcp,firewall}` 只作对照，不整文件导入。

## 产物 kit：`n1-flash-kit/`

```text
openwrt-n1-s905d-<date>.img.gz
openwrt-armsr-armv8-generic-rootfs.tar.gz   # 经典 rootfs（本地产物名不带版本段；非 -targz- 设备级）
manifest / sha256sums / config.buildinfo / feeds.buildinfo
build-info.txt / kit-sha256sums.txt / README.md
```

`build-info.txt` 必须含：OpenWrt tag + commit、feeds commit、rootfs 自带内核版本（25.12.7 = 6.12.122）、注入内核版本（6.12.122）+ kernel release tag、uhttpd 包版本（供应链锚）、packer commit、宝盒版本/commit、action 版本/SHA、`openwrt_size`、`builder_name`、镜像 sha256。

**Verify 门禁：**

- 目标三符号 `CONFIG_TARGET_armsr(_armv8/_DEVICE_generic)=y`
- `CONFIG_TARGET_ROOTFS_TARGZ=y`、`CONFIG_PACKAGE_luci/dnsmasq-full/chrony=y`、`USE_APK=y`
- **基座锚（2026-12-25 起，口径对齐 RAX main / K2P）**：源码树 `package/network/services/uhttpd/Makefile` 的 `PKG_SOURCE_VERSION:=93b05e0b…`（`/ubus` 未认证 RCE GHSA-788h-w5m4-j5xv 的修复）与 `target/linux/generic/kernel-6.12` 的 `LINUX_VERSION-6.12 = .122`，逐字断言——基座 tag 一旦被回退，1 分钟内红灯，而不是等实机才发现漏洞版 uhttpd 又回来了
- **正向门禁**：`luci-app-amlogic` + `luci-i18n-amlogic-zh-cn` 必须烤入，且 15 项安装依赖（parted/e2fsprogs/dosfstools/fdisk/losetup/lsblk/pv/uuidgen/jq/curl/bash/blkid/block-mount…）逐个断言 `=y`——缺任一都会让「安装到 eMMC」在实机失败
- `img.gz` 非空 + `gzip -t`
- kit 实体文件 sha256 自洽
- 正向门禁（2026-12-14 起）：passwall app/i18n/Nftables_TP/unzip/ip-full/ca-certificates 必须烤入，16 项 INCLUDE_ 必须 off，ipt2socks 必须在位；负向门禁：geo / 核心 / 容器不烤（`luci-app-amlogic` 与 passwall 均为正向必检）
- **BBR 模块**：软断言改为**扫镜像本体**——`gzip -dc *.img.gz | grep -a -q 'tcp_bbr\.ko'`（ext4 目录项与 `modules.dep`/`modules.builtin` 均明文存模块名）。命中即通过（模块或内建两者 BBR 均可用），缺失只 `::warning::` 不阻断。
  > run #30 教训：原实现断言 `/opt/kernel/modules-6.12.121.tar.gz`，是**三重猜测全错**——remake 的 `kernel_path` 是 `${action_path}/make-openwrt/kernel`（非 `/opt/kernel`）、模块包名带 `-flippy-95+o` 后缀、且 `.tar.gz` 解压后即被 `rm -f` 删除。断言因此空转，报的是「找不到文件」而非「缺 bbr」，属"写了但从未生效"。改扫镜像本体后与 packer 内部布局解耦。

## 待办清单

- [x] workflow（`workflow_dispatch` only，钉版 packer commit）—— 2026-12-11 落地
- [x] `.config` + `files/etc/uci-defaults/99-n1-custom` + sysctl —— 2026-12-11 落地
- [x] 打包器参数源码级核实（action.yml 输入名、`-u/-k/-a/-s`、`$PACKAGED_OUTPUTPATH`、产物名、设备符号）—— 2026-12-11
- [x] 首次 Actions 构建验证 —— run #30（2026-12-11，commit `9fa4a63`，59m16s）成功；kit 9 件齐、摘要自洽、manifest 210 包负向全 0、overlay 全进 rootfs、镜像内含 `tcp_bbr.ko` 与 `6.12.121-flippy-95+o` 内核串
- [x] 科学上网方案定稿（2026-12-14：PassWall+xray，照抄 RAX 阶段 2；取舍见 `n1-proxy-options.md`）
- [x] Layer 1 落地：`.config` passwall 包集 + workflow 双 feed 供料与 Verify 门禁 + `zz-n1-passwall` 预置（2026-12-14）
- [ ] **重新构建验证**：`d2a640c`（BBR 断言改扫镜像 + kit README 改名）、`AMLOGIC_REF`/DNS 兜底、2026-12-14 的 Layer 1 代理改动，以及 **2026-12-25 的四源升级**（rootfs 25.12.7 / 内核 6.12.122 / packer `54b80383` / 宝盒 26.12.2401），都还没经过真实 CI——run #30 跑的是 `9fa4a63`。下一次构建要确认：基座锚过（uhttpd 93b05e0b + 内核 .122）、正向门禁过（含 passwall app/i18n/四件/unzip/ip-full）、16 项 INCLUDE_ off、镜像名 `k6.12.122`、镜像内 `tcp_bbr.ko` 与宝盒界面/passwall 菜单在。
- [ ] 首次 U 盘实测 → eMMC 安装（**已改为经晶晨宝盒，允许写 bootloader**），按 `n1-flash-runbook.md`
- [x] 推送本分支到远端 —— `n1-s905d-minimal` 已上 origin（2026-12-11）
