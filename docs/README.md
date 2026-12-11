# K2P A2 分支经验文档（脱敏版）

> 本目录沉淀 Phicomm K2P A2（MT7621A / 128MB RAM / 16MB NOR）固件维护过程中的
> 经验、记录与成果，服务于本仓库 `k2p-a2-minimal` 分支的可持续维护。
> 全部结论均有实测或源码级证据，出处注明于各文档内。

## 文档索引

| 文档 | 内容 | 适用场景 |
|---|---|---|
| [k2p-a2-flash-and-layout.md](k2p-a2-flash-and-layout.md) | **分区布局两制式与刷机**：0x50000/0xa0000 互斥铁律、OpBoot 辨识与布局选择、panic 循环抢救记录、恢复手段清单、刷机纪律 | 刷机 / 救砖 / 换布局 |
| [k2p-a2-firmware-slimming.md](k2p-a2-firmware-slimming.md) | **固件精简**：空间账、可删/不可删项核查方法、24.10 底座评估、kmod 增补、run #8 执行结果、eip93 `=m` kconfig 机制 | 减包 / 换底座 / 加内核模块 |
| [k2p-a2-shellcrash-mihomo.md](k2p-a2-shellcrash-mihomo.md) | **小内存设备科学上网**：ShellCrash + mihomo 选型与版本锁定、实机测试结论、连通性测试方法论、透明代理前置条件 | 透明代理 / 内存预算 / 节点排障 |
| [k2p-a2-build-notes.md](k2p-a2-build-notes.md) | **构建工程化与远程运维**：workflow 防呆清单、DTS 覆盖与 rootfs overlay 双通道、预置脚本时序经验、SSH/PowerShell 踩坑、产物验证方法论、kit 归档层 | 改构建 / 写预置 / 远程排障 / kit 溯源 |

## 脱敏说明

本文档面向仓库公开保留，以下信息已做脱敏或泛化处理：

| 类别 | 处理方式 |
|---|---|
| 代理订阅地址、节点域名、节点凭据（UUID/密码/用户 ID） | 以 `<订阅地址>`、`<节点域名>`、匿名标签（ss-A / vless-B1… / vmess-C1…）指代 |
| 代理服务器 IP、节点出口公网 IP、个人宽带公网 IP | 以归属描述指代（如"美国出口"、"国内宽带出口"） |
| 设备 MAC 地址 | 以 `MAC-LAN` / `MAC-WAN` 指代 |
| factory 分区（无线校准数据）校验值 | 仅保留前缀（`ca2d2f96…`） |
| RFC1918 局域网地址（192.168.x.x） | **保留**——非身份信息，且为复现网络形态所必需 |
| 自构建固件 SHA256 / Actions run 编号 | **保留**——公开构建产物的核对值与溯源索引 |

完整未脱敏档案（含设备备份校验和、刷机实录全文、固件归档）在本地维护，
不随仓库分发；两边的结论保持一致。
