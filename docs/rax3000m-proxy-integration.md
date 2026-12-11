# RAX3000M PassWall 代理集成与编译侧约定

> 本文讲**构建侧如何供料 PassWall**、运行时安装路线，以及切换服务端节点时要对齐的参数。
> 凭据、订阅地址、节点域名一律脱敏，不在仓库中留存。
>
> **2026-12-08 状态**：run#19 基础镜像 + 运行时装回已在实机完成并通过金标准验收
> （PassWall 26.12.1 + sing-box 1.14.8，主节点 JMS VLESS+Reality，出口 IP 双对比通过，
> google generate_204=204）。当天二次审计后定案 run#20 起「只烤 app 清单缺口三件，
> app / 核心 / geo 全部运行时」（见 §二/§七）。
>
> **2026-12-09 状态**：run#21（25.12.6 r33311）实机刷入 + 按 §七 配方运行时装机完成
> （app 26.12.1-r1 + i18n + sing-box 1.14.8 + geo 官方源；装机新踩两坑 + nft 链缺失
> 修复见 §七 12-09 晚记录）；透明代理经「上游纯净对照」在 OUTPUT 与 PREROUTING
> 双路径实锤（验证前提见 §四 附注）。
>
> **2026-12-10 状态**：供给形态反转——app + i18n 烤入固件（passwall_luci 钉版
> feed，见 §二），动机与实测依据 = LuCI 软件页对第三方签名 apk 拒装；重刷恢复
> 路径随之全页面化（见 §七「重刷后恢复路径」）；连带 ip-tiny→ip-full 反转。

## 一、构建层与运行层解耦

`.config` 和 workflow 只提供"能力"：feed、辅助小件、DNS、时间同步与内核模块。
它们**不包含**节点地址、UUID、订阅 URL 或协议参数。因此服务端换节点/换协议时，
构建层不需要改动；只改 PassWall 里的节点配置即可。

PassWall 供给演进（实录见 §七）：

1. run#12/#13：全家 `=m`（只编 .apk 不进镜像，`passwall-apk` artifact 兜底）；
2. `9533320`：全撤（纯基础镜像优先，缩短构建耗时）；
3. **2026-12-08（现役）**：先按「缺口小件全烤入」供料，再做二次审计收敛为
   **只烤 luci-app-passwall 的 LUCI_DEPENDS 缺口三件**（chinadns-ng / dns2socks /
   tcping，官方 feed 没有）；ipt2socks、geo 数据、app、核心全部走运行时——
   判据是「装 app 时官方源是否装得到、当前用法是否离不开」。

## 二、构建侧已就绪的能力（run#20+ 现役形态）

