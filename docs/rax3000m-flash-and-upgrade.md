# RAX3000M 刷机、升级与回滚纪律

> 基于本仓库 `main` 分支的构建产物与预置脚本整理。只记录**构建侧可确定**的事实；
> bootloader 具体恢复入口未在已知信息中固化，实际以设备 bootloader 与厂商资料为准。

## 一、产物识别

- 产物目录：`openwrt/bin/targets/mediatek/filogic/`
- Actions artifact：`rax3000m-nand`（保留 90 天）
- 刷机前确认镜像名含 `cmcc_rax3000m` 且为 `squashfs-sysupgrade` 类型；
  `sha256sums` 与实际下载文件哈希一致。
- 同时留存 `manifest`、`config.buildinfo`、对应 commit / tag，便于溯源。

## 二、与 K2P 分支的关键差异

| 项 | RAX3000M `main` | K2P `k2p-a2-minimal` |
|---|---|---|
| 介质 | NAND | 16MB NOR |
| DTS 覆盖 | 本分支当前无 | 有，改 `firmware@0x50000` |
| 布局互斥 | 已知信息中无双布局结论 | 0x50000 / 0xa0000 不可 sysupgrade 互刷 |
| 恢复入口 | 未在已知信息中固化 | OpBoot `upgrade.html` 支持布局选择 |

**不要把 K2P 的 OpBoot / 0x50000 / 0xa0000 经验直接套到 RAX3000M。**

## 三、刷前检查清单

1. 当前设备型号与镜像目标一致：`mediatek/filogic` / `cmcc_rax3000m`。
2. SHA256 与 `sha256sums` 一致。
3. 配置备份：`sysupgrade -b` 导出当前配置到安全位置。
4. 管理通道：确认 SSH / LuCI 在新固件首启后可达；首启 LAN 段为 `192.168.2.0/24`，网关 `192.168.2.1`。
5. 回滚镜像：本地保留上一版可刷固件与 SHA256；Actions 产物 90 天内可重下。
6. bootloader 不动：已知信息未包含 RAX3000M 的 bootloader 刷写步骤，不要臆造。

## 四、升级路径

- 同目标、同设备：`sysupgrade` 直刷；是否保留配置按需要决定，
  跨大版本或换了包集合时建议不保留配置，回到首启预置流程。
- 从其他底座 / 其他设备固件切来：不假设可直接 sysupgrade；先核对分区布局与校验和，
  必要时走设备 bootloader 的恢复入口（以实际 bootloader 支持为准）。
- 刷写中保持供电、不要刷新页面或断电；写完后等待首启脚本执行完再验收。

## 五、首启验收清单

按 `files/etc/uci-defaults/99-rax3000m-custom` 与 `zz-rax3000m-passwall` 逐项确认：

| 项 | 预期 |
|---|---|
| LAN IP | `192.168.2.1` |
| apk 源 | `/etc/apk/repositories.d/distfeeds.list` 域名已切清华镜像 |
| 时区 | `CST-8` / `Asia/Shanghai` |
| NTP | `chrony` 在运行，busybox `sysntpd` 已停用 |
| 无线 | radio 与 SSID 两层 `disabled=0`（默认开放网络，按需在 LuCI 配加密） |
| dropbear | 取消 `DirectInterface` 绑定，监听全接口，22 端口可达 |
| PassWall | `/etc/config/passwall` 完整骨架存在；geo 源为 jsdelivr，每日 4:00 更新 |
| 内核参数 | `sysctl net.ipv4.tcp_congestion_control` = `bbr`，`net.core.default_qdisc` = `cake` |

若任一项不符，先查对应预置脚本是否被执行（uci-defaults 成功执行后会自删；非 0 会下次重试）。

## 六、回滚

1. **镜像回滚**：用上一版 sysupgrade 镜像 + 备份配置刷回；Actions 产物与本地归档二选一。
2. **配置回滚**：`sysupgrade -b` 备份还原；不保留配置刷入后需重装用户侧软件。
3. **构建态回滚**：git tag / commit 定位源码状态，重跑 workflow 复现固件。
   合并前备份标签 `backup/main-before-k2p-merge` 指向 `c091498`。
4. **凭据回滚**：构建文件不存凭据；节点凭据只从服务端备份或本地档案恢复。

## 七、归档原则

- Actions 产物 90 天后自动删除；现役固件的 SHA256 记录 + commit / tag 是唯一长期溯源链。
- 本地只留可刷镜像 + `manifest` + `sha256sums` + `config.buildinfo`，不留 `packages/` 目录。
- 历史归档按同一规则维护，过期或已被新版本取代的按原则清理。
