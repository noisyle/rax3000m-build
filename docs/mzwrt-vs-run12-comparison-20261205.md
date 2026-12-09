# 自编译固件 vs MzWrt 系列对比（2026-12-05）

> 触发问题（用户提出）：① 刷机记录里「fip-fit + MzWrt 全家正常、自编译大量错误」；② 「MzWrt 内置 OpenClash 支持 v2ray，体积却小于自编译」。
> 数据源：findings §四 体积级联证据、README 第二节（mzwrt 11-29 四步刷机实录）、`custom-firmware-research.md`、
> 双方产物逐字节实测（`download/` 本机存档）、mzwrt GitHub release（最新 `v25.12.6-20261205094801`，12-05 当天仍在周更）。

## 〇、一句话结论

1. 「MzWrt 正常 / 自编译大量错误」是**体积 × 引导链**问题，不是固件质量问题——自编译 run#11 在官方链下全功能实跑无败绩，三条「错误」中两条为大镜像在旧链下不生效（体积级联现象，机制未定案；瘦镜像纪律为风险规避），一条为构建配置陷阱（已修 + CI 防呆）。
2. 「MzWrt 更小」只对 run#11 成立；对 run#12 恰好反超（**12.25 < 28.25 MiB**），且 run#12 把代理栈移到运行时安装，实现「镜像小 = 引导兼容域大」与「卷大 = 安装空间富余」兼得。

## 一、Point 1 正名：三条「错误」逐条归因

| # | 现象（刷机记录原话） | 根因 | 归属域 | 现状 |
|---|---|---|---|---|
| 1 | 2026-11-28 首编落错机型（openwrt_one） | `.config` 缺 `TARGET_MULTI_PROFILE`，设备行被静默丢弃 | **构建侧**（自编专属坑） | ✅ 已修 + CI `Verify target device` 步骤防呆 |
| 2 | 自编 recovery 48.37 MiB：内核起但 init 死循环（红灯闪） | 大镜像在旧链下加载异常（体积级联现象，机制未定案） | **引导链侧** | 官方链 initramfs 大卷未复测（仅 65MB ubi 卷引导实证）；32MiB 数字来自 issue #153 他人串口日志的内存布局推导 |
| 3 | run#11 65 MiB：旧链下未生效 | 同上 | 同上 | IR-20261205 的事故发生在随后的 BL2/FIP 更换，非大镜像本身 |

**固件质量证据**：同一个 run#11（65 MiB 卷）在**官方 BL2 + 官方 FIP** 引导链下 DHCP / SSH / PassWall 全部正常工作（12-04~05 实跑，IR 文档 T4）。大镜像本身无引导问题，旧链下的失败属体积级联现象；12-05 变砖的直接原因是引导链手术中同时更换 BL2（见 IR §三）。

**MzWrt 正常的两个原因**：
- a) 镜像天然小：22.56 MiB（24.10 recovery）/ 28.25 MiB（25.12 sysupgrade），恰好落在 fip-fit 实证安全域内；
- b) 链配套纪律：Flash-NAND 教程 = preloader + fip-fit + recovery + sysupgrade **分区布局语义配套**交付——注意这是跨来源组合（现役即 stock/mzwrt preloader `50aa4a8c` + bl-mt798x 的 fip-fit `2821db8d`），只要布局语义匹配即可，不存在混搭错位。⚠️「bl2+fip 必须成对刷」仅限自构建 master 那一对（NMBM/fixed-parts 同源），非普适血统规则。

**fip-fit 体积纪律**：22.56/28.25 MiB 实证正常，48/65 MiB 在旧链下异常；`(22.56, 28.25] MiB` 是风险规避区间，不是已证实的 32 MiB 硬上限。mzwrt 25.12 sysupgrade（28.25 MiB）贴着区间上缘；run#12（12.25 MiB）在区间内，留有较大余量。现役 fip-fit 为 2025-02-08 构建、含 mainline FIT #80；「老版缺 FIT 支持」的旧解释不成立。

## 二、体积对比

