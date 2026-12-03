# RAX3000M .config 包选择解读

> 依据仓库根 `.config`（2026-11-29 定稿，2026-12-03 校正两处注释）与
> `85a5db6` 合并记录。本文解释“为什么选这些包”，不重复罗列全部 `CONFIG_*`。

## 一、总原则

`main` 分支是**能力型固件**：构建层只提供包、内核模块、feed 与防呆校验，
不写入任何节点凭据、订阅地址或协议参数。设备是 NAND / 512MB RAM 量级，
不做 K2P A2 那种 16MB NOR 的极限精简。

## 二、目标与包管理

```
CONFIG_TARGET_mediatek=y
CONFIG_TARGET_mediatek_filogic=y
CONFIG_TARGET_MULTI_PROFILE=y
CONFIG_TARGET_DEVICE_mediatek_filogic_DEVICE_cmcc_rax3000m=y
CONFIG_TARGET_PER_DEVICE_ROOTFS=y
CONFIG_USE_APK=y
CONFIG_PACKAGE_apk-mbedtls=y
```

- `TARGET_MULTI_PROFILE=y` 是设备符号存在的前提，缺了会被 defconfig 静默丢弃。
- 25.12 默认 apk，但仍显式写死：`base-files/Makefile` 依据 `CONFIG_USE_APK`
  决定生成 `/etc/apk/repositories.d/distfeeds.list` 还是 opkg 的 `distfeeds.conf`；
  预置换源脚本依赖前者。
- `apk-mbedtls` 是包名（装 `/usr/bin/apk`），不是 `apk-tools`。

## 三、代理能力

| 包 | 作用 | 备注 |
|---|---|---|
| `luci-app-passwall` | 代理主程序 / LuCI | 来自 `passwall` feed；旧 `xiaorouji` 主源已删除 |
| `xray-core` | 代理内核 | `passwall_packages` 在 `feeds.conf.default` 末尾**不覆盖**官方同名包（见 §七）；`luci-app-passwall` 仅第三方主源提供 |
| `v2ray-geoip` / `v2ray-geosite` | 分流数据 | PassWall 的 LUCI_DEPENDS 不含，必须显式勾；装到 `/usr/share/v2ray/` |
| `dnsmasq-full` | DNS + nftset | 与 `dnsmasq` 都 PROVIDES dnsmasq；显式勾 full 让 defconfig 自动取消默认 |
| `smartdns` | 可选 DNS 加速 | 同名包实装**官方 46.1-r1**（c091498 manifest 实证）；PassWall `INCLUDE_SmartDNS` 组件亦会带入，显式勾仅作保险 |
| `chrony` / `luci-app-chrony` | 时间同步 | TLS 证书校验依赖准确时间；首启脚本停用 busybox `sysntpd` 避免双客户端 |
| `ca-bundle` | 证书信任链 | 严格校验（`skip-cert-verify=false`）依赖它；精简清单已确认保留 |

geo 数据实装**官方 feed 版本**（c091498 manifest 实测：geoip 202610050438-r1 / geosite
20261009101206-r1；`passwall_packages` 的 2026-11-26 新版并不生效——同名包按 feeds
顺序装官方版）。烤入旧版无碍：首启 `zz-rax3000m-passwall` 把更新源换成 jsdelivr CDN
+ 每日 4:00 自动更新，首更即换新。

## 四、网络与系统能力

按现网用途保留：DDNS（现网仅 3322.org 在用；no-ip.com 条目 2026-11-29 拍板弃用，
`ddns-scripts-services` 含双 provider 仅作备选）、WoL/etherwake、ksmbd-server（现网同款；不引入 samba4 全家桶）、
filebrowser、p910nd、ttyd、sqm + qos、mwan3、upnp、microsocks、adblock、statistics、
attendedsysupgrade、commands、advanced-reboot、wireguard / tailscale / frpc、aria2 / transmission。

- LuCI 全中文：`CONFIG_LUCI_LANG_zh_Hans=y` 让各 `*-zh-cn` 翻译包默认选中。
- Docker 已去掉（2026-11-29 拍板）：512MB RAM 跑容器吃力，且省编译时间与体积。

## 五、性能与调优

- BBR：`CONFIG_PACKAGE_kmod-tcp-bbr=y`。裸 `CONFIG_TCP_CONG_BBR=y` 不是 buildroot Kconfig 符号，
  会被 defconfig 丢弃；选 kmod 包才是安全路径。
- CAKE：`kmod-sched-cake` 由 `sqm-scripts` 的 DEPENDS 自动带入。
- 开机参数：`files/etc/sysctl.d/99-rax3000m-tuning.conf` 设
  `tcp_congestion_control=bbr`、`default_qdisc=cake`、`tcp_fastopen=3`、`tcp_mtu_probing=1`。
  kmodloader 先加载模块，`/etc/init.d/sysctl`（START=11）再应用配置，故开机即生效。

## 六、为什么不做 K2P 式精简

`85a5db6` 合并 `k2p-a2-minimal` 时**刻意未带入**以下 K2P 专属精简：

- `bash` / `wget-ssl` / `ip-full` → `ip-tiny` / `kmod-crypto-hw-eip93` not set：
  这些是 16MB NOR 的空间账；RAX3000M 是 NAND，不适用。
- NTP 国内上游：本分支用 chrony，K2P 用 sysntpd，机制不同；现网时间同步已正常。

带进来的只有通用项：workflow apt 重试、无线 radio+SSID 双层启用、dropbear 解绑，以及文档化经验。

## 七、defconfig 机制备忘

- target `DEFAULT_PACKAGES` 注入项写显式 not set 后，defconfig 会回填 `=m`：
  包会被构建但不装进镜像。CI 防呆只拦 `=y`，拦 `=m` 会永远失败。
- kmod 的 `DEPENDS` 会拖进一串依赖；manifest diff 时逐包核对预期清单。
- 虚拟包替换：`ip-tiny` 与 `ip-full` 共享虚拟包 `ip`（本分支未采用）。
- feed 同名包规则：`scripts/feeds install` 按 feeds.conf **顺序首个提供者生效**——
  官方 feed 在前，`passwall_packages` 追加在后**不覆盖**同名包（c091498 构建实证，
  修正此前"末尾优先装第三方版本"的预期）。要装第三方新版需把该源在 feeds.conf 置前
  或对同名包 `scripts/feeds install -f`（可选优化，暂未做）。

## 八、变更纪律

1. 增删包后同步更新 workflow 的 `Verify target device` 校验项。
2. 用 manifest diff 对比上一版，确认增删项与预期一致。
3. SHA256 三方核对：构建产出 `sha256sums` ↔ 下载文件 ↔ 本地档案。
4. 不把节点域名 / 订阅 / UUID 写进 `.config` 或文档。
