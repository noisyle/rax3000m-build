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

> **2026-12-08 现状**：本节为 run#11 全功能烤入时代的清单留档；现役形态见
> `rax3000m-proxy-integration.md` §二/§七——run#19 实机运行时装回成功（PassWall
> 26.12.1 + sing-box 1.14.8，金标准验收通过）；run#20 起只烤 app 清单缺口三件
> （chinadns-ng/dns2socks/tcping，passwall_packages 钉版 feed 供料），ipt2socks /
> geo / app / 核心全部运行时渠道（2026-12-08 二次审计，源码依据见该文 §二注）。
> **2026-12-10 反转**：app + i18n 一并烤入（passwall_luci 钉版 tag 26.12.1-1）——
> LuCI 软件页对第三方签名 apk 实测拒装（UNTRUSTED signature，package-manager.js
> 无 `--allow-untrusted` 开关），app 是重刷恢复路径上唯一无法页面化的步骤；
> 连带 ip-tiny→ip-full 反转（app `LUCI_DEPENDS` 含 `+ip-full`，world 冲突）；
> INCLUDE_ 组件全钉 off（aarch64 上 SingBox/Xray 等 default y 会 select 官方核心
> 包拖 kmod-inet-diag 死路）。geo/核心仍运行时（软件页 / App Update 页可装）。
> **2026-12-10 晚定稿（run#23 实机）**：核心方向 sing-box → **xray**——sing-box
> App Update 在本机结构性死路（api.lua to_move 裸 df pre-check：87MB 二进制 >
> overlay 卷 df 上限 ~80M，永不通过；UBIFS 压缩实际可装但检查不认，机制详见
> proxy-integration §七勘误段）；xray 25MB zip 必过 + **unzip 烤入**（api.lua 解
> zip 唯一工具，busybox 无 applet，官方 feed ~170KB）→ App Update 全页面实证。
> 隐性依赖审计同步定稿：openssl-util/geoview/haproxy/bash 均不烤（触发面默认关
> 或失败路径自带指引）。核心选择机制：节点 `type` 字段绑核心，订阅 vless 默认链
> xray 优先（subscribe.lua），重拉订阅自动翻转。

| 包 | 作用 | 备注 |
|---|---|---|
| `luci-app-passwall` | 代理主程序 / LuCI | 2026-12-10 起烤入（passwall_luci 钉版 feed）；旧 `xiaorouji` 主源已删除，现役供体 = `Openwrt-Passwall/openwrt-passwall` |
| `luci-i18n-passwall-zh-cn` | app 中文界面 | 随 app 烤入（同第三方签名，页面同样拒装） |
| `xray-core` | 代理内核 | `passwall_packages` 在 `feeds.conf.default` 末尾**不覆盖**官方同名包（见 §七）；不烤（官方包 kmod-inet-diag 死路），核心走 App Update 页。**2026-12-10 晚起为现役核心**（26.11.9 App Update 全页面实机验证；sing-box 降级为「hysteria2/tuic 节点才需要、scp 手动装」——见上注）。另注：烤入清单新增 `unzip`（App Update 解 xray zip 的隐性依赖，见 §三 unzip 行） |
| `unzip` | zip 解包（PassWall App Update 依赖） | **2026-12-10 晚起烤入（隐性依赖审计唯一烤入项）**：api.lua 对 zip 后缀写死 `tools_name="unzip"` + `command -v unzip` 硬探测，无 fallback（7z/bsdtar/python-zipfile 均不被识别），busybox 无 unzip applet；xray 官方 release 全是 zip → 不烤则核心页面化渠道死。官方 feed unzip 6.0-r9（~170KB，官方签名）。审计其余候选均不烤：openssl-util（节点编辑页手动抓 TLS 指纹用——失败时前端 alert 自带「Requires OpenSSL」指引非静默，订阅路径不触达，闭包 ~1.9MB 含 libopenssl3 首次引入 OpenSSL 攻击面）；geoview/haproxy（功能开关默认关，enable_geoview/balancing_enable）；bash（全系统零调用点，1.6MB 闭包零收益） |
| `v2ray-geoip` / `v2ray-geosite` | 分流数据（仅 `_shunt` 分流节点需要） | PassWall 的 LUCI_DEPENDS 不含；官方 feed 的 `net/v2ray-geodata` 提供两包，重刷后 LuCI 软件页直接可装（官方签名页面可装性 12-09/12-10 实测），不烤入（静态快照会过时） |
| `dnsmasq-full` | DNS + nftset | 与 `dnsmasq` 都 PROVIDES dnsmasq；显式勾 full 让 defconfig 自动取消默认 |
| `smartdns` | 可选 DNS 加速 | 同名包实装**官方 46.1-r1**（c091498 manifest 实证）；PassWall `INCLUDE_SmartDNS` 组件亦会带入，显式勾仅作保险 |
| `chrony` / `luci-app-chrony` | 时间同步 | TLS 证书校验依赖准确时间；首启脚本停用 busybox `sysntpd` 避免双客户端；上游境内四源（uci-defaults #8，「服务→Chrony」页管理）；实测占用（12-09 run#21 设备）：安装 255 KiB，chronyd RSS ≈1 MiB（此前估算值已实测关闭） |
| `ca-bundle` | 证书信任链 | 严格校验（`skip-cert-verify=false`）依赖它；精简清单已确认保留 |