| 固件 | 实测体积 | 代理栈 | 引导链 | 实跑记录 |
|---|---|---|---|---|
| mzwrt 25.12 sysupgrade（实刷版） | 28.25 MiB（29,622,542 B） | OpenClash + AdGuard Home **烤入** | fip-fit 全家 | 11-29~12-04 主网关 ~5 天稳定 |
| mzwrt 24.10 recovery（救援件） | 22.56 MiB（23,658,496 B） | — | fip-fit / 官方链均可 | 救援实刷 ✓ |
| run#11 自编全功能 | **65.00 MiB**（recovery 48.37 MiB） | PassWall 烤入 | 官方链正常 / fip-fit 拒绝 | 官方链下功能全活（<1 天，随后被 fip-fit 事故打断） |
| **run#12 自编瘦镜像** | **12.25 MiB**（12,845,326 B；recovery 10.25 MiB） | 无烤入；PassWall 9 件 apk 运行时装 | 任意（官方链 / fip-fit / 自构建 fip 对） | 待救援后上线 |

- 「MzWrt 小于自编译」对 **run#11 成立**（28.25 < 48.37 / 65.00）——用户印象准确；
- 对 **run#12 不成立**（12.25 < 28.25，小 16 MiB）——瘦镜像路线把结论反转了；
- 差额解释：mzwrt 多出的 ~16 MiB ≈ OpenClash + AGH + 全家桶烤入。run#12 的等价能力在运行时：sing-box 15.6 MB apk 装进 114 MiB ubi 卷的自由空间，**镜像体积与代理功能解耦**——镜像小保引导兼容域，卷大保安装空间，两头占全。
  占全的是「引导域 + 管理自由」两个维度；**总闪存占用维度 mzwrt 优**——squashfs-xz 烤入（~40MiB 原始压成 16）vs overlay 解压直存（sing-box 裸二进制 ~27MB + geo，UBIFS 压不动 Go 二进制），装完总占用 ~52 vs 28.25 MiB。该维度在 114 MiB ubi 上不构成约束（双方均富余一倍+），仅在 16MB flash 设备上是硬约束（K2P → ShellCrash 核进 RAM 路线）。反事实：若烤入 9 件压总占用，fit ≈ 32 MiB > 28.25 安全线 = 回到 run#11 老路拆砖案防线——总占用大是故意转移到无约束维度的代价，非失误。

**附：run#11（65 MiB）为何比 mzwrt 大 36.75 MiB——定量分解**（53a9de4 配置 + 334 包 manifest 实证；单项为典型值估算，实测锚点 = sing-box apk 15.6 MB 与镜像总体积）：

1. **代理栈「双核税」≈ 20 MiB**：run#11 的 PassWall 同时烤入 sing-box **和** xray-core（双核）+ v2ray-plugin + geoip/geosite 全套 ≈ 30+ MiB；mzwrt 单核 mihomo ≈ 10 MiB。PassWall 框架本身（0.9 MB）比 OpenClash（1.5 MB）还小——差距全在核的数量。单核拍板（findings §四#3 路径 c）正是对此的纠错。
2. **服务全家桶 ≈ 25-30 MiB**：tailscale（单项冠军 ~12-15 MiB）/ frpc / transmission / aria2 / ksmbd / openvpn / collectd×8 / mwan3 / ddns / miniupnpd / sqm / adblock / ttyd / wol…共 22 个 luci-app、334 包。
3. 对账：`65 ≈ 12(底座) + 31(双核栈) + 27(全家桶)`；`28.25 ≈ 12(底座) + 10(单核) + 5(AGH)`。
4. 若当年 run#11 只烤「PassWall + sing-box 单核」不装全家桶，体积即落 mzwrt 量级——mzwrt 无黑魔法，天生「单核 + 精选」而已；run#12 把两刀砍到底（12.25 MiB）并把代理整层移到运行时。

## 三、路线逐项对照

