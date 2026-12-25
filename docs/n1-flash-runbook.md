# N1 刷机 Runbook（n1-s905d-minimal 分支，规划）

> 本分支尚未产出镜像。本文是刷机纪律预案，落地前须按 `n1-build-design.md` 完成 workflow 并实测。
> 适用：斐讯 N1（S905D），旁路由，单 eth0。打包器注入 U-Boot，写 eMMC 有变砖风险，**U 盘先行**是铁律。

## 铁律

1. **U 盘先行**：新镜像先写 U 盘启动验证，不直接覆盖现役 eMMC。
2. **openwrt-ddbr 备份**：动 eMMC 前用 openwrt-ddbr 全盘备份，确认备份可读再继续。
3. **bootloader：先不写，起不来再写（两步法，2026-12-12 定）**：上游 `luci-app-amlogic` 默认 `amlogic_write_bootloader=0`，写/不写只是安装脚本的第 1 个参数（`no` 时打印 `Did not change the original bootloader.`），**不是安装前置**；脚本自己会先 `dd` 备份主区前 4MB 到 `/root/BackupOldBootloader.img`。步骤：① ddbr 全盘备份并确认可读 + `boot0`/`boot1`/U-Boot 各 dump 一份记 sha256（注意：`/root/BackupOldBootloader.img` 是安装脚本在 2024-01 写现役固件前留存的**安装前快照**，sha256 = `ef457c81…`，只作历史对照，不代表当前在跑的 U-Boot；现场 dump 的当前指纹另行记录）；② 以 `0` 安装，**不覆盖 U-Boot**，重启验证 eMMC 能否启动；③ 起不来 → 插 U 盘重装，把该项改 `1`（或命令行传 `yes`）一次写入。前提：TTL 串口在手、U 盘启动已验证。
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
| 1 | `uname -r` | `6.12.122-flippy-*`（确认注入内核生效；25.12.7 起 rootfs 自带也是 6.12.122，故靠 `-flippy` 后缀区分） |
| 2 | `ls /lib/modules/` | 只有 `6.12.122`，目录名与 `uname -r` 一致；`vermagic` 应带 `-flippy` |
| 3 | `ip addr` | br-lan = `192.168.188.1/24`，含 eth0；无 WAN、无 DHCP client on eth0 |
| 4 | `ip route` | default via `192.168.188.254`；另有两条额外内网静态路由（脱敏，按实机核对） |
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
  → 不勾选「写入 bootloader」（镜像预置 write_bootloader=0）
  → 重启，拔 U 盘，观察 eMMC 能否启动
  → 起不来：插回 U 盘，宝盒重装并勾选「写入 bootloader」，再重启
  → 重跑阶段一 1–10 项验证
```

**要点：**

- 安装入口已随镜像烤入（`luci-app-amlogic`，预置 `amlogic_write_bootloader=0`、`amlogic_shared_fstype=btrfs`）；命令行等价路径是 `/usr/sbin/openwrt-install-amlogic`，第 1 参数即 `yes`/`no`（flippy 原版把它软链成 `/root/install-to-emmc.sh`）。要临时写 bootloader，`uci set amlogic.config.amlogic_write_bootloader=1 && uci commit amlogic` 后重装即可。
- 宝盒**在线升级刻意关闭**（`amlogic_firmware_tag` 设为永不命中的关键字），所以「检查更新」报「无匹配 tag」是预期行为，不是故障；装固件靠上传/本地文件。
- 两步法的判据：**eMMC 起不来且屏幕停在 U-Boot 提示/黑屏** → 多半是旧 U-Boot 读不懂新 `boot.scr`，重装并写 bootloader；**能进内核但挂根失败** → 是分区/rootfs 问题，写 bootloader 也救不了，回 ddbr 备份。
- 写 bootloader 会覆盖现役 U-Boot。覆盖前**现场 dump 的当前 U-Boot**才是退路；`BackupOldBootloader.img` 是 2024-01 安装前快照，不代表当前版本。现役机 eMMC 节点为 `/dev/mmcblk2`（`PARTITION_CONFIG=0x00`，从用户区引导），不是 `/dev/mmcblk0`。恢复正道是 U 盘启动后重跑宝盒/安装脚本重写 U-Boot + 分区表；U-Boot 损坏到无法 U 盘启动时再走 TTL / USB Burning Tool。切勿裸 dd `S905D-PhicommN1-bootloader.img`（其 MBR 全空）。
- 分区布局由 packit 固定为 `fat32 boot(384M) + btrfs rootfs(2048M)`，与现役 flippy 的 `512M/960M/960M/4.6G` 不同；eMMC 7.3G 会有未分配尾部余量，需要时再扩 p2。

## 回滚

| 场景 | 动作 |
|---|---|
| U 盘启动失败 | 拔 U 盘，现役 eMMC 未动，直接恢复 |
| eMMC 安装后异常 | openwrt-ddbr 备份恢复；必要时 TTL 串口介入 |
| 内核 6.12.122 专属异常（eMMC / USB / 网卡） | 改 `KERNEL_VER: 6.12.121`（镜像名断言与 packer 参数同源，一处改完），**rootfs 不重编**，重新打包验证 |
| 配置迁移遗漏 | 按 `n1-current-state.md` 清单逐项补；不整文件导入现役配置 |

## 阶段四：运行期纪律（eMMC 装完之后）

**禁止 `apk add kmod-*`。** 依据（详见 `n1-project-comparison.md` §9.2）：

- 镜像 apk 数据库里的 kernel 是 `6.12.122~<hash>`，实际运行的是 `6.12.122-flippy-<n>+o`——版本号相同但 hash/vermagic 不同，官方源的 kmod 依赖求解仍会失败（`n1-project-comparison.md` §9.2.1）。
- 即使强塞，flippy 内核的 vermagic 与官方 ko 不符，`insmod` 会 `invalid module format`。
- packit 已 `rm -rf ./lib/modules/*` 再注入 flippy 全量模块（2971 个 `.ko`），常用能力基本齐备。

缺模块时的正确顺序：

```sh
# 1. 先查是否已有（含 builtin）
find /lib/modules/$(uname -r) -name '<name>.ko*'
grep '<name>' /lib/modules/$(uname -r)/modules.builtin
# 2. 有则直接加载
modprobe <name>
# 3. 没有 → 换含该模块的 flippy 内核 tag（整包升级 boot+dtb+modules），
#    或自编同版本内核与模块；不要在设备上装官方 kmod。
```

其它运行期禁令：

- 不做 `apk upgrade` 全量升级（kernel/kmod 被钉版本，升级只会制造版本错位）；只按需升级单个用户态包。
- 内核升级走宝盒/`openwrt-kernel` 的三件套整包替换，升级后确认 `uname -r` 与 `/lib/modules/` 目录同名。

## 与 RAX 刷机纪律的对应

| RAX 纪律 | N1 对应 |
|---|---|
| preloader / FIP 矩阵、BL2×FIP 配对 | N1 默认不写 bootloader（两步法第一步），简化为单线 |
| recovery → sysupgrade 两段式 | U 盘先行 → eMMC 安装两段式 |
| CH341A / TTL 救回 | TTL 串口（预留，不预先使用） |
| 28MB 风险线 | 不适用（eMMC 空间充裕，`openwrt_size=384/2048`） |
| kit 三件套 + 溯源件 | `n1-flash-kit` + build-info（见 `n1-build-design.md`） |