| 层 | 内容 | 来源 |
|---|---|---|
| 烤入·底座 | dnsmasq-full（nftset）、kmod-nft-tproxy/-socket/-nat/-tun、kmod-tcp-bbr、kmod-nft-offload | 官方 feed |
| 烤入·缺口小件 | chinadns-ng / dns2socks / tcping（合计 ~286KB） | `passwall_packages` 钉版 feed `1ad2270`（**官方 feed 无**；三件恰好 = `luci-app-passwall` 26.12.1 `LUCI_DEPENDS` 里官方源装不到的部分） |
| **烤入·app + i18n（2026-12-10 反转）** | luci-app-passwall + luci-i18n-passwall-zh-cn | `passwall_luci` 钉版 feed `7b42a315`（= tag `26.12.1-1`，与 12-09 实机运行时装机同版）。动机：LuCI 软件页对第三方签名 apk 实测拒装（`UNTRUSTED signature`，`package-manager.js` 无 `--allow-untrusted` 开关），app 是重刷恢复路径唯一无法页面化的步骤；INCLUDE_ 组件全钉 off（aarch64 上 SingBox/Xray 等 default y 会 select 官方核心包拖 kmod-inet-diag 死路）；连带 ip-tiny→ip-full 反转（`LUCI_DEPENDS` 含 `+ip-full`） |
| **烤入·unzip（2026-12-10 晚定稿）** | unzip 6.0-r9（~170KB） | 官方 feed。**App Update 解包的隐性依赖**：api.lua 对 zip 后缀写死 `tools_name="unzip"` + `command -v unzip` 硬探测（无 fallback 到 7z/bsdtar），busybox 无 unzip applet，xray 官方 release 全是 zip——不烤则 App Update 装 xray 直接死。隐性依赖全量审计（12-10 设备对表）仅此一项烤入：openssl-util（手动抓 TLS 指纹，失败时前端 alert 自带「Requires OpenSSL」指引，订阅路径不触达）、geoview/haproxy（功能开关默认关）、bash（零调用点）均不烤 |
| 运行时·geo 数据（可选） | v2ray-geoip / v2ray-geosite（官方 feed 的 `net/v2ray-geodata` 提供） | 不烤入：`app.sh` 只对 `protocol=_shunt` 分流节点检查 geo；普通 VLESS 的 chnroute 走文本 IP 表；geo 自动更新默认关闭，烤入的快照会**静默过时**。重刷后 **LuCI 软件页直接装**（官方签名，页面可装性实测）或 `apk add v2ray-geoip v2ray-geosite`（2026-12-09 官方源直装实机验证） |
| 烤入·预置 | `files/etc/uci-defaults/zz-rax3000m-passwall`：geo 更新源 jsdelivr 换源 + 每日 4:00 cron。**2026-12-10 起 app 烤入 → 首启时 passwall 配置已由 app 的 uci-defaults 生成 → 脚本 guard 通过自动生效**（首启即预置，无需手动补 §七 第 8 步）；rc.local 幂等护栏继续兜底 | 仓库 `files/` |
| 运行时·核心 | **xray 裸二进制（2026-12-10 晚定稿，run#23 实机全页面验证）**：App Update 页直下（XTLS/Xray-core，api-cache 元数据→GH release 直链，支持 `gh_proxy_url` 前缀；zipped=zip → 依赖烤入的 unzip），26.11.9 arm64 二进制 32.9MB 实占 ~13M。**vless 订阅默认链 xray 优先**（subscribe.lua `DEFAULT_VLESS_TYPE`：has_xray→xray）——装好后重拉订阅，节点自动 type=Xray | 运行时落 `/usr/bin/xray` |
| 烤入·其余 | chrony（TLS 时间前提，境内四源）、ca-bundle（严格证书校验）、BBR+fq_codel sysctl | 官方 feed / `files/` |

**二次审计砍掉的两项（2026-12-08 晚，源码级依据）**：

- `ipt2socks`（apk 26KB）：**不在 `LUCI_DEPENDS`**。它只被 app 的 Kconfig 选项
  `PACKAGE_luci-app-passwall_Nftables_Transparent_Proxy` 在**编译时装进镜像**时
  `select`，运行时 .apk 清单不含。
  ~~2026-12-10 起随烤入路线自动入镜像~~ **勘误（run#22 构建实证）**：`Nftables_TP`
  在 fw4 下 default y 确会 `select` ipt2socks + nftables + kmod 系，但 **kconfig
  select 不产生 feeds symlink**——ipt2socks 未列入 build.yml feeds install 时包
  元数据不存在，select 被**静默忽略**（config.buildinfo 无此行、镜像无此包、零
  报错零警告）→ **run#22 实际不含 ipt2socks**。build.yml 已补显式 install +
  Verify 正检，run#23+ 生效；对现用路径无影响——透明代理由核心的
  REDIRECT/TPROXY 承担（run#21 实测无 ipt2socks 启动 PASS），仅 Socks 节点类型
  理论需要。**run#23 manifest 复核：ipt2socks 1.1.4-r3 已在（203→204 唯一增量）。**
- `v2ray-geoip` / `v2ray-geosite`（镜像 ~5.2MB：apk 4.53+0.68MB）：
  `app.sh` 只在 `protocol=_shunt` 分流节点分支检查 `geoip.dat`/`geosite.dat`；
  普通 VLESS 节点的 chnroute 分流来自文本 IP 表（`ispip.clang.cn` /
  `gaoyifan/china-operator-ip`），不依赖 geo 文件。
  **勘误（2026-12-09 实机）**：geo 自动更新其实是**关闭**的——`0_default_config`
  里 `geoip_update=0` / `geosite_update=0`，且 `update_week_mode` 未设导致规则更新
  cron 不写入；所以「首启/每日 4:00 被 jsdelivr 覆盖」不成立，真实情况是烤入的
  geo 成为**会静默过时的静态快照**。代价仍是约 5.2MB 镜像 + CI 多两个 GitHub
  release 下载依赖，砍掉的理由不变，只是论据换掉。

