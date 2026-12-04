# 16M flash / 128MB RAM 设备科学上网：ShellCrash + mihomo 路线

> 设备：Phicomm K2P A2（MT7621A，mipsle **softfloat**，128MB RAM / 16MB NOR flash）。
> 结论先行：**固件里装不下任何现代代理核心，但"脚本进 overlay + 核心驻留 tmpfs"完全可行**——
> 2026-12-02 在现役设备上端到端实测打通（本地代理模式，出口 IP 金标准验证）。

## 一、为什么 feed 路线全灭（体积调查，2026-12 实测）

| 核心（官方 25.12 feed apk 实测） | 体积 | 16M 预算判定 |
|---|---|---|
| xray-core | 10.3 MiB | ❌ |
| sing-box | 14.6 MiB（tiny 10.3） | ❌ |
| v2ray-core | 11.9 MiB | ❌ |
| shadowsocks-rust（上游 tar.xz 全套） | 15.78 MiB | ❌（单 sslocal 估 4–5 MiB，贴极限且仅 ss 协议） |
| shadowsocks-libev | feed 已移除（官方目录 + 镜像双证） | — |

旁证：v2ray-geoip + geosite 数据 ≈ 5.1 MiB，仅此两项加 xray 就逼近 16MB 固件上限。
**结论：走"核心驻留 RAM"路线，固件只出内核模块和脚本运行环境。**

## 二、mihomo 版本锁定（决定性变量，实机实测）

mihomo 各版本对 MT7621（24Kc，mipsle softfloat）架构兼容，差异在体积与内存：

| 版本 | gz | 解压后 | 判定 |
|---|---|---|---|
| v1.19.x 完整版 | 19.31 MiB | **60.6 MB** | ❌ 超 /tmp tmpfs 上限（RAM 50% = 57.8M），且 RAM 总账超 118MB |
| **v1.18.10** | **9.33 MiB** | **29.4 MB** | ✅ **本机可行版本**，支持 ss/vmess/vless+reality/hysteria2 全协议，空载 RSS 20.5 MB |
| sing-box 1.14.x mipsle | 23 MiB | ~60 MB | ❌ 放不下，出局 |

> 补充（协议覆盖）：v1.18.10 官方示例配置含独立 `vless-vision` 节点，即
> `tls: true` + `flow: xtls-rprx-vision` + `client-fingerprint: chrome`，
> **普通 TLS 下的 Vision 同样受支持，不依赖 Reality**。这是"无需升级内核即可接入
> 自建 VLESS+TLS+Vision 节点"的源码级证据；勿把旧 REALITY 失败记录误读为 mihomo 不支持 VLESS。

RAM 总账（v1.18.10 + ShellCrash）：系统 ~42–46 MB + 内核 tmpfs ~29 MB + 运行 RSS
20–50 MB ≈ 90–120 MB / 118 MB——**紧**，zram swap 58 MB 兜底。
**小订阅 + 精简规则可用；大流量/大规则集有 OOM 风险。**

## 三、ShellCrash 机制要点（juewuy/ShellCrash）

- 脚本装在 `BINDIR=/etc/ShellCrash`（overlay），仅占 ~600 KB；
- 代理核心部署到 `$TMPDIR/CrashCore`（`/tmp/ShellCrash`，tmpfs）——**重启即丢属设计**，
  正式使用时 ShellCrash 服务会重新拉取内核；
- 识别 OpenWrt 后自动装 procd 服务（`/etc/init.d/shellcrash`），`crash` 命令进菜单；
- ⚠️ overlay 里的 ShellCrash 在**不保留配置刷机后会被清掉**，需重装（一条命令的事）。

## 四、实机测试结论（2026-12-02，run #7 固件）

**测试对象**：两个 base64 格式订阅——订阅一（ss ×1 + vless reality ×4），
订阅二（vmess ×4，同一服务商不同入口域名）。

