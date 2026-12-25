# K2P A2 构建工程化与远程运维经验

> 汇集 build 仓库 workflow 设计、OpenWrt 构建机制细节、预置脚本经验、以及
> "从工作电脑远程运维 OpenWrt 设备"的踩坑记录。基座：OpenWrt 25.12.7（apk 包管理），
> GitHub Actions `ubuntu-24.04` runner，单 job 构建 ~2 小时。
>
> **基座版本史**：25.12.6（2026-11 起）→ **25.12.7（2026-12-25）**。升因：uhttpd `/ubus`
> 未认证堆破坏 RCE（GHSA-788h-w5m4-j5xv，CVSS 9.8）等安全修复随 25.12.7 发布；内核
> 6.12.112 → 6.12.122。下一次构建起固件自带修复版 uhttpd，Verify 门禁加了版本断言。

## 一、workflow 结构（本仓库 build.yml）

```
Checkout → Install toolchain → Clone OpenWrt v25.12.7 → Setup feeds (official)
→ Apply config（仓库根 .config → openwrt/.config）
→ Apply rootfs overlay files（files/ → openwrt/files/）
→ Apply target DTS override（DTS 直接覆盖源码树）
→ Defconfig → Verify target device（逐项防呆）
→ Download sources → Compile（-j$(nproc) 失败回退 -j1 V=s）
→ Show firmware output → Upload artifact
```

### 防呆清单（Verify target device 步骤，1 分钟内快速失败）

`make defconfig` 会**静默丢弃**不满足条件的符号（如缺 `TARGET_MULTI_PROFILE=y`
时设备符号被丢、回退默认机型），白费数小时构建。逐项 grep 防呆：

| # | 校验 | 防的是什么 |
|---|---|---|
| 1 | 设备符号 `CONFIG_TARGET_DEVICE_..._phicomm_k2p=y` | defconfig 丢弃设备 → 产出默认机型固件 |
| 2 | DTS 含 `reg = <0x50000 0xfb0000>` | DTS 覆盖失败 → 产出 0xa0000 布局固件 → 刷入 panic 循环 |
| 3 | `CONFIG_USE_APK=y` | apk 源列表不生成 → 预置换源脚本失效 |
| 4 | `kmod-nft-tproxy=y` | 透明代理 TPROXY 模式缺内核模块 |
| 5 | `kmod-tun=y` | TUN/TAP 设备缺失 |
| 6 | `kmod-crypto-hw-eip93` **不得为 y** | 精简项被 target DEFAULT 回填（注意：只拦 y 不拦 m，见 §四） |
| 7 | 源码树 uhttpd `PKG_SOURCE_VERSION:=93b05e0b…` | 基座 tag 未升到 v25.12.7 → `/ubus` 未认证堆破坏 RCE（GHSA-788h-w5m4-j5xv，CVSS 9.8） |

### runner 网络加固（故障史驱动）

`apt-get` 在 runner 上偶发 `Connection failed / 503`，反复重试 37 分钟后仍失败。
加固两层：`Acquire::Retries "8"` + update/install 各整体重试 3 次（间隔 60s）。
依赖清单以官方 README 为准，注意 **不含 python3-distutils**（Python 3.12/Ubuntu 24.04
已移除）；`bzip2 + libbz2-dev` 是 runner 未预装但源码解包需要的。

## 二、files/ 双通道：rootfs overlay ≠ 源码树覆盖

| 需求 | 正确通道 | 机制 |
|---|---|---|
| 烤进 rootfs 的文件（uci-defaults、配置等） | 仓库 `files/` → openwrt `files/` | `include/image.mk` 的 `prepare_rootfs(...$(TOPDIR)/files)` 自动包含 |
| 修改构建产物本身（target DTS 等） | **直接 cp 覆盖源码树对应文件** | `files/target/...` 不属于 rootfs 层，放那里不生效 |

DTS 覆盖实例：`files/target/linux/ramips/dts/mt7621_phicomm_k2p.dts` →
`openwrt/target/linux/ramips/dts/` 同名覆盖（分区表 0x50000 公版布局），
workflow 独立步骤 + 防呆校验（详见 flash-and-layout 文档）。

## 三、预置脚本（uci-defaults）经验

- **执行时序按文件名字典序**：依赖其他预置先落地的配置要用靠后的前缀
  （如 `zz-`）——曾被 PassWall 预置踩过（`[ ! -s /etc/config/passwall ]` 判否，
  骨架文件未被拷贝）。
- **apk 源文件路径变了**：25.12 是 `/etc/apk/repositories.d/distfeeds.list`
  （不是 opkg 时代的 `/etc/opkg/distfeeds.conf`）；换源脚本必须 sed 这个路径，
  且预置里最好校验 `USE_APK` 确实生效。