按此收敛后镜像预算：run#19 基础镜像 12.50MiB + 三件小件（**实测 xz 增量 0.404MiB**：
chinadns-ng 511283→399564 / dns2socks 24705→17830 / tcping 65747→5724）≈
**12.90MiB**；2026-12-10 烤入反转再叠加：app+i18n（apk 876,027+17,682B，xz 后
估 ~0.35MiB）+ ip-full 顶替 ip-tiny（~+258KiB 跟随链 libbpf1+libelf1）+
USB 存储组（kmod-usb-storage/-uas + fs ext4/vfat/exfat/ntfs3 + block-mount，
~1MB 量级）= **14.25MiB（run#22 实测 14,942,478 B）**，距 fip-fit 28MB 安全线
仍有 ~13.7MB 余量（build.yml 体积门禁 warn>28 / fail>29 站岗；ipt2socks ~26KB
因 feeds install 漏建 symlink 未随 run#22 入镜像——select 静默忽略机制，见
上方勘误，build.yml 已修待 run#23 补齐）；geo（~5.2MB）与核心（83MB 未
strip 二进制落 /usr/bin，占 overlay 不占镜像）维持运行时。

## 三、PassWall 节点参数约定（脱敏，2026-12-08 实机复核）

> 当前订阅（JMS）的 VLESS 节点为 **VLESS + Reality**；下表为运行时实测字段。
> 字段名为 PassWall uci 选项（源：`util_xray.lua`/`util_sing-box.lua`，装机后可直接
> `grep` 本地 `/usr/lib/lua/luci/passwall/` 源码复核），LuCI 表单同名。

| 字段 | 取值 | 说明 |
|---|---|---|
| **section 类型** | **`config nodes '<id>'`（复数！）** | ⚠️ 写成 `node`（单数）时 `config_get_type` 不匹配 → 静默「运行于非代理模式」（run#19 实机踩坑；`app.sh get_config()` 判据是 `= "nodes" || = "socks"`） |
| type | `sing-box` | 该节点用哪个核心跑；sing-box 1.14.8 与 app 26.12.1 实机兼容 |
| protocol | `vless` | |
| address / port | 订阅提供 | |
| uuid | 订阅提供 | 不写入仓库 |
| transport | `tcp` | |
| flow | `xtls-rprx-vision` | 必填（Vision） |
| tls / reality | `'1'` / `'1'` | stream_security=reality |
| tls_serverName | 订阅 `sni` | Reality 伪装站点，严格校验 |
| reality_publicKey / reality_shortId | 订阅 `pbk` / `sid` | 必填，缺失握手失败 |
| fingerprint | `chrome` | uTLS 模拟；缺省即 chrome |
| 主节点引用 | `passwall.@global[0].node='<id>'` | **新版字段**；旧版 `tcp_node/udp_node` 不再触发代理模式 |

> OpenClash/mihomo 侧的 `client-fingerprint: chrome` 对应 PassWall 的 `fingerprint`
> 选项（缺省 chrome，可不写）。

## 四、验证方法（金标准，2026-12-08 实测数据）

1. **出口 IP 对比是金标准**：借 DNS 分流可一次跑双出口——
   - 境外 IP echo（`api.ipify.org`）走代理 → 应显示**节点服务器 IP**
     （run#19 实测 = `104.243.16.218`，即 c50s3 节点本尊）；
   - 国内 IP echo（`myip.ipip.net`，chnlist=direct）→ 应显示**本地 WAN 真实出口**
     （联通 IPv6）。
   两者不同才证明真实翻墙；`generate_204` 只证 TCP/TLS 通（作快速探针仍好用，
   run#19 实测 204）。
   **前提（2026-12-09 补，重要）**：WAN 上游是 K2P（其 ShellCrash 在跑）时，direct
   出口查询会被上游劫持污染——RAX 上 direct/socks5 同显节点 IP 未必是 RAX 自己在
   代理，可能是 K2P 接管的。金标准需在**上游无代理**时测：暂停 K2P ShellCrash 后
   复测（diag31），direct 出口 = 节点 IP（`23.106.129.49`）且 nft redirect counter
   真实增长 → 透明代理实锤；同法在 LAN 客户端（PREROUTING 路径）复测通过。
   ⚠️ K2P ShellCrash 会把 RAX 发往节点的隧道流量再套一层 clash（TCP 握手 1.2ms
   即被本地应答、Reality TLS 握手被拦），google 204 延迟 1.0s → 4–6s；主路由单层
   拓扑下无此问题（已确认未来只在主路由跑科学上网，不修 K2P）。