| 环节 | 结果 |
|---|---|
| 订阅可达/解析 | ✅ HTTP 200，mihomo `proxy-providers` 自动识别 base64，节点全量加载 |
| ss 节点（ss-A） | ✅ 可用：delay 370–912 ms；端到端 google=204 / github=200 |
| vmess（C1/C2） | ✅ 可用：delay 1336/2237 ms，端到端 google=204 |
| vmess（C3/C4） | ❌ 超时（入口故障或节点失效） |
| vless reality ×4（B1–B4） | ❌ 全部失败，根因见下 |
| mihomo RSS | 20.5 MB（空载）～26.7 MB（带 provider 运行） |

**vless reality 失败根因**（debug 日志锁定）：`REALITY Authentication: false` ——
服务器端拒绝认证（四节点一致），并伴随"需 Xray-core v1.8.0+"提示。同订阅的 ss 节点
在同一内核上完全正常 → 判定为**节点/服务端侧问题**，与客户端（K2P/mihomo）无关。
节点侧修复前，可用出口 = 1 ss + 2 vmess。

> **2026-12-03 更正与边界澄清**：上述结论仅适用于当时那批第三方 reality 节点（B1–B4，
> 失败特征 = 认证拒绝）。同日对现行 JMS 订阅的 reality ×4（c50s2–c50s5）在**同一内核
> v1.18.10** 上完成复测：delay 全通，且经 c50s4 / c50s2 的**真实流量出口 IP 实证**
> （出口 = 服务器本机 IP）——mihomo v1.18.10 的 REALITY 客户端无兼容性问题。
> 当日 21:40 前后曾出现 reality ×4 + oc1 集体超时、仅 ss 存活的窗口，属晚高峰外层
> 链路抖动（见 §九-11），重启与时段推移后自愈——**勿凭单次 delay 判节点死刑**。

**出口 IP 金标准**（最终判据，直连基线 vs 走代理）：

| 路径 | 出口 | 判定 |
|---|---|---|
| 直连（不走代理） | 国内宽带出口 | 基线 |
| mihomo → vmess C1 | 美国出口 | ✅ 真实翻墙 |
| mihomo → ss-A | 美国出口（= ss 服务器本机） | ✅ 真实翻墙 |

延迟量级 0.9–2.7 秒：MT7621 softfloat 加密运算的物理开销——**翻墙可用但不快**，
这是 128MB 无 FPU 老设备的水位。

## 五、连通性测试方法论（踩坑换来的，排障必读）

1. **出口 IP 对比是金标准**：直连查一次出口 IP（基线）→ 走代理查一次 → 两者不同
   （且为节点归属地）才证明真实翻墙。`generate_204` 只能证明"TCP/TLS 通"。
2. **直连 google generate_204 可能偶发放行**：国内部分运营线路对该端点会返回 204，
   造成"直连也通"的假象（实测踩过）——**不要用它判断透明代理存在性**，用出口 IP。
3. **节点活性以 mihomo delay API 为准**：`GET /proxies/<name>/delay?url=…&timeout=…`。
   外部工具的 TCP 探测可能假阴性。⚠️ delay API 自身也有假阴性窗口（晚高峰 TLS 系节点
   集体超时、ss 幸存，见 §九-11）——先重测一轮，再以出口 IP 金标准定生死。
4. **busybox 环境的探测工具坑**：`nc`（部分 busybox 无此 applet 或参数不同）与
   `curl telnet://` 都可能出现 TCP 探测假阴性；`nslookup` 输出格式因版本而异，
   脚本解析需容错。**服务器可达性验证优先用应用层（delay API / 真实请求）**。
5. **debug 日志定位协议层失败**：`log-level: debug` 后重测，REALITY/Vision 类
   握手失败会在日志给出直接原因。

## 六、透明代理（全屋接管）的前置条件清单

