本 kit 为 OpenWrt v25.12.7 armsr/armv8 rootfs + flippy 6.12.122 内核，
经 ophub 打包器生成的斐讯 N1（S905D）旁路由固件。构建管线：`noisyle/rax3000m-build`（n1-s905d-minimal 分支）。

## 文件清单与用途

| 文件 | 角色 | 用途 |
|---|---|---|
| `openwrt_amlogic_s905d_k6.12.122_<date>.img.gz` | 系统镜像（bootfs + rootfs 完整磁盘镜像） | U 盘启动验证 / 晶晨宝盒安装到 eMMC；首启 LAN 192.168.188.1 |
| `openwrt-armsr-armv8-generic-rootfs.tar.gz` | rootfs 原料（注入内核前；本地产物名不含版本段） | 溯源/复现：打包器输入件，不含 flippy 内核，不可直接刷机 |
| `build-info.txt` | 构建坐标 | 源码 tag/commit、内核版本、uhttpd 版本、packer commit、宝盒版本/commit、action 版本、镜像 sha256 |

## 使用注意

- **旁路由拓扑**：单 eth0，LAN 192.168.188.1，网关指向上游 192.168.188.254；客户端网关/DNS 需指向 N1。首启已注入兜底 DNS 上游 `.254`，如解析失败查 `logread | grep dnsmasq`。
- **U 盘先行**：先在 U 盘验证，确认 DNS/转发闭环后再写 eMMC。
- **刷前备份**：eMMC 先 `openwrt-ddbr` 全盘备份，并 dump `boot0`/`boot1` 与 U-Boot 分区；factory 分区（无线校准）勿动。
- **安装入口**：镜像已烤入晶晨宝盒（`luci-app-amlogic`），`/etc/config/amlogic` 预置 `amlogic_write_bootloader=0`、`shared_fstype=btrfs`，即**默认不覆盖 bootloader**（两步法第一步）。eMMC 起不来时再 `uci set amlogic.config.amlogic_write_bootloader=1` 后重装。宝盒「检查更新」报「无匹配 tag」是预期（在线升级刻意关闭），装固件靠上传本地 `.img.gz`。
- **内核版本口径**：镜像跑 6.12.122（flippy）。25.12.7 起 rootfs 自带内核也是 6.12.122，目录同名，打包器靠「先 `rm -rf /lib/modules/*` 再注入」保证只留 flippy 模块。
- **uhttpd 版本口径（供应链）**：本镜像应带 `2026.11.05~93b05e0b-r3`（`/ubus` 未认证堆破坏 RCE GHSA-788h-w5m4-j5xv 的修复版，随 OpenWrt 25.12.7 发布）。首刷后核对：
  ```sh
  grep -A1 '^P:uhttpd$' /usr/lib/apk/db/installed   # 期望 V:2026.11.05~93b05e0b-r3
  ```
- **BBR 实机自查**：BBR 模块在不在镜像里 ≠ 运行期真的启用（flippy 87+o 旧机就是模块在位、`sysctl.d` 也写了 `=bbr`，但启动时模块未就绪导致设置失败，实际跑 cubic）。刷机进系统后执行：
  ```sh
  sysctl net.ipv4.tcp_congestion_control    # 期望 bbr；若 cubic 见下
  sysctl net.core.default_qdisc              # 期望 fq_codel
  ```
  若显示 `cubic`，运行期修复：`modprobe tcp_bbr && sysctl -w net.ipv4.tcp_congestion_control=bbr`（仅对新连接生效）；要持久化则确认 `/etc/modules.d/` 含 `tcp-bbr` 且其在 `sysctl.d` 之前加载。注意 BBR 只作用于 N1 自身发出的 TCP（如 xray 出站），不加速旁路由转发的客户端流量。

## 溯源件

| 文件 | 说明 |
|---|---|
| `manifest` / `sha256sums` / `config.buildinfo` / `feeds.buildinfo` | OpenWrt 构建原生溯源件：`sha256sums` 覆盖 bin/targets 全量，`feeds.buildinfo` 记录实际使用的 feed commit |
| `kit-sha256sums.txt` | kit 内固件文件指纹（GNU sha256sum 格式，kit 目录内 `sha256sum -c` 校验） |

构建参数：OpenWrt v25.12.7 + 仓库根 `.config` + `files/` overlay + ophub packer（坐标见 build-info.txt；commit / run 号见标题行）。