2. **时间先校准**：证书严格校验依赖系统时间；chrony 境内四源已固化（见
   package-selection §三）。
3. **回落页检查**：按节点域名访问应看到服务端回落内容——VLESS+TLS+fallbacks 正常形态。
4. **进程/规则态**：`/tmp/etc/passwall/bin/{sing-box,chinadns-ng}` 在跑 +
   `nft list table inet passwall` 有 dstnat/mangle 链 + 日志出现
   「代理 TCP/UDP 使用节点[P2 …]」。

## 五、变更影响矩阵

| 变更 | 是否改 `.config` / workflow | 是否改运行时 |
|---|---|---|
| 换节点地址 / UUID / 端口 | 否 | 是，改 PassWall 节点 |
| VMess+WS → VLESS+TLS+Vision | 否 | 是，改节点类型/flow/SNI |
| 新增代理核心包 | **是（不允许）**——核心不进构建，走运行时 | 是 |
| geo 更新源变更 | 否（zz overlay 已 jsdelivr 预置） | 是 |
| 证书 / 时间同步异常 | 否 | 查 chrony 与 ca-bundle |
| app 升级 | 否 | App Update 页 / GH release 覆盖装 |

## 六、核心与界面版本错位（2026-12-05 发现，2026-12-08 最终解）

| 项 | 事实 |
|---|---|
| 现象 | passwall feed 的 luci-app-passwall 生成的 Xray 配置含新语法（`version` 段/`finalRules`），官方 packages feed 的 xray-core 版本落后 → 核心校验失败起不来 → nft 规则 REDIRECT 到无人监听端口（流量黑洞，本机 wget 报 Operation not permitted） |
| 根因 | 同名包多 feed 供体时的取用顺序：xray-core 取官方版本、app 取第三方版本——两个 feed 版本节奏不同步 |
| ❌ 官方 apk 路线（2026-12-08 实证死路） | 官方 `sing-box` 包**硬依赖 kmod-inet-diag**，而上游 25.12 内核 `CONFIG_INET_DIAG is not set`（generic config-6.12 实证）→ 官方全源无此包 → 依赖解析必败（full/tiny 两变体同款 DEPENDS）；`apk add --force-broken-world` 是**静默空转**（world 记名、零文件落地，实机实证），勿用 |
| ✅ 最终解（已验收） | **sagernet 官方裸二进制**（sing-box-1.14.8-linux-arm64-musl.tar.gz，静态无内核耦合）：落 `/usr/bin/sing-box` 即被 app 识别（`global_app.sing_box_file` 默认路径）；PassWall「App Update」页可在线拉/升 |
| 伴生问题 | GH release 的 app .apk 依赖表完整（dns2socks/tcping/chinadns-ng 在列）——run#20 起烤入后 apk 依赖解析自动满足，app 可一条命令直装 |

## 七、运行时安装实录（2026-12-08 run#19，可直接照抄的配方）

前置：run#20+ 镜像已烤入三件缺口件（chinadns-ng / dns2socks / tcping），第 ① 步跳过。

1. **缺口小件**：run#20+ 镜像已烤入，跳过。老镜像（run#19 及以前）从
   `passwall-apk` artifact（run#13，与烤入同源同版）取 chinadns-ng / dns2socks /
   tcping（+ 仅 Socks 节点需要的 ipt2socks）`.apk` → `scp -O` 上机。
   ⚠️ scp 多文件时 Windows 反斜杠路径会成为远程文件名——逐个传 + 显式远程名。
2. **geo 数据（可选）**：`apk add v2ray-geoip v2ray-geosite`（官方源直装）。只有
   `_shunt` 分流节点 / geoview 规则需要；单 VLESS 节点可不装（chnroute 走文本表）。