| 维度 | mzwrt 25.12 | run#12 自编译 |
|---|---|---|
| 底座 | OpenWrt 25.12.6 / 内核 6.12.112 / apk 体系 | **完全相同**（同族兄弟，底座无差异） |
| 代理栈 | OpenClash（mihomo 核，支持 vmess/vless）+ AGH 烤入 | PassWall + sing-box 1.13.21 运行时装（拍板：findings §四#3 路径 c，VLESS+Reality 实机验证） |
| ⬝ 烤入机制注 | 「烤入」=构建时编进只读 squashfs（/rom 层），刷入即有、非首启下载——实证：README §二 108 行「OpenClash 已预装」+ 实跑 0.48.002+Meta 内核直接可用 + 16 MiB 体积差额 + 作者「详见固件内 openclash-tuning.txt」原话；会自动下载的只有订阅/内核更新/过滤规则等运行时数据。代价：版本锁死构建时（升级=重刷）、卸载 overlay 白痕不回血（21.02 时代踩坑实证） | 把「最常变的」（代理内核）放运行时：「apk upgrade sing-box」独立升级；卸载真释放；代价=一次安装动作（9 件离线弹药 1 分钟搞定） |
| 调优 | 预调即用（flow_offloading + BBR、openclash-tuning、自定义 regdb） | 官方默认 + 自有 overlay（dnsmasq 时序护栏、LAN 3.1、geo jsdelivr 预置）；BBR/tproxy kmod 已烤入 |
| 维护 | 作者周更（最新版 12-05 当天发布，持续活跃） | 自己（CI 全自动：改 `.config` 即重编，~1 小时出片） |
| 信任链 | 三方成品（作者构建，无逐包清单审计手段） | 自研（`.config` 全显式 + CI 防呆集 + 体积门禁 + 产物哈希对账） |
| 可复现 | release 快照，不可复现 | 仓库即流水线（全功能版回切 53a9de4 即得） |
| 默认 LAN | 192.168.10.1（需改） | 192.168.3.1（对齐网段规划） |
| 引导链中立性 | itb 含 `config-1`/bootconf，官方链可引导（findings 实证） | 官方源码直出，同性质（run#11 官方链实跑为证） |
| 短板 | 纯净度/定制深度受限；上游核更新滞后一拍 | AGH/OpenClash 不内置（真需要可运行时装）；维护责任在自己。**AGH 无官方源包**——需手动装 GitHub release 二进制，或 `adblock`+dnsmasq 轻量替代（run#12 已知 gap，待需求出现再决策） |

## 四、代理核心对比：mihomo / sing-box / xray-core（2026-12-05 补充）

> 触发问题：三种核心性能/兼容性对比；K2P 现役是否 mihomo(ShellCrash)——**是**（K2P README 实测档案：
> ShellCrash 1.9.5beta4 + mihomo v1.18.10 **softfloat**，RSS 31.7MB 带 provider，tproxy+fake-ip，
> 2026-12-03 出口 IP 金标准通过，oc2 158ms）。

| 维度 | mihomo (Clash.Meta) | sing-box | xray-core |
|---|---|---|---|
| 出身 | Meta 系，接管 Clash 生态 | SagerNet 团队 | XTLS 项目（REALITY/Vision 发明者） |
| 语言 | Go（吞吐三者同级） | Go | Go |
| 协议覆盖 | **最广**（含私有 snell）+ hysteria2/tuic | 广 + hysteria2/tuic | xray 系为主，无 hysteria2/tuic |
| REALITY | 客户端兼容 | 客户端+服务端完整 | 参考实现，服务端最全 |
| 订阅生态 | **机场事实标准**（Clash YAML 直吃） | 靠 PassWall 代解析/机场原生 | 面板转换 |
| 规则/内存 | 大 provider 吃内存（K2P 实测 RSS 31.7MB ≈ 25% RAM） | rule-set(.srs) 内存最友好 | 最轻 |
| TUN | 原生 | 原生 | 无（需外挂） |
| 现役宿主 | K2P（ShellCrash）/ mzwrt（OpenClash 0.48.002） | run#12 拍板路线（PassWall，1.13.21 实机验证） | 无宿主（run#11 双核时代退役） |

**性能三真相**：①同为 Go，吞吐决定性变量是设备——MT7981 双 A53@1.8GHz(arm64) vs MT7621 双 880MHz(mipsel)；
K2P 还叠加 softfloat 结构性折扣（24kc 无 FPU）。②真正的核级差异点：XTLS-Vision（TLS 站点免双重加密，
xray 王牌）与 hysteria2/tuic（丢包线路，mihomo/sing-box 有 xray 无）。③内存策略：.srs 规则集 >
mihomo provider；128MB 设备上是硬约束，512MB 无感。

**兼容性场景账**：JMS Clash YAML 订阅 → mihomo 零转换；sing-box 路线由 PassWall 代解析（run#11 已验证
5 节点全通）。Reality 客户端已被 mihomo（K2P oc2 金标准）与 sing-box（run#11）双核实测。snell 仅
mihomo 支持（JMS 不用，换机场留意）。xray 不可替代场景 = 自建 Reality/Vision 服务端，纯客户端无必要。

**结论**：三家是生态位竞争——mihomo 赢订阅生态+协议广度、sing-box 赢规则内存效率+工程整洁、xray 赢
Vision/REALITY 服务端权威。两台设备现役组合各自匹配生态位，无需纠错；K2P 天花板在 CPU 架构（softfloat
mipsel），换核无解，RAX 才是性能正解（呼应 run#12 主路线）。