| 条件 | 状态（2026-12-03） |
|---|---|
| `kmod-nft-tproxy` 进固件 | ✅ run #8 已构建（依赖 nf-tproxy/nft-core/nf-conntrack 自动带入） |
| `kmod-tun` 进固件（TUN 模式备选） | ✅ run #8 已构建 |
| 设备为主路由形态（lan→wan NAT 转发，客户端网关指向本机） | ✅ 2026-12-03 实机完成（WAN dhcp 上联主网段，LAN 192.168.1.0/24 + DHCP；见 §九） |
| ShellCrash 切透明模式（TPROXY/Fake-IP 接管 br-lan） | ✅ 2026-12-03 实测打通（`redir_mod=Tproxy` + `dns_mod=fake-ip`，出口 IP 金标准通过；见 §九） |
| 防火墙放行管理通道（改网前后都要保住 SSH/LuCI） | ✅ WAN 区放行规则已验证可行 |

⚠️ 旁路 AP 形态下：客户端（手机等）流量经无线→桥→主路由直出，**完全不经过本机
三层**——此时 mihomo 只能做"显式代理"（客户端手动配 `http://<设备IP>:7891`，
浏览器和遵守代理设置的 app 可用，UDP/QUIC 与不遵守代理的 app 不走）。
透明接管必须先改主路由形态（wan 上联 + lan 独立网段 + DHCP）。

## 七、遗留问题

- vless reality ×4 服务器拒认证（历史问题，已结案）：根因为**第三方服务端认证拒绝**
  （`REALITY Authentication: false`），与 mihomo v1.18.10 能力无关。后续改用自建
  VLESS+TLS+Vision 服务端绕开该障碍，不再依赖这批第三方节点；客户端参数见第八节。
- 大流量稳定性：RAM 总账贴近物理上限，zram 兜底但不是万能——生产使用建议
  小订阅 + 精简规则 + 关闭按流量计费类功能（如 traffic 统计面板）。

## 八、自建服务端（VLESS + TLS + Vision）客户端约定

服务端已从 VMess+WS 切换为 **VLESS + TLS + fallbacks**（首包鉴权，非认证请求回落
真实站点），两台设备共用一套客户端参数。按 `<订阅地址>` 生成的小订阅导入即可；
手工配置时须逐项对齐：

| 参数 | 取值 | 说明 |
|---|---|---|
| 协议 / 传输 | VLESS / `tcp` | 不再是 WebSocket，没有 `path` 字段 |
| `flow` | `xtls-rprx-vision` | 必填；留空退化为普通 VLESS，流量优化失效 |
| TLS / SNI | 开启，`servername` = `<节点域名>` | 证书严格校验，填错握手失败并落到回落页 |
| `alpn` | `http/1.1` | 与服务端一致；v1.18.10 可能忽略该字段，但服务端只宣告 http/1.1，协商自然落到它，**不阻塞** |
| `client-fingerprint` | `chrome` | 与服务端指纹要求配套 |
| `skip-cert-verify` | `false` | 严格校验；依赖 `ca-bundle`，精简清单已确认保留 |

其余纪律：

- **内核锁 v1.18.10**：核心在 `/tmp` tmpfs，重启会重拉；一旦升级到 v1.19.x
  （解压 60.6 MB）直接撑爆 `/tmp`。重启后务必核对内核版本。
- **订阅基线**：以自建 `<订阅地址>` 为准（两条内置节点、独立凭据）。旧 VMess+WS
  订阅已下线，不再引用。
- **第三方转发入口只作备用**：订阅分发侧另有 301 跳转至第三方订阅源的入口，协议类型与
  节点数量不可控。128MB 设备上须用 provider 的 `exclude` / `include` 把节点压到个位数。
- 验证仍以**出口 IP 对比**为唯一通过标准（见第五节），不要只看 `generate_204`。

## 九、透明代理实机打通与 K2P 特有运维要点（2026-12-03）

> run #8 刷入 + 主路由形态改造 + ShellCrash 重装后的实测结论与踩坑记录。
> 当日实测链路：ShellCrash 1.9.5beta4（`/etc/ShellCrash`，742 KB）+ mihomo v1.18.10
> softfloat（`$TMPDIR/CrashCore`，RSS 31.7 MB 带双 provider）。

**实测结果（出口 IP 金标准）**：