geo 数据在官方 feed 由 `net/v2ray-geodata` 的 Makefile 生成两个包（geoip 202610050438-r1 /
geosite 20261009101206-r1，c091498 manifest 实证）。**2026-12-08 二次审计起不再烤入**：
`app.sh` 只对 `_shunt` 分流节点检查 geo 文件，普通 VLESS 节点的 chnroute 分流走文本
IP 表（`ispip.clang.cn` / `gaoyifan/china-operator-ip`）；**勘误（2026-12-09 实机）**：
geo 自动更新默认关闭（`0_default_config` 里 `geoip_update=0`/`geosite_update=0`，且
`update_week_mode` 未设导致更新 cron 不写入），所以烤入的 geo 是**会静默过时的静态
快照**，而不是「会被每日 4:00 更新覆盖」——需要时
`apk add v2ray-geoip v2ray-geosite` 一条命令直装（官方源，实机验证）。
（2026-12-08 复核：官方 feed 确有 `v2ray-geoip/geosite`——模糊搜索实证；当日早些用
`apk search "^name$"` 精确匹配误判 MISSING 系该语法在本镜像不可信，`^curl$` 连官方
必有的 curl 都找不到，判官方源有无以 apk 依赖解析/模糊搜索为准。）

## 四、网络与系统能力

> 本节为 2026-11-29 全功能版（c091498）的选包清单，作能力参考；现役清单以仓库根 `.config` 为准。

**kmod 供给铁律（2026-12-10 实机定案）**：内核模块**只能构建侧烤入，运行时渠道不可得**——
官方 25.12.6 release feed 不发布 kmod 供体（targets feed 仅 ~91 个设备级包、无 kmod 文件；
base 索引 10130 包中 0 个仓库 kmod），且官方内核 ABI（`kernel-6.12.112~f0a7348f`）与
自建内核 ABI（`~0b9832e8`）不同（.config 差异进入 ABI 哈希，与 §六 kmod-inet-diag
现象同源）——即便官方源有对应 kmod 也会因 ABI 失配拒装。实机触发案例：USB 插盘测试
（thinkplus 32GB @USB3.0 SuperSpeed 枚举正常）但镜像缺 `kmod-usb-storage`/`-uas`，
`apk add` 报 no such package；因此 run#22 起烤入 USB 存储组：
`kmod-usb-storage` + `kmod-usb-storage-uas` + 常见盘格式 `kmod-fs-ext4/vfat/exfat/ntfs3`
+ `block-mount`（挂载助手），合计 ~1MB 量级。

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

### MTK 优化集（2026-12-08 项目目标「集成 MTK 相关优化」，mzwrt 同款）

- `CONFIG_PACKAGE_kmod-nft-offload=y`：fw4 flowtable 内核支撑，`flow_offloading_hw`
  （MT7981 PPE 硬件 NAT）必需；DEVICE_PACKAGES 不含它，必须显式勾选（mzwrt workflow 同款校验）。
- `OPENSSL_ENGINE` 显式关闭（mzwrt 同款）：规避 MTK `/dev/crypto` 不稳路径。
  **run#14 教训**：25.12 上这行 not set 会被 `make defconfig` 回填 =y（mzwrt
  workflow 注释同款实测），保持关闭靠 build.yml Defconfig 步的**二次钉线**
  （defconfig → sed 钉回 → 二次 defconfig → 复验）；`OPENSSL_WITH_DEPRECATED`
  默认 y 作为与官方 feed 包的兼容垫（build.yml 校验防漂移）。
  注意：engine 关闭后本地 libopenssl 与官方源编译的 engine-enabled 库存在理论
  ABI 分叉（openssl Config.in help 明示）——实际风险低（ENGINE API 只有显式
  加载引擎的应用才用，普通 TLS 握手不走它），mzwrt 用户群在同基座上无事故
  报告；若运行时 apk 出现 ENGINE 符号链接错误，退路 = 删掉钉线清单里这一项。