- **无线启用要动两层**：`radio[0-9]*` 段（射频）与 `default_radioX` 段（SSID/iface）
  出厂同为 `disabled=1`——只遍历 radio 段会出现"射频开而 SSID 不广播"的空架
  （两分支同源缺陷，实机踩过）。正确做法：遍历所有含 `disabled` 选项的 wireless
  段统一置 0。
- **dropbear 绑定与 LAN IP 预置存在启动时序竞争**：dropbear 绑定接口过早、
  LAN IP 尚未生效 → 22 端口不通。修复方向：控制 dropbear 配置生成时序
  （immortalwrt 分支实证修复）。
- **脚本质检**：预置脚本是 ash 脚本，改动后 `sh -n` 语法检查 + 实机 dry-run；
  CRLF 是头号杀手（见 §五）。

## 四、kconfig 与包选择机制备忘

- **target DEFAULT_PACKAGES 注入项**：显式 not set 经 defconfig 会回填 `=m`
  （构建不安装，镜像干净）——CI 防呆拦 `=y` 即可，拦 `=m` 会永远失败；
  想彻底不构建需 patch target 定义（不值得）。详见 slimming 文档 §六。
- **kmod 的 DEPENDS 自动带入**：`kmod-nft-tproxy` 依赖 nft-core + nf-tproxy +
  nf-conntrack，勾一个带一串，manifest diff 时别惊讶。
- **kmod 包定义位置速查**（v25.12.6 `package/kernel/linux/modules/`）：
  netfilter.mk（tproxy 系）、netsupport.mk（tun）、netdevices.mk / other.mk 等按设备类分文件——
  找包定义先 grep `define KernelPackage/<name>`。
- **虚拟包替换**：`ip-full` 与 `ip-tiny` 共享虚拟包 `ip`，显式勾 ip-tiny 即完成替换，
  ddns-scripts 等依赖方不受影响。
- **裸内核符号会被 defconfig 静默丢弃**：要 BBR 必须 `kmod-tcp-bbr` 包 +
  sysctl.d，直接写 `CONFIG_TCP_CONG_BBR=y` 无效（netsupport.mk 是通用内核模块表，
  平台无关）。

### 4.1 TCP 拥塞调优：128MB 裁剪版，不照抄 RAX（2026-12-14）

RAX/N1 的 `99-*-tuning.conf` 按 RAX 512MB（run#11 实测）/ N1 2GB 的内存规模取值，K2P（128MB）**不能整文件复制**。
本分支 `.config` 加 `kmod-tcp-bbr=y`，`files/etc/sysctl.d/99-k2p-tuning.conf` 做如下裁剪：

| 参数 | RAX/N1 原值 | K2P 值 | 理由 |
|---|---|---|---|
| `tcp_congestion_control` | bbr | bbr | 核心收益，保留 |
| `default_qdisc` | fq_codel | fq_codel | 内核内置，BBR pacing 配套 |
| `tcp_fastopen/mtu_probing/slow_start_after_idle` | 3/1/0 | 同 | 纯 sysctl，零开销 |
| `nf_conntrack_max` | 32768 | **16384** | 按需分配；AP 兼备用网关连接数有限，上限减半 |
| `vm.min_free_kbytes` | 16384 | **4096** | RAX 预留 16MB 合理；K2P 128MB 预留 16MB=12.5%，会提前触发直接回收、加剧 mihomo 换页（现役 RSS 31.7MB 时 available 仅 ~6MB） |
| `tcp_rmem/wmem` max | 8388608 (8MB) | **4194304 (4MB)** | BDP 上限砍半，代理单连接用不到 8MB |

其他要点：
- **时序纪律**：busybox `sysctl -p` 遇第一个失败键即中止后续全部行；可能失败的
  `tcp_congestion_control=bbr`、`default_qdisc=fq_codel` 放文件末尾。
  `99-` 前缀保证在 kmod 自带的 `12-tcp-bbr.conf` 之后。
- **无 turboacc 回盖坑**：RAX 需 `99-rax3000m-custom #9` 用 turboacc 配置键把被
  init 时序盖回 cubic 的值钉回 bbr；K2P 官方基座无 turboacc，不存在此覆盖源。
- **收益边界**：BBR 作用于 mihomo 出站 VLESS+TCP+Vision 那条内核 TCP；直连长流走
  MT7621 PPE 硬件卸载不经过拥塞控制，旁路由客户端转发流量不参与。体感瓶颈仍是
  softfloat 加密（0.9–2.7s）与节点线路，BBR 只改善链路填充度。
- **Verify 门禁**：`kmod-tcp-bbr=y` 正检 + tuning 文件存在 + `min_free_kbytes=4096`
  断言（防将来误合入 RAX 原值）。
- **CPU 型号更正**：MT7621A = 双核 880MHz MIPS 1004Kc；`mipsel_24kc` 是 OpenWrt
  ABI 架构名，不是「单核 24Kc」。