| 路径 | 出口 | 判定 |
|---|---|---|
| 基线（K2P 直连 → 上游主网关 OpenClash） | 23.106.129.49 | 参照 |
| K2P mihomo → 方案 D oc2（VLESS+TLS+Vision） | **152.70.100.0**（自建 VPS） | ✅ 真实穿透 |
| 组内 delay：oc2 = 158 ms；JMS ss = 234 ms | reality ×4 与 oc1 超时 | 符合既往结案 |

链路形态：WAN dhcp 上联主网段（网关 192.168.2.1）；LAN `192.168.1.0/24`，DHCP 池
.100-.249；nft `tproxy to :7893` + fwmark → table 100（local default dev lo）；
dnsmasq 53 → :1053 劫持，fake-ip `198.18.0.0/15`；双订阅走 `proxy-providers`
（自建 sub.vless + JMS 订阅，节点活性以 group delay API 为准）。

**K2P 特有运维要点（每条均当日实测验证）**：

1. **内核版本钉取用 `custcorelink`**（ShellCrash.cfg 键）：不设则 stop/重启后
   check_core 自动拉取**最新** mihomo（v1.19.x 解压 ~60 MB）直接撑爆 57.8M tmpfs。
   当前值 = MetaCubeX 官方 v1.18.10 softfloat 精确 release URL。
2. **`libs/core_tools.sh` 已打本地补丁**：core_check 校验通过后默认把内核 gz 持久化到
   `$BINDIR/CrashCore.$zip_type`——16M NOR 的 overlay（6.6M 余量）装不下 9.8 MB gz，
   实测触发 ENOSPC 级联失败（sed/cp/crontab 全挂）。补丁 = 该 `mv` 行改为 `rm -f "$1"`
   （下载 → 解压进 /tmp → 丢弃 gz）。⚠️ **ShellCrash 升级会覆盖此补丁，升级后需重打**。
3. **/tmp 装不下两份内核**：29.4 MB × 2 > 57.8M——不要在 /tmp 做内核副本备份，
   `cp` 会半途 ENOSPC 产出残缺二进制（表现为 `-t` 段错误、随后被校验器删除）。
4. **`redir_mod` 合法拼写 = `Tproxy`**（fw_nftables.sh 字面量，大小写敏感；
   写 `TProxy` 会静默退回 Redir 分支，tproxy 规则不铺设）。
5. **proxy-provider 的 `path` 必须位于 `-d` 家目录之下**：用相对路径
   `providers/xxx.yaml`（= /etc/ShellCrash/providers/），写 /tmp 会被 mihomo 拒绝
   （"path is not subpath of home directory"）。
6. **`stop` 会删除 /tmp/CrashCore** → 每次重启服务经 custcorelink 重下 ~9.8 MB
   （经上游代理约 10-30 s）；属设计而非故障。
7. **内存**：mihomo RSS 31.7 MB（双 provider）下系统 available 仅 ~6 MB，
   zram 58 MB 兜底（实测已吸收 3.4 MB）——维持"小客户端 + 精简规则"纪律。
8. **透明拦截行为**：真实 IP 目标仅拦 common ports（22/80/443/8080/8443，可配）；
   域名类流量经 fake-ip 全量拦截——客户端 DNS 必须指向本机（LAN DHCP 下发即如此）。
9. **安装器不注册开机自启（2026-12-03 整机重启实测发现，关键坑）**：ShellCrash 只装
   init 脚本不 `enable`——重启后服务不拉起（/etc/rc.d 无符号链接、logread 零记录），
   内核不下载、规则/DNS 全缺。**安装后必须 `/etc/init.d/shellcrash enable`**。注册后
   自启链 = procd → bfstart → custcorelink 重下内核（~10-30 s）→ afstart 铺 tproxy
   规则 + DNS 劫持，开机后约 1-2 分钟全链就绪。（⚠️ 该自启链存在"先通电后插线 /
   PPPoE 慢拨号"竞态，2026-12-04 已修复——见 §十；重放脚本
   `scripts/k2p-shellcrash-bootfix.sh`）
10. **节点组选择不跨重启**：源配置 `profile.store-selected` 会被 ShellCrash 改写器
   丢弃，cache.db 落盘行为存疑——重启后 PROXY 组回落默认节点（oc1）。重启后经
   API/面板一条 put 切回 oc2 即可；或将 PROXY 组改 url-test 自选最快节点。