- TLS compression：**无需配置**——符号 `OPENSSL_WITH_COMPRESSION` 无 default = 默认 n（CRIME 缓解上游已达成）。
- uci 侧（`99-rax3000m-custom` #7）：`flow_offloading` + `flow_offloading_hw` + `packet_steering`
  全开——OpenWrt 原生默认全关，不预置则相对 mzwrt 固件 NAT 吞吐回退。双路径设计：
  DIRECT 流吃 PPE 硬件转发，代理流不走 offload（走内核 BBR）属正常。
- sysctl 侧（`99-rax3000m-tuning.conf` mzwrt 同款段）：conntrack 32768（省 ~10MB）、
  min_free_kbytes 16MB 水位、TCP 窗口 8MB、`slow_start_after_idle=0`（跨境长肥管道）。
- **qdisc 偏差点更新（2026-12-08 run#19 实机核验）**：qdisc 沿用 **fq_codel**——
  原 cake 方案的载体 `kmod-sched-cake` 由 sqm-scripts 带入，而 sqm 已随 PassWall
  构建撤出；写 cake 在无模块时 **ENOENT 且 busybox sysctl -p 会中止后续全部行**
  （实机实证：cake 之后 fastopen/mtu_probing/conntrack/rmem/wmem 全没生效）。
  修正 = qdisc 行移至文件末尾 + 改 fq_codel；重装 sqm 时回 cake。
- 待评估（未实施）：`wpad-openssl` 换装（WPA3/802.11r 全量功能，mzwrt 同款；当前
  开放网络场景无需求，上 WPA3 时再评估）。

## 六、为什么不做 K2P 式精简

`85a5db6` 合并 `k2p-a2-minimal` 时**刻意未带入**以下 K2P 专属精简：

- `bash` / `wget-ssl` / `kmod-crypto-hw-eip93` not set：
  这些是 16MB NOR 的空间账；RAX3000M 是 NAND，不适用。
- ⚠️ `ip-full`→`ip-tiny` 精简已于 2026-12-10 **反转为 ip-full**：luci-app-passwall
  烤入路线下两者 world 冲突（app `LUCI_DEPENDS` 含 `+ip-full`；12-09 运行时装机
  实证 `apk del ip-tiny` 才能装 app）。K2P 式精简在本机 NAND 上本无必要，为页面
  可装性让路。
- NTP 国内上游：✅ 2026-12-08 已落地——chrony 境内四源（ntp.aliyun.com ×3 +
  time1.cloud.tencent.com，沿 K2P `99-k2p-custom` #5 同款选源，uci-defaults #8 固化，
  run#19 实机已热切）。LuCI 归属「服务→Chrony」；「系统→时间同步」页属已停用的
  sysntpd，显示未启用属预期，勿混淆。

带进来的只有通用项：workflow apt 重试、无线 radio+SSID 双层启用、dropbear 解绑，以及文档化经验。

## 七、defconfig 机制备忘

- target `DEFAULT_PACKAGES` 注入项写显式 not set 后，defconfig 会回填 `=m`：
  包会被构建但不装进镜像。CI 防呆只拦 `=y`，拦 `=m` 会永远失败。
- kmod 的 `DEPENDS` 会拖进一串依赖；manifest diff 时逐包核对预期清单。
- 虚拟包替换：`ip-tiny` 与 `ip-full` 共享虚拟包 `ip`（本分支未采用）。
- feed 同名包规则：`scripts/feeds install` 按 feeds.conf **顺序首个提供者生效**——
  官方 feed 在前，第三方 feed 追加在后**不覆盖**同名包。要装第三方新版需把该源在
  feeds.conf 置前，或对同名包 `scripts/feeds install -f`。

## 八、变更纪律

1. 增删包后同步更新 workflow 的 `Verify target device` 校验项。
2. 用 manifest diff 对比上一版，确认增删项与预期一致。
3. SHA256 三方核对：构建产出 `sha256sums` ↔ 下载文件 ↔ 本地档案。
4. 不把节点域名 / 订阅 / UUID 写进 `.config` 或文档。