3. **app + i18n**：GH release（`Openwrt-Passwall/openwrt-passwall`，tag `26.12.1-1`）
   的 `25.12+_luci-app-passwall-*.apk` + `25.12+_luci-i18n-passwall-zh-cn-*.apk` → 上机。
4. **一条事务安装**（其余依赖官方源自动补齐：coreutils 系/curl/ip-full/lua/
   luci-compat/luci-lib-jsonc/libuci-lua/microsocks/resolveip/lyaml；ip-full 顶替
   ip-tiny，ddns-scripts 的 `ip` 虚拟依赖由 ip-full 继续满足）：
   `apk add --allow-untrusted /tmp/luci-app-passwall-*.apk /tmp/luci-i18n-*.apk`
5. **核心**：sagernet release 二进制 → `/usr/bin/sing-box`（chmod 755；busybox 无
   `install` 命令用 cp+chmod）；或 LuCI「App Update」页在线下载。
6. **重启 rpcd**（新 ACL）+ **uhttpd reload**（新菜单）——app 自更新脚本
   `luci_update.sh` 同款逻辑。
7. **配置**：LuCI「服务→PassWall」导入订阅（base64 URI 原生支持），或 uci 直接建
   `nodes` 节点（字段表见 §三）+ `@global[0].node` + `enabled='1'` → restart。
8. **补规则自动更新**（⚠️ run#20+ 装机必做，2026-12-09 实机定案）：`files/` 的
   `zz-rax3000m-passwall` 只在**首启**执行，而本路线 app 是运行时装的——首启时
   `passwall` 配置不存在，脚本被自己的 guard `exit 0` 跳过，`update_week_mode` 从未
   写入，`/etc/crontabs/root` 为空，于是 **chnroute/chnlist/gfwlist 从不自动更新**
   （实机佐证：geoip_url 仍是默认 github 源、规则文件 mtime 停在 1970）。补一次即可
   （`app.sh start_crontab()` 依 `update_week_mode` 写 cron 行）：
   ```sh
   uci set passwall.@global_rules[0].update_week_mode=7   # 7=每天
   uci set passwall.@global_rules[0].update_time_mode=4:00
   uci commit passwall
   /etc/init.d/passwall restart
   ```
   之后 `/etc/crontabs/root` 出现 `0 4 * * * setsid lua .../rule_update.lua log all cron`。
   手动先跑一次：`lua /usr/share/passwall/rule_update.lua log all cron`
   （⚠️ 第二个参数只认逗号分隔的规则名 `chnroute,chnlist,...`，传 `all` 且不带
   `cron` 会因开关全 0 直接早退；带 `cron` 才回落到 uci 开关）。
9. **验收**：§四金标准。

**装机四坑（全部踩过）**：
- `kmod-inet-diag` 官方全源真空（见 §六）；
- `--force-broken-world` 静默空转——装不上就是装不上，别指望它；
- 节点 section 类型必须 `nodes` 复数（见 §三）；
- scp 多文件 + Windows 反斜杠路径 = 远程文件名劫持（见第 ① 步）。

**2026-12-09 实机复核（离线做不到的部分，全部通过）**

| 验证项 | 方法 | 结果 |
|---|---|---|
| 无 geo / 无 ipt2socks 能否启动 | `apk del v2ray-geoip v2ray-geosite ipt2socks` → restart | sing-box + chinadns-ng 在跑、nft 13 行、出口 `152.70.100.0`、google 204 |
| 冷启动（run#20 首启态） | `reboot` 后不干预 | uptime 2min 即 sing-box 起、代理/直连分离正常、规则与 cron 在 overlay 存活 |
| 三件 keeper 版本对齐 | `apk info -a` | `chinadns-ng-2025.08.09-r1` / `dns2socks-2.1-r3` / `tcping-0.3-r1` = run#13 artifact 同名同版（钉版 feed `1ad2270` 编出来就是这三件） |
| geo 官方源直装 | `apk add v2ray-geoip v2ray-geosite` | 装回 `202610050438-r1` / `20261009101206-r1`，`/usr/share/v2ray` 恢复 |
| ipt2socks 兜底路径 | run#13 artifact apk + `--allow-untrusted` | `/usr/bin/ipt2socks` 132024B 恢复 |
| 规则更新链路 | `rule_update.lua log all cron` | gfwlist 4484 / chnroute 4578 / chnroute6 1910 / chnlist 108115 条，geo 被正确跳过；jsdelivr 从路由器可达 |
| App Update 在线升级 | 拉 api-cache JSON → 下 arm64-musl asset → 解包运行 | JSON 338664B（`tag_name: v1.14.8`）；asset 30104029B；二进制 `sing-box 1.14.8 / go1.26.11 / with_musl` 可运行（未替换现网，最新版即当前版） |

