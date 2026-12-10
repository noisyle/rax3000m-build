# RAX3000M 固件编译经验文档（脱敏版）

> 本目录沉淀 CMCC RAX3000M NAND 固件在本仓库 `main` 分支的编译、预置、刷机与排障经验。
> 基座为官方 OpenWrt **v25.12.6**（target `mediatek/filogic`，设备 `cmcc_rax3000m`，apk 包管理），
> 与 `k2p-a2-minimal` 分支的 16MB NOR / mipsle 路线不同。结论均可在仓库文件、workflow 或构建记录中追溯。

## 项目目标（2026-12-08 定稿）

**参考 mzwrt（mzwrt-openwrt / 24.10 线 + mzwrt-25-12 / 25.12 线），编译现役 uboot 可刷入的固件，按需精简软件包，集成 MTK 相关优化，最终可运行科学上网；后续尝试更新 bl-mt798x 系 uboot。**

| 目标 | 落地实现 | 状态 |
|---|---|---|
| 现役 uboot（fip-fit，drive.wrt.moe 2025-02-08 构建）可刷入 | 瘦镜像 ≤28MiB 纪律（体积级联观测下的风险规避，非精确技术边界），`build.yml` 体积门禁站岗；BL2 保持官方 ddr4 `50aa4a8c` | ✅ **run#19 实机实证**（12.50 MiB，2026-12-08 刷入成功） |
| 按需精简软件包 | 官方默认包集 + LuCI/中文 + ddns/upnp 烤入；PassWall 构建链路 2026-12-08 撤出，先跑通基础镜像、缩短构建耗时 | ✅ 已实现（run#19 实机验收） |
| 集成 MTK 相关优化 | sw+hw flow offloading + packet steering（uci-defaults #7）、`kmod-nft-offload`、BBR + cake、conntrack/内存水位 + TCP 窗口 8MB（sysctl，mzwrt 同款）、OpenSSL 引擎层关闭（无 libopenssl 时 vacuously true） | ✅ **run#19 实机验收**（flow 双 1 + steering + nft flowtable + chrony/TUNA 换源） |
| 最终可运行科学上网 | run#19 实机运行时装回 **PassWall 26.12.1 + sing-box 1.14.8** 并通过金标准验收（代理/直连出口 IP 双对比 + google 204，2026-12-08）；run#20 起只烤 app 清单缺口三件（chinadns-ng/dns2socks/tcping，passwall_packages 钉版 feed 供料），geo/ipt2socks/app/核心运行时（配方与四坑见 `rax3000m-proxy-integration.md` §七）；**2026-12-09 实机复核七项全通过**（无 geo/ipt2socks 冷启动代理正常、geo 官方源直装、规则更新链路、App Update 下载链路，见该文档 §七 实测表；另修正「geo 会被每日更新覆盖」的旧论据） | ✅ **2026-12-09 实机复核完成** |
| 后续尝试更新 bl-mt798x 系 uboot | 预编译备件已入库 `download/bl-mt798x-20241115/`（754,817 B，`666bd804…`，未刷入）；换装通道与铁律见其 README；自构建路线 `uboot.yml` | ⏸ 备件就位，待串口在位实测 |

参考来源与差异结论见 `rax3000m-flash-and-upgrade.md` §八、mzwrt 双仓库对比记录（git log 2026-12-07/08）。

## 文档索引

| 文档 | 内容 | 适用场景 |
|---|---|---|
| [build-troubleshooting.md](build-troubleshooting.md) | **构建失败排查最佳实践**：同版本同布局项目对照法（mzwrt）、OPENSSL_ENGINE 钉线案例、feed 钉版语法、门禁清单 | CI 红灯 / 改构建前 / 复盘失败 |
| [rax3000m-build-notes.md](rax3000m-build-notes.md) | **构建流水线与防呆**：workflow 步骤、apt 加固、feeds、defconfig 校验、rootfs overlay、产物与溯源 | 改构建 / 查 CI 失败 / 理解 defconfig |
| [rax3000m-package-selection.md](rax3000m-package-selection.md) | **包选择解读**：PassWall/xray、apk、geo、chrony、BBR/cake、LuCI 中文化、为什么不做 K2P 式精简 | 增删包 / 换 feed / 审计 .config |
| [rax3000m-flash-and-upgrade.md](rax3000m-flash-and-upgrade.md) | **刷机、升级与回滚**：Flash-NAND kit 产物映射、sysupgrade 纪律、首启预置验收、SHA256 / 90 天归档 | 刷机 / 升级 / 救回旧版本 |
| [rax3000m-proxy-integration.md](rax3000m-proxy-integration.md) | **PassWall 代理集成**：供给三段演进、烤入/运行时分层、运行时安装配方与四坑、节点参数约定（section 类型 `nodes`）、金标准验证 | 装代理 / 配节点 / 排障 / 切换订阅 |
| [rax3000m-go-live-runbook.md](rax3000m-go-live-runbook.md) | **主路由上线 Runbook**（2026-12-11 定稿，待执行）：烤入态基线、用户配置恢复清单（B 档）、主路由切换专项（C 档）、无线信道/加密定稿、UPnP+端口转发共存纪律、切换后验收、运维纪律（block umount 教训） | 上线主路由 / 重刷后恢复配置 / 无线调优 |

## 基线速览

| 项 | 值 |
|---|---|
| 分支 | `main` |
| 目标 | `mediatek/filogic`，设备 `cmcc_rax3000m` |
| 底座 | OpenWrt `v25.12.6`（`git clone --depth 1 -b v25.12.6`） |
| 包管理 | apk：`CONFIG_USE_APK=y` + `CONFIG_PACKAGE_apk-mbedtls=y` |
| 关键 profile | `CONFIG_TARGET_MULTI_PROFILE=y`、`CONFIG_TARGET_PER_DEVICE_ROOTFS=y` |
| 第三方 feed | `passwall_packages`（钉版 `1ad2270`，仅供烤入缺口三件 chinadns-ng/dns2socks/tcping；主 feed 不回，app/核心/geo 走运行时渠道） |
| 首启 LAN | `192.168.3.1`（2026-12-05 定编） |
| CI 产物 | artifact `rax3000m-flash-nand-kit`（Flash-NAND 三件套 + 官方链 fip + 溯源件），保留 90 天 |
| 编译超时 | 330 分钟（GitHub 6 小时硬上限内留余量；实际全量构建约 3.5 小时量级） |

## 脱敏说明

| 类别 | 处理方式 |
|---|---|
| 订阅地址、节点域名、节点凭据（UUID / 密码 / 用户 ID） | 以 `<订阅地址>`、`<节点域名>` 或匿名标签指代 |
| 节点服务器 IP、节点出口公网 IP、个人宽带公网 IP | 以归属描述指代 |
| 设备 MAC 地址 | 以 `MAC-LAN` / `MAC-WAN` 指代 |
| factory 分区（无线校准数据）校验值 | 仅保留前缀 |
| RFC1918 局域网地址（192.168.x.x） | **保留**——非身份信息，且为复现网络形态所必需 |
| 自构建固件 SHA256 / Actions run 编号 | **保留**——公开构建产物的核对值与溯源索引 |

完整未脱敏档案（含设备备份校验和、刷机实录全文、固件归档）在本地维护，不随仓库分发；两边结论保持一致。
