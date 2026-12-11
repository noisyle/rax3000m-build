# N1 刷机 Runbook（n1-s905d-minimal 分支，规划）

> 本分支尚未产出镜像。本文是刷机纪律预案，落地前须按 `n1-build-design.md` 完成 workflow 并实测。
> 适用：斐讯 N1（S905D），旁路由，单 eth0。打包器注入 U-Boot，写 eMMC 有变砖风险，**U 盘先行**是铁律。

## 铁律

1. **U 盘先行**：新镜像先写 U 盘启动验证，不直接覆盖现役 eMMC。
2. **openwrt-ddbr 备份**：动 eMMC 前用 openwrt-ddbr 全盘备份，确认备份可读再继续。
3. **不动 bootloader**：不写 U-Boot 分区。本分支只换 rootfs + 内核，现役 U-Boot 保持原样。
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
| 8 | `cat /etc/apk/repositories.d/distfeeds.list` | 清华镜像 |
| 9 | chronyc tracking | 已同步，时区 Asia/Shanghai |
| 10 | 负向检查 | 无 `luci-app-amlogic` / docker / dae / passwall（Layer 0 基线） |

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
  → 在 U 盘系统中执行 eMMC 安装（晶晨宝盒或等价工具）
  → 不勾选更新 bootloader / U-Boot
  → 重启，拔 U 盘
  → 重跑阶段一 1–10 项验证
```

**注意：** 用户确认不烤 `luci-app-amlogic`（无在线升级需求）。若打包器镜像因此不带晶晨宝盒 Web 界面，eMMC 安装须改用 U 盘系统内的命令行工具或 openwrt-ddbr 的恢复流程，**不得为了安装方便临时加回在线升级包**——那会改变包集基线。具体工具链须在实际产出镜像后确认。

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