## 五、远程运维踩坑（Windows 工作机 ↔ OpenWrt 设备）

1. **PowerShell 管道给 ssh 会注入 CRLF**：`"..." | ssh host ash` 里每行带 `\r`，
   远端 ash 把 `\r` 当参数一部分 → 诡异报错。**正确姿势：脚本写成 LF 文件，
   `Get-Content -Raw | ssh host ash`**（写文件工具默认 LF；勿用 PowerShell
   内联多行字符串直接管道）。
2. **PowerShell 的 `curl` 是 Invoke-WebRequest 别名**：`-x`、`-w` 等 curl 参数
   直接报错。显式用 **`curl.exe`**。
3. **busybox 工具集与 GNU 不同**：无 `pkill`（用 `kill $(pidof <name>)`）；
   `nc` 可能缺失或参数不同（TCP 探测改用应用层请求，见 shellcrash 文档 §五）；
   `nslookup` 输出格式解析要容错。
4. **SSH stdin 管道跑远端脚本**是远程运维主力：本地写脚本文件 → 管道进
   `ssh -T root@<ip> ash`，stderr 用 `2>&1` 合流；注意 PowerShell 会把
   stderr 输出标红成异常（NativeCommandError），看内容别看颜色。
5. **改网前先留后路**：设备改网段/改形态前，先在当前防火墙区放行 SSH/LuCI
   （规则持久化到 `/etc/config/firewall`），否则改完网失联。
6. **实测类操作善始善终**：测试进程（后台内核、临时配置）测完即清理；
   内核驻留 /tmp 的服务重启即失（属设计）， 远程拉起命令要有备忘。

## 六、产物验证与归档原则

- **三方核对**：CI 防呆全绿 → manifest diff 与预期清单逐包比对 → sha256sums ↔
  下载文件 ↔ 档案记录值三方一致。
- **体积异常要查**：比预期小也可能是丢了不该丢的（如 TLS 库链断裂），
  manifest diff 是唯一权威。
- **归档原则**：构建产物是中间产物，GitHub Actions 保留 90 天可随时重下；
  本地只留 **可刷镜像 + manifest + sha256sums + config.buildinfo**（不留 packages/
  目录），并记录 SHA256 供核对。已完成历史使命的归档按原则清理。
- **90 天保留期**：超过后 Actions 产物自动删除，届时只能重跑构建——
  现役固件的 SHA256 记录 + 分支 commit 号是唯一溯源链，必须维护好。

## 七、CI 触发方式

`workflow_dispatch` 手动触发（Actions 页 → Run workflow，或 API dispatch）；
schedule cron 备注在 yml 内未启用（60 天无活动会自动停用，启用前注意）。
构建耗时 ~2 小时（330 分钟超时上限留余量）。

## 八、kit 归档层（2026-12-11 增加，对齐 RAX main 纪律）

原工作流只「列出 + 原样上传整个 `bin/targets/ramips/mt7621/`」，复现需回查 run
日志与 commit。现改为 curated kit（artifact 名 `k2p-a2-minimal-kit`），与 RAX
`flash-nand-kit` 同构：精选 + 断言 + 自指纹 + README + 体积闸。

| 项 | 做法 | 理由 |
|---|---|---|
| 主镜像 | glob `*sysupgrade.bin` 断言恰好 1 份，归一化为固定名 `…-phicomm_k2p-squashfs-sysupgrade.bin` | multi-profile + per-device rootfs 下产物名可能带/不带设备后缀；web 上传不挑文件名 |
| 溯源件 | manifest（`*.manifest` 归一化，断言 1 份）+ sha256sums + config.buildinfo + feeds.buildinfo | 缺一即失败，杜绝「有镜像无包清单」 |
| 自指纹 | `kit-sha256sums.txt`（`sha256sum openwrt-*`，先于 README 生成避免自含） | kit 目录内 `sha256sum -c` 可独立校验 |
| README | 仓库内 `.github/k2p-kit-README.md` 模板 + 构建信息头（run/commit/日期） | 只含产物说明：文件清单、布局互斥、刷前备份、首启预置、溯源件；不写研究过程 |
| 体积闸 | >15744 KiB（IMAGE_SIZE 15.375MiB）失败，>14MiB 警告 | 硬件硬顶；14MiB 经验余量（run#7 精简前 10.69MiB） |

与 RAX kit 的差异是设备形态决定的，不是纪律打折：K2P = 16MB NOR，只有 sysupgrade
一个可刷镜像，无 preloader/FIT/recovery；布局互斥（0x50000 公版 vs 上游 0xa0000）
写入 README 使用注意，跨布局仍走 OpBoot `upgrade.html`。文档模板与 workflow 分离，
改说明不用碰构建逻辑；`diff --check` + shell `bash -n` + 端到端模拟均通过。
