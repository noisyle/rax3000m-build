# N1 旁路由固件编译经验文档（n1-s905d-minimal 分支）

> 本目录沉淀斐讯 N1（S905D）旁路由固件的编译设计、基座调研与刷机纪律。
> 分支于 2026-12-11 从 `main` 切出，基座为官方 OpenWrt **v25.12.7** 的 `armsr/armv8/generic` rootfs
> + `ophub` 打包器注入 flippy 内核 6.12.122，包管理 apk。
> （2026-12-25 四源同步升级：rootfs 25.12.6→25.12.7、内核 .121→.122、打包器与晶晨宝盒各升到当日最新 commit；
> 当时 N1 固件尚未实机刷入过，故四源一次到位、同一轮验证。）
> 与 `main`（RAX3000M，mediatek/filogic，NAND）和 `k2p-a2-minimal`（MT7621，16MB NOR）路线均不同：
> N1 是"官方 rootfs + 社区内核 + 二次打包"的两段式链路。
> 结论均可在调研记录与后续 workflow 中追溯；脱敏口径沿用 `main` 分支文档。

## 项目目标（2026-12-11 定稿）

在保留工程记录（钉版、Verify、溯源 kit、体积/哈希门禁）的前提下，为 N1 旁路由编译极简固件；
继承现役旁路由拓扑，科学上网方案待定，暂不烤入晶晨宝盒在线升级。

| 目标 | 落地实现 | 状态 |
|---|---|---|
| 基座与 RAX 同源、可复现 | 官方 `v25.12.7` tag + `armsr/armv8/generic` tar.gz；packer 钉 commit `54b80383`；内核钉 `6.12.122`、`auto_kernel: false` | ✅ 设计定稿 |
| 旁路由拓扑沿用现役 | `192.168.188.1/24`，网关指向 N1 自身，默认路由 `.254`，两条静态路由，无 WAN/NAT | ✅ 设计定稿 |
| 极简包集 | Layer 0 仅 luci / dnsmasq-full / chrony / BBR + 宝盒安装入口；Layer 1 只烤代理依赖（passwall app/i18n/Nftables_TP、unzip/ip-full/ca-certificates、ipt2socks 四件）；无 docker / dae / geo / 代理核心 / 在线升级 | ✅ 设计定稿 |
| 工程纪律继承 | defconfig 两遍钉线、正向 Verify、kit 溯源件、镜像 sha256、artifact-only | ✅ 设计定稿 |
| 科学上网 | 候选见 `n1-proxy-options.md`；默认倾向 PassWall + xray（与 RAX main 同款） | ⏸ 待定稿 |
| workflow / .config / files 落地 | 见 `n1-build-design.md` 待办清单 | ⏸ 未开工 |
| 首次 U 盘实测 → eMMC | 见 `n1-flash-runbook.md` | ⏸ 未开工 |

## 文档索引

| 文档 | 内容 | 适用场景 |
|---|---|---|
| [n1-build-design.md](n1-build-design.md) | **编译设计定稿**：用户五项确认、基座四元组、workflow 骨架、Layer 0 `.config`、首启预置、kit 与 Verify、待办清单 | 建 workflow / 改配置 / 查门禁 |
| [n1-kernel-lineage.md](n1-kernel-lineage.md) | **内核谱系与打包器原理**：三个版本层次、官方为何不追主线、6.12.120/121/122 差异、flippy 源码来源与修改、RAX/K2P 对照 | 内核选型 / 纠正概念 / 回退决策 |
| [n1-project-comparison.md](n1-project-comparison.md) | **参考项目对比**：nantayo/N1-OpenWrt 与 Cloud-N1-OpenWrt 的基座、构建链、借鉴边界；四候选基座评估；§七 `kmod-tcp-bbr` 三方对比与构建失败退路 | 基座选择 / 借鉴判断 / BBR 排障 |
| [n1-current-state.md](n1-current-state.md) | **现役状态只读调研**：拓扑、DNS 链、代理参数（脱敏）、软件栈、资源占用、迁移检查清单 | 重刷前对照 / 配置迁移 |
| [n1-proxy-options.md](n1-proxy-options.md) | **代理方案候选（待定）**：PassWall+xray / dae / 纯 xray 的取舍，跨机型硬约束与验证项 | 方案定稿 / 隐性依赖审计 |
| [n1-flash-runbook.md](n1-flash-runbook.md) | **刷机纪律预案**：U 盘先行、ddbr 备份、不动 bootloader、三阶段验证、回滚 | 刷机 / 救回 / 内核回退 |

## 基线速览

| 项 | 值 |
|---|---|
| 分支 | `n1-s905d-minimal` |
| 设备 | 斐讯 N1（Amlogic S905D） |
| 角色 | 旁路由，单 eth0，`192.168.188.1/24` |
| target | `armsr / armv8 / generic`（只出 rootfs.tar.gz） |
| 底座 | OpenWrt `v25.12.7`（`git clone --depth 1 -b v25.12.7`） |
| 包管理 | apk：`CONFIG_USE_APK=y` |
| 内核 | ophub/kernel `kernel_flippy` `6.12.122`（`auto_kernel: false`） |
| 打包器 | `ophub/amlogic-s9xxx-openwrt` @`54b803834d7648a971aacfc16ecb34c6f5c0ba09` |
| 宝盒 | `ophub/luci-app-amlogic` @`27eb5fe501e1607b7725aa6ffe38fb9597a92b1f`（26.12.2401，JS 变体） |
| 基座版本史 | 2026-12-11 定稿 `v25.12.6`/`6.12.121`/packer `57230c29`/宝盒 26.11.2801 → **2026-12-25 四源同升** `v25.12.7`/`6.12.122`/packer `54b80383`/宝盒 26.12.2401（升因：uhttpd `/ubus` RCE 修复随 25.12.7 发布） |
| 分区 | `openwrt_size: 384/2048`，`builder_name: n1min` |
| 首启 LAN | `192.168.188.1`（打包器 `openwrt_ip`） |
| 预期 CI 产物 | artifact `n1-flash-kit`（img.gz + rootfs.tar.gz + 溯源件 + build-info），保留 90 天 |

## 脱敏说明

沿用 `main` 分支口径：节点域名 / 地址 / 凭据以 `<节点域名>`、`<节点地址>` 指代；
节点服务器 IP、个人公网 IP 以归属描述指代；MAC 以 `MAC-LAN` 指代。
RFC1918 局域网地址（192.168.x.x）保留——为复现旁路由拓扑所必需。
构建产物的 SHA256 与 run 编号保留——作为溯源索引。