11. **delay 测试的幸存者偏差与"假死"窗口（2026-12-03 实录）**：21:40 全组 delay 仅
   ss + oc2 存活（reality ×4 + oc1 超时），22:38 同内核同配置复测 7/7 全通，c50s4 /
   c50s2 经真实流量出口 IP 实证。机理：K2P 在 RAX OpenClash 下游，delay 的外层 TCP
   嵌套经 RAX 隧道；晚高峰抖动时多 RTT 的 TLS 握手（reality/vision）最先超时，而 ss
   无握手环节、容错最高 → "只剩 ss 可用"是幸存者偏差，不是节点死亡。判活纪律：
   先重测一轮，再用出口 IP 金标准。附注：RAX 基线出口 23.106.129.49 = JMS c50s4
   节点本机——主网关与 K2P 现共用同一出口节点。

## 十、开机自启竞态：先通电后插线 / PPPoE 慢拨号（2026-12-04 修复）

> 现象：先通电、后插 WAN 线（或将来 PPPoE 拨号较慢）时，重启后 ShellCrash 服务死透——
> 日志只剩 check_network 的「当前设备无法连接网络，已停止启动！」，/tmp 无核心、无进程，
> 之后插线/拨号成功也无人拉起。改 PPPoE 后拨号比 dhcp 更慢，此竞态**必现**。

**根因**：S99shellcrash 在 WAN 就绪前运行；`check_network`（starts/check_network.sh）
对 4 个目标各 ping 3 次（无网时 ≈2 分钟徒劳重试）后 `exit 1` → init.d 不建 procd
实例，且**全程无重试机制**。附注：无 RTC 设备开机用 sysfixtime 假时钟（取 /etc 最新
mtime），日志时间戳可能"倒流"——排查时以 `uptime` 为准，别被日志日期骗了。

**修复（v2，两轮重启实测通过）**：

1. `/etc/init.d/shellcrash` `start_service()` 开头：等网循环（ping 223.5.5.5，
   3s×60=180s 上限，覆盖 PPPoE 慢拨号）+ `pidof CrashCore` 幂等护栏；「放弃/成功」
   两出口写 `/var/lock/sc.s99stamp` 图章。
2. `/etc/hotplug.d/iface/99-shellcrash-wan`：wan ifup 且图章在位（=S99 已完工）且
   服务未跑时才拉起；开机窗口内无图章**静默跳过**——避免与 S99 并发双实例。

**v1 翻车实录（勿重犯）**：v1 hotplug 无图章检查，重启实测时 wan ifup（22:01:27）与
S99 下载核心（22:01-22:02）**并发启动 → 两个 procd 实例 → mihomo 端口冲突起而复死**，
比不打补丁更糟。教训：`pidof` 守卫罩不住 bfstart 的 20-50 s 下载窗口，跨入口并发
必须用"完工图章"串行化。

**重放（刷机 / ShellCrash 重装或升级后必做）**：

    scp scripts/k2p-shellcrash-bootfix.sh root@<设备IP>:/tmp/
    ssh root@<设备IP> sh /tmp/k2p-shellcrash-bootfix.sh

幂等可重跑（从 `.bak-bootrace` 备份重建）；回滚命令脚本运行尾部有输出。
⚠️ ShellCrash 升级会重写 `/etc/init.d/shellcrash` → **升级后必须重跑本脚本**
（hotplug 文件升级不会动，但 init.d 补丁会被覆盖）。

**配置口径注记（2026-12-04 实测）**：现配置 `redir_mod=Mix / dns_mod=mix`，与 §九
记载的 `Tproxy`/`fake-ip` 不一致（来源待考，疑 12-03 重装时选项变化）。Mix 口径下
规则齐备（DNS 劫持 53→1053、mixtcp `redirect to :7892`、cn_ip 绕过），出口金标准
通过——保留现口径运行；若改回 Tproxy 注意 §九-4 的大小写拼写。
