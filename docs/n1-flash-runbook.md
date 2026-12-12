# N1 刷机 Runbook（n1-s905d-minimal 分支，规划）

> 本分支尚未产出镜像。本文是刷机纪律预案，落地前须按 `n1-build-design.md` 完成 workflow 并实测。
> 适用：斐讯 N1（S905D），旁路由，单 eth0。打包器注入 U-Boot，写 eMMC 有变砖风险，**U 盘先行**是铁律。

## 铁律

1. **U 盘先行**：新镜像先写 U 盘启动验证，不直接覆盖现役 eMMC。
2. **openwrt-ddbr 备份**：动 eMMC 前用 openwrt-ddbr 全盘备份，确认备份可读再继续。
3. **bootloader 可写（2026-12-12 决策变更）**：原铁律为「不动 bootloader」，现改为**允许写**——因为官方 armsr rootfs 无 eMMC 安装工具，落地只能走晶晨宝盒，而宝盒安装默认要写 U-Boot。前提条件（缺一不可）：① openwrt-ddbr 全盘备份并确认可读；② `boot0`/`boot1` 与 U-Boot 分区各 dump 一份并记 sha256（现役设备 `/root/BackupOldBootloader.img` 的 sha256 = `ef457c81…`，可作对照）；③ TTL 串口在手。**先 U 盘跑通再动 eMMC** 这条不变。
4. **物理可达**：准备 TTL 串口（USB-TTL，N1 需短接/进入方式按实机确认），以便 U 盘失败时救回。
5. **可分步验证**：网关 → DNS → 代理，任一环失败即停，不在半配置状态下继续。

## 阶段一：U 盘验证

```text
img.gz → 解压得到 .img
  → balenaEtcher / Rufus 写入 U 盘（整盘，非分区）
  → U 盘启动 N1
  → 浏览器进 192.168.188.1（打包器 openwrt_ip 预置）
  → 确认 LuCI 可登录、网络为旁路由形态
```

验证清单：

| # | 检查 | 期望 |
|---|---|---|
| 1 | `uname -r` | `6.12.121-flippy-*`（确认注入内核生效，非 rootfs 自带 6.12.112） |
| 2 | `ls /lib/modules/` | 只有 `6.12.121`，无残留 6.12.112 |
| 3 | `ip addr` | br-lan = `192.168.188.1/24`，含 eth0；无 WAN、无 DHCP client on eth0 |
| 4 | `ip route` | default via `192.168.188.254`；两条静态路由 `.199.0/24`、`.177.0/24` |
| 5 | `sysctl net.ipv4.ip_forward` | `1` |
| 6 | `uci show dhcp.lan` | 启用，池 `.2–.101`，**无 `dhcp_option=3`** |
| 7 | 客户端实测 | 网关/DNS 均指向 `192.168.188.1` |
| 7b | 客户端 `nslookup www.baidu.com 192.168.188.1` | **必须有应答**（首启已注入兜底上游 `.254`；若失败先查 `logread \| grep dnsmasq` 的 "no servers found"） |
| 8 | `cat /etc/apk/repositories.d/distfeeds.list` | 清华镜像 |
| 9 | chronyc tracking | 已同步，时区 Asia/Shanghai |
| 9b | LuCI 菜单「晶晨宝盒」 | 存在且可打开（`luci-app-amlogic` 已烤入；`cat /etc/flippy-openwrt-release` 应为 `PLATFORM=amlogic/SOC=s905d/BOARD=n1`） |
| 9c | `modprobe tun && modprobe nft_tproxy && lsmod \| grep -E 'tun\|nft_tproxy'` | 两个模块可加载（模块本体来自 flippy 内核包，不在 rootfs 的 kmod 包内；Layer 1 代理要用） |
| 10 | 负向检查 | 无 docker / dae / passwall（Layer 0 基线；`luci-app-amlogic` 现属正向，不在负向清单） |

## 阶段二：DNS 与代理闭环（U 盘上测，确认后再动 eMMC）

按 `n1-proxy-options.md` 定稿的方案执行；未定稿前只验 1–10 项。

| 步骤 | 检查 | 通过标准 |
|---|---|---|
| DNS | `nslookup` 国内外域名 | 国内走国内组，国外进入分流链 |
| 代理握手 | xray/选定核心日志 | VLESS+Reality+Vision 握手成功 |
| 出口 IP | 直连 / 代理双对比 | 出口 IP 符合预期 |
| TLS 校验 | 逐步去掉 `allowInsecure` | 证书校验通过（chrony 已对时） |

## 阶段三：eMMC 安装（仅在 U 盘全绿后）

```text
openwrt-ddbr 全盘备份 → 确认备份文件可读
  → dump boot0 / boot1 / U-Boot 分区各一份，记 sha256
  → U 盘系统里进「晶晨宝盒 → 安装」
  → 上传 kit 里的 .img.gz（或先拷到 /mnt/mmcblk2p4 再选本地文件）
  → 勾选「写入 bootloader」（已授权）
  → 重启，拔 U 盘
  → 重跑阶段一 1–10 项验证
```

**要点：**

- 安装入口已随镜像烤入（`luci-app-amlogic`，预置 `write_bootloader=1`、`shared_fstype=btrfs`）；命令行等价路径是 `/usr/sbin/openwrt-install-amlogic`（flippy 原版把它软链成 `/root/install-to-emmc.sh`）。
- 宝盒**在线升级刻意关闭**（`amlogic_firmware_tag` 设为永不命中的关键字），所以「检查更新」报「无匹配 tag」是预期行为，不是故障；装固件靠上传/本地文件。
- 写 bootloader 会覆盖现役 U-Boot。若新固件起不来，用 openwrt-ddbr 备份或阶段三开头 dump 的 boot0/U-Boot 回写，再不行走 TTL。
- 分区布局由 packit 固定为 `fat32 boot(384M) + btrfs rootfs(2048M)`，与现役 flippy 的 `512M/960M/960M/4.6G` 不同；eMMC 7.3G 会有未分配尾部余量，需要时再扩 p2。

## 回滚

| 场景 | 动作 |
|---|---|
| U 盘启动失败 | 拔 U 盘，现役 eMMC 未动，直接恢复 |
| eMMC 安装后异常 | openwrt-ddbr 备份恢复；必要时 TTL 串口介入 |
| 内核 6.12.121 专属异常（eMMC / USB / 网卡） | 只改 `openwrt_kernel: 6.12.120`（或 119），**rootfs 不重编**，重新打包验证 |
| 配置迁移遗漏 | 按 `n1-current-state.md` 清单逐项补；不整文件导入现役配置 |

## 与 RAX 刷机纪律的对应

| RAX 纪律 | N1 对应 |
|---|---|
| preloader / FIP 矩阵、BL2×FIP 配对 | N1 不动 bootloader，简化为单线 |
| recovery → sysupgrade 两段式 | U 盘先行 → eMMC 安装两段式 |
| CH341A / TTL 救回 | TTL 串口（预留，不预先使用） |
| 28MB 风险线 | 不适用（eMMC 空间充裕，`openwrt_size=384/2048`） |
| kit 三件套 + 溯源件 | `n1-flash-kit` + build-info（见 `n1-build-design.md`） |