## 五、烤入层 vs 运行时层：空间归属与 apk 管理语义（2026-12-05 补充）

| 层 | 内容 | 位置 | apk 管理能力 |
|---|---|---|---|
| 烤入集（.config `=y`：LuCI+中文+dnsmasq-full+chrony+kmod 防呆+base-files 定制） | 固件一部分 | **/rom**（squashfs 12.25 MiB） | `apk info` 可见（K2P run#8 实测 171 项）；`apk add` 新版可 overlay 遮蔽升级；`apk del` 白痕遮蔽但 **squashfs 空间不释放**（overlayfs 物理属性，与包管理器无关——21.02 踩坑同理）；**内核/kmod 不可运行时升级**（ABI 绑定，必须 sysupgrade） |
| 运行时层（PassWall 9 件 apk 及一切 `apk add`） | 用户安装 | **overlay**（rootfs_data，run#12 刷后约 ~100 MiB 空闲） | 全权：add/del/upgrade 真装真卸真回血 |

**实操纪律**：烤入层当「固件身份」对待——升级唯一正道 = 重跑 CI 出新固件再 sysupgrade（定制随镜像走
且可复现）；不要对官方源全量 `apk upgrade`（官方 base-files 会覆盖带定制（rc.local 护栏等）的本地
base-files）。运行时层按名升级自由操作。一句话：**/rom = 固件指纹（CI 可复现），overlay = 用户自由
（apk 全权管理）**。

## 六、烤入决策框架与 ddns/upnp 案例（2026-12-06 补充）

**烤入四问**：①是不是设备身份必需（角色）？②变更频率月级以下？③首启/断网场景需要？④sysupgrade
丢失代价大不大？——①④是硬指标，②③软指标；全过 → 烤入；挂 ②或④ → 运行时。

**ddns-scripts**：①Phase D 后必需（noisyle.3322.org 主路由远程生命线，自 K2P 迁入）②月级 ③否
④**高**（重刷后包失+hostname 停更=远程失联窗口，而 DDNS 正是找回凭据）→ Phase D 固件烤入 ✓，当前
run#12 不放（角色不符）。

**miniupnpd**：①看家庭 NAT 场景（K2P 现为 4 条静态转发，UPnP 需求待确认）②月级 ③否 ④中 →
烤入与否随角色定；**烤入≠自动运行**——uci-defaults 默认关，UPnP 攻击面启用后才存在。

**体积账**：ddns-scripts+luci-app-ddns+miniupnpd-nftables+curl+libopenssl3 ≈ +1.5~2 MiB squashfs
（run#12 无 openssl 链，TLS 走 mbedtls；ddns 依赖 curl 故连带 openssl）。四包均在官方 feed
（run#11 manifest 实证）——纯架构选择题，非被迫选择题。

**时机建议（Phase D 两步走）**：交接当天 `apk add` 三包+配置自 K2P 备份迁移（应急路径，清华源可达）
→ 跑通后出 run#13 主路由版烤入定型（正式路径）。此后任何重刷 DDNS/UPnP 自动回归，消除「重刷后远程
失联」暗坑。原则：**主路由身份确立之日，即烤入集扩充之时**；固件管程序、overlay 管配置。

## 七、战略结论

1. **自编译主路线不动**——run#12 已通过全部验收（体积/manifest 红线/哈希对账），等 TTL 救援上线。
2. **mzwrt 的三个新定位**（不白比）：
   - **fip-fit 兼容性参照系**：≤28.25 MiB 实证安全域，run#12 的 12.25 MiB 在域中心——即使将来误回旧 fip-fit 也安全；
   - **现成品 fallback**：若自编译线上出问题，mzwrt 链是被 ~5 天主网关实跑验证过的退路（fip-fit + 自家镜像全家桶现成）；
   - **活体对照**：同底座周更，可长期观察上游包集/OpenClash/AGH 版本演化，指导 run#12 运行时选型。
3. **mzwrt 的成功要素已被 run#12 吸收**：体积纪律（12 MB + CI 门禁）与链配套纪律（保持现役 preloader + fip-fit 的布局语义配套；若将来自构建 master 换引导链，则那一对 bl2+fip 需成对刷）——这两条正是「MzWrt 正常、自编译翻车」差异的制度化版本。