⚠️ 规则更新期间代理会**短暂下线**（实测中途出口回落到直连 `23.106.129.49`，规则
更新完自动重启服务后恢复）——所以把定时更新放在凌晨 4:00 是合适的。

**实机验收存档（run#19）**：230 包、overlay 45.7M/85.3M（57%；大头 sing-box 83M
未 strip + geo 24.4M，将来紧张可换裁剪版或烤入 squashfs）、passwall boot enabled、
6 VLESS 节点（n1–n6）+ 主节点 n2、代理/直连出口 IP 分离（§四）。

**12-09 晚实录（run#21 实机装机，25.12.6 r33311-981c978eff / kernel 6.12.112）**

装机件：app `26.12.1-r1` apk 876,027B（`4ca4f9fd6cda62bf`）+ i18n zh-cn 17,682B
（`bbd518bd7fc7ca22`）+ sing-box 1.14.8 裸二进制（tar.gz `c46e33b267e1614f`，
30,104,029B → `/usr/bin/sing-box` 87,025,256B）+ geo 官方源直装。装后 229 包 /
52.9MiB，overlay 45.3M/85.1M（56%）。新踩两坑：

1. **ip-tiny world 冲突**：app 依赖 ip-full，run#21 镜像 world 显式钉 ip-tiny →
   `apk add` 报冲突。解法：`apk del ip-tiny` 后 `apk add --allow-untrusted` 两件
   成功（ip-full 自动补齐，ddns 的 `ip` 虚拟依赖由 ip-full 继续满足）。
2. **nft 标准链缺失**：`nftables.sh` `gen_nft_tables()`（~line 149）的
   「表已存在则跳过」守卫，导致 `inet passwall` 表存在时 4 个标准 hook 链
   （mangle_output/nat_output/dstnat/mangle_prerouting）不建，app.sh 规则插入全报
   `No such file or directory`。解法：`nft -f -` 补建 4 链 →
   `nft flush table inet passwall` → 重载 `PSW_RULE.nft`，109 条规则到位。
   （链名双轨制：标准名链 = hook 入口，`PSW_` 前缀链 = 规则主体，jump 互跳。）

配置预置：uci-defaults 生成 `/etc/config/passwall`（108 section，`myshunt` 分流 +
6 shunt_rules）+ 订阅 7 节点；规则自动更新本次随预置写入
（update_week_mode=7 / 4:00，jsdelivr Loyalsoldier 源），crontab 任务在位——
§七 第 8 步的手工补写被预置覆盖，无需再做。

