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
   外部工具的 TCP 探测可能假阴性。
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
| 设备为主路由形态（lan→wan NAT 转发，客户端网关指向本机） | ⏳ 待网络改造（旁路 AP 形态下客户端流量二层桥过，不经过本机三层，透明代理无从谈起） |
| ShellCrash 切透明模式（TPROXY/Fake-IP 接管 br-lan） | ⏳ kmod 就绪后配置 |
| 防火墙放行管理通道（改网前后都要保住 SSH/LuCI） | ✅ WAN 区放行规则已验证可行 |

⚠️ 旁路 AP 形态下：客户端（手机等）流量经无线→桥→主路由直出，**完全不经过本机
三层**——此时 mihomo 只能做"显式代理"（客户端手动配 `http://<设备IP>:7891`，
浏览器和遵守代理设置的 app 可用，UDP/QUIC 与不遵守代理的 app 不走）。
透明接管必须先改主路由形态（wan 上联 + lan 独立网段 + DHCP）。

## 七、遗留问题

- vless ×4 服务器拒认证：待在常用设备上对照验证（区分订阅侧问题 vs mihomo v1.18.10
  兼容性）；节点侧修复前无解。
- 大流量稳定性：RAM 总账贴近物理上限，zram 兜底但不是万能——生产使用建议
  小订阅 + 精简规则 + 关闭按流量计费类功能（如 traffic 统计面板）。