**透明代理实锤（diag31，上游纯净对照）**：暂停 K2P ShellCrash 后——
RAX 本机 direct 出口 = 节点 IP `23.106.129.49`（与 socks5 一致、与 K2P 真实 WAN
60.24.98.228 分离），nft redirect counter 前后增量（psw_gfw 128→148、
1.1.1.1:53 47→50）；PC（LAN 客户端）http/https 出口同为节点 IP → OUTPUT 与
PREROUTING 双路径同时验证。google generate_204 = 204 / 1.0s（单层）。
 diag 诊断脚本存档：`%TEMP%\opencode\run21-verify\pw-install\`（diag29–34 /
k2p-diag1–2 / k2p-stop / k2p-restore）。

**12-10 补充：run#21 底座 kmod 核验全过（在位 + 功能双重检查）**

| kmod | 模块 | 功能实证 |
|---|---|---|
| kmod-tcp-bbr | `tcp_bbr` Live，**59 个活跃 socket** | `tcp_congestion_control = bbr` |
| kmod-nft-tproxy | `nft_tproxy` LOADED | passwall 表 tproxy 规则 ×2 被内核接受；sing-box UDP inbound `:::1041` 监听 |
| kmod-nft-socket | `nft_socket` LOADED | PSW_DIVERT `socket transparent` 表达式被接受 |
| kmod-nft-nat/-redir | `nft_nat`/`nft_redir`/`nft_chain_nat` LOADED（redir 引用 13） | redirect 规则 ×4 在位（见下方 counter 增长） |
| kmod-tun | `tun` LOADED | `/dev/net/tun` 在位 + tuntap 创建/删除实测通过 |
| kmod-nft-offload | `nft_flow_offload`/`nf_flow_table(inet)` | fw4 flowtable `flags offload`（6 口）+ `flow_offloading_hw=1` + conntrack **OFFLOAD 条目**（MT7981 PPE 硬件卸载实际发生） |
| kmod-usb3/xhci 系 | LOADED | USB 插盘 SuperSpeed 5Gbps 枚举（见 §四 kmod 供给铁律注，package-selection §四） |
| kmod-crypto-hw-safexcel | `crypto_safexcel` Live | EIP97 引擎 probe 成功，/proc/crypto 注册 94 项硬件算法 |
| kmod-cfg80211/mac80211/mt7915e | LOADED | 双频 radio ×2 up（phy0-ap0/phy1-ap0） |

- fq_codel：`sch_fq_codel` 内核内置（非模块），`default_qdisc = fq_codel` 生效。
- **透明代理持续使用证据**：PSW_NAT counter 自 diag31（12-09）至 12-10 复查：
  psw_gfw 148→**1108**、psw_black 30→155、default 33→128——真实浏览流量
  持续走透明代理，非仅测试窗口可用。
- ⚠️ 验证脚本注意：`lsmod | grep -E "^safexcel"` 会漏报——模块名是
  `crypto_safexcel`（下划线前缀），管道接 `head` 还会吞掉 grep 的非零退出导致
  `|| echo` 兜底不触发（kmod-diag.sh 第 9 段实测踩坑）。

**12-10 冷启动验证（run#21 断电重启，overlay 运行时装机态完整保留）**：
uptime 2min 全服务自启——sing-box/chinadns-ng（enabled=1 rc.d 自启）、passwall 表
**109 规则 + 4 条标准 hook 链全在（nft 链缺失 bug 冷启动不复现，init 从零建链正确）**、
chrony 同步、rc.local dnsmasq 护栏执行、crontab 在位；透明代理实测 direct
google204 = 204（3.4s，双层拓扑 + 冷连接首包）出口 = 节点 IP。dmesg 唯一异常
an8855-switch probe -110（良性启动噪音：实际交换芯片 MT7531 全口在位 + 2.5G
CPU 口 up，br-lan 流量正常；an8855 驱动探测本机不存在的芯片——TTL 日志落盘
已移出待办，将来接串口时如方便再顺手观察）。**「断电冷启动确认」待办就此闭环。**

**重刷后恢复路径（2026-12-10 晚定稿：app + unzip 烤入，核心改 xray 后为真·全页面）**

> 12-09 晚定案时 app 仍走运行时，当时的结论是「唯一必须 SSH 的一步」= 装 app+i18n
> （第三方签名 apk，LuCI 软件页实测拒装：裸 `apk install` 报 `UNTRUSTED signature`，
> `package-manager.js` 无 `--allow-untrusted` 开关；25.12 软件页 =
> `luci-app-package-manager`）。**2026-12-10 据此反转供给形态：app + i18n 烤入固件**
> （passwall_luci 钉版 feed，见 §二），该 SSH 步骤随之消失。
> **2026-12-10 晚勘误（run#23 实机）：sing-box App Update 是结构性死路，核心改 xray。**
> 机制：`api.lua` `to_move` 在装核心前用**裸 df 口径**比较 `/usr/bin` 所在 overlay
> 的可用空间（`get_free_space` = `df -k`，行 1009/1546–1553）vs 解压后二进制体积
> （`du -k`）——sing-box 87,025,256B 二进制 > 83.6M UBIFS 卷 df 可用上限（~80M，
> 全新空机也一样），**pre-check 永不通过**；实际写入本可成功（UBIFS 透明压缩把
> 87MB 压到 42.0M 实占，实机双次验证），但检查不给压缩记账。scp 手动装 sing-box
> 路线验证可行后已删除（42.0M → 22.0M）。**xray 26.11.9 二进制 32.9MB（25MB zip
> ≪ 80M）pre-check 必过** + 烤入 unzip 解 zip（api.lua 对 zip 写死 `command -v
> unzip` 硬探测，busybox 无此 applet，无其他实现可替代——见 §二 unzip 行）→
> App Update 页全页面成功实机验证。以下为现役全页面路径：

1. geo 数据：LuCI 软件页搜 `v2ray-geoip` / `v2ray-geosite` 安装（官方源、官方签名）；
2. **xray：PassWall「App Update」页在线拉取（run#23 实机全页面通过，26.11.9；
   依赖烤入的 unzip——run#23 起烤入）**；
3. 订阅/节点：PassWall 页导入（base64 原生支持），字段对齐 §三；**vless 订阅
   默认链 xray 优先**（subscribe.lua `DEFAULT_VLESS_TYPE`），装好 xray 后重拉
   订阅节点自动 type=Xray（12-10 实机：重拉后 7 节点全 Xray，主节点 Reality
   透明代理 204 PASS，出口=节点 IP）；
4. 规则自动更新：重刷后首启由 `zz-rax3000m-passwall` 自动预置（app 已烤入，guard
   通过），无需手动补；
5. 若遇「规则插入 No such file or directory」（nft 链缺失，一次性中间态）：
   `passwall stop` → `nft flush table inet passwall` → `start` 即自愈
   （diag28 实证 109 规则自动到位）。
- 顺序依赖：geo 不依赖 app；xray 的 App Update 页依赖 app 先装（烤入态已满足）
  **与 unzip 在位（烤入态已满足）**。
- 唯一仍需 SSH 的场景：**sing-box 独占协议节点**（hysteria2/tuic 等，若订阅含
  此类且要用）——scp 手动装 87MB 二进制（UBIFS 压缩后实占 42M，overlay 可容纳）；
  纯 vless/vmess/ss/trojan 订阅用 xray 全页面覆盖。
- 历史参考（app 仍运行时的旧路线，仅对 run#21 及以前的镜像有效）：上传两件 apk →
  `apk del ip-tiny` → `apk add --allow-untrusted /tmp/*.apk`；进阶思路 = 放
  PassWall 签名公钥进 `/etc/apk/keys/` 解除 UI 拒装，但放 key 也要 SSH，只省命令
  不省通道。

### U 盘四环能力对表（2026-12-10 run#23 实机 + 隐性依赖审计同步）

| 环节 | 现固件页面可达性 | 机制/缺口 |
|---|---|---|
| 识别 | ✅ | 烤入 USB 存储组全链路工作（12-10 实机：usb_storage+uas+nls 自动加载、`/dev/sda` 秒枚举、`block info` 可见） |
| 分区 | ❌ | 无 fdisk/parted（busybox applet 也没有）；**整盘格式化可绕过分区**（12-10 实机路线） |
| 格式化 | ❌（工具在、页面无入口） | `mkfs.ext4` 在（e2fsprogs 烤入）；mkfs.exfat/vfat/ntfs **未烤**（dosfstools/exfatprogs/ntfs-3g-utils 均未选）——但方案 B 下格式化在 PC 做，不构成缺口 |
| 自动挂载 | ✅ | LuCI「系统→挂载点」页配置 `block Mount` 段（识别+挂载+开机自动挂全页面） |

**建议路线（方案 B，零固件代价全页面）**：PC 上格式化（**exFAT 推荐**——Windows
原生读写 + 内核 exfat 原生驱动在位（`/proc/filesystems` 实证 ext4/exfat/vfat/
ntfs3 四种全注册）；NTFS3 亦可但 U 盘场景 exFAT 更轻）→ 设备挂载点页配置自动
挂载。新盘要在设备端格 → SSH 一行 `mkfs.ext4 -L USB /dev/sda`（12-10 实机：
整盘 ext4 + fsck clean + 卸载重挂 md5 roundtrip PASS + 1GiB 压测）。为分区/
格式化页面化引入 luci-app-diskman（第三方 feed）或 fdisk 不值——低频操作。

## 八、合规

以上仅用于自有测试环境的运维与固件维护；实际使用请遵守相关法律法规。
