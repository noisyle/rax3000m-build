# K2P 科学上网（ShellCrash）安装与内存调优手册

2026-12-13 定案与实测记录。配套分支：`k2p-a2-minimal`（固件 r32 起）。

## 一、定案（用户拍板）

| 项 | 决策 |
|---|---|
| 科学上网形态 | **固件不烤代理，刷入固件后命令行安装 ShellCrash**（mihomo 内核） |
| 直连流量 | 刷 r32（PPE 硬件 NAT 预置，见 §六），定位「AP 兼备用网关」 |
| 代理流量 CPU | **架构问题无解，占用可接受**；做内存调优降低额外税负（§四） |
| K2P 定位 | AP + 备用网关，长期保留 |

## 二、CPU 实测画像（2026-12-13，run#8 固件现场测得）

受控负载测试（本机 curl 经 K2P，/proc/stat tick 差分 + top 归属）：

| 场景 | 吞吐 | 总 CPU | 每 Mbps 代价 | 归属 |
|---|---|---|---|---|
| 空闲 | 0 | <1% | — | 干净 |
| CN 直连（内核 NAT，单流） | 325-360Mbps | ~60% | ~0.17% | 内核 sys+softirq（无 offload 时） |
| 代理单流（OVH 经美西节点） | 6.4Mbps | 40-60% | ~6% | mihomo 用户态 |
| 代理 4 并发 | 18.5Mbps | ~90%（仅 6% idle） | ~5% | **CrashCore 单进程 71%**，usr 46% |

结论链：
1. **架构税（不可修）**：MT7621 = MIPS 1004Kc，无加密指令扩展，mihomo TLS 全软算（usr% 主导）。换核心（xray/sing-box）同族无解。
2. **路径税（不可修）**：实测流量路径 client→fake-ip→DNAT:7892→mihomo→pppoe-wan（TUN 接口未承载客户端流量，utun 计数为 0），每包两穿用户态。
3. **代理吞吐天花板 ≈ 18-20Mbps**（CPU 饱和前）；单流速率还受出口节点限速（实测单流 ~5-6.4Mbps，多流可聚合）。

## 三、内存画像（调优前）

- 128MB RAM：used 82MB / available 1.8MB；**30MB mihomo 二进制驻留 tmpfs**（16MB NOR 放不下，K2P 无 USB 不能 extroot，二进制只能在 RAM）
- **zram = lzo 算法**（zram-swap init 脚本默认写 lzo，比内核默认 lzo-rle 还慢），58MB 盘容量、31MB 在用
- **mihomo 工作集 4-9MB 在 zram 反复摆动**——每次突发代理都要解压换出页，CPU 税 + 延迟尖刺
- 无 OOM 记录（zram 兜住了）

## 四、内存调优（两级，均已实测/落仓）

### 4.1 运行时：GOMEMLIMIT/GOGC（ShellCrash 安装后打补丁）

固件内置一键脚本 `k2p-sc-patch`（详见 §五），注入 `procd_set_param env GOMEMLIMIT=48MiB GOGC=50`。

**实测（2026-12-13 现场 A/B）**：

| 指标 | 调优前 | 调优后 |
|---|---|---|
| mihomo VmSwap | 4-9MB 反复摆动 | **0 kB（全程）** |
| 系统可用内存 | 1.8MB | 7.8MB |
| 4 并发代理总 CPU | ~90% | ~81% |
| 峰值吞吐 | 18.5Mbps | 15.7Mbps（节点分钟级波动，非 CPU 差异） |

机制：GOGC=50 让 GC 提前回收、堆更小；GOMEMLIMIT=48MiB 兜住极端场景。堆变小 → 内核不再把代理工作集换出 → zram 摆动消失 → 突发代理的解压 CPU 税消失。峰值负载 CPU 仍由加密主导（usr ~49%），架构税不变（预期内，已接受）。

### 4.2 固件：zram lz4（r33 起烤入）

- `.config`：`CONFIG_PACKAGE_kmod-lib-lz4=y`（自带 CONFIG_CRYPTO_LZ4 + crypto/lz4.ko，上游 lib.mk 定义，装入后 comp_algorithm 出现 "lz4"）
- `99-k2p-custom` #8：`uci set system.@system[0].zram_comp_algo='lz4'`（zram-swap init 启动时写入；脚本自带校验，模块缺失回退 lzo 不破坏启动）
- Verify 门禁：workflow 校验 kmod-lib-lz4 必须在最终 .config

lz4 解压比 lzo 快约 2 倍——即使将来工作集再次进 zram（例如关闭 GOMEMLIMIT 或核心升级膨胀），每页解压开销减半。

### 4.3 未采纳项（记录备查）

- `vm.swappiness` 调整：60 保持——GOMEMLIMIT 已消除摆动根因，动 swappiness 只是把换出压力转移给 page cache
- `vm.min_free_kbytes=16384` 下调：收益 ~8MB，但网络风暴下 OOM 风险不值
- zram 盘扩容：31/58MB 用量无需扩
- EIP93 硬件加密（kmod-crypto-hw-eip93）：已显式排除（IPsec/L2TP 场景专用，本机无需求，workflow 有防呆门禁）

## 五、刷机后 ShellCrash 安装流程（标准操作）

> **2026-12-15 修订**：#42 刷机后重装实战暴露九个坑（见文末台账），本节按「官方在线安装路径」重写。核心纪律：**核心压缩包永远不落 jffs2**（7.2MB overlay 塞爆 → 重启只读 → crash loop）。

### 5.0 前置检查

```sh
ssh root@192.168.3.1 'df -h /overlay; cat /sys/block/zram0/comp_algorithm'
# overlay 使用 <90%；comp_algorithm 应见 [lz4]
```

### 5.1 安装 ShellCrash（jsDelivr 主源，国内直连）

```sh
export url='https://testingcf.jsdelivr.net/gh/juewuy/ShellCrash@master' \
  && sh -c "$(curl -kfsSl $url/install.sh)" \
  && . /etc/profile &> /dev/null
```

**交互四问**（自动喂答案：`printf '1\n1\n1\n\n\n' | sh /tmp/install.sh`）：
版本=`1`（公测版）→ 目录=`1`（/etc）→ 确认=`1` → 别名=回车。
⚠️ 目录一问**空回车 = 取消安装**，必须显式按 1。

### 5.2 jffs2 防塞爆（必做，漏掉必翻车）

```sh
mkdir -p /tmp/ShellCrash
ln -sf /tmp/ShellCrash/CrashCore.tar.gz /etc/ShellCrash/CrashCore.tar.gz
```

### 5.3 核心放置（**先放核心，再首次启动**——顺序错了就触发下载器落盘）

优先离线件；或 jsDelivr 直链（v1.19.17，ShellCrash 自维护通道）：

```sh
curl -kfsSL -o /tmp/core.tar.gz \
  "https://testingcf.jsdelivr.net/gh/juewuy/ShellCrash@dev/bin/meta/clash-linux-mipsle-softfloat.tar.gz"
tar xzf /tmp/core.tar.gz -C /tmp/ShellCrash/ && chmod +x /tmp/ShellCrash/CrashCore && rm /tmp/core.tar.gz
```

⚠️ 路径三要素：`@dev` 分支（@master 404）+ `bin/meta/` + 文件名带 `clash-` 前缀（`${target}-linux-${cpucore}` 拼接）。GitHub release 兜底：`github.com/MetaCubeX/mihomo/releases`（mips 系资产必须带 `-softfloat` 后缀）。

### 5.4 订阅配置 + 透明代理 + 内存补丁

```sh
# 订阅（PC 侧 scp -O；dropbear 无 sftp）
scp -O shellcrash-config.yaml root@192.168.3.1:/etc/ShellCrash/yamls/config.yaml

# 透明代理（重装后默认纯本地代理 firewall_area=4，无透明规则！）
echo "redir_mod=Redir" >> /etc/ShellCrash/configs/ShellCrash.cfg

# 一键补丁（固件内置；幂等可重复跑）
k2p-sc-patch
```

### 5.5 启动 + 出口层终验

```sh
rm -f /etc/ShellCrash/.start_error   # 毒标记：上轮失败残留会让 start 静默退出
/etc/init.d/shellcrash start

# 终验（必须到出口层——「服务已启动」日志不代表代理可用）
nslookup <节点域名> 127.0.0.1                                        # DNS 链（REFUSED = dnsmasq 上游断）
curl -x http://127.0.0.1:7890 -s https://speed.cloudflare.com/cdn-cgi/trace   # 出口 ip/colo
nft list table inet shellcrash | grep -c 7892                        # 透明代理规则（网关模式）
tr '\0' '\n' </proc/$(pidof CrashCore)/environ | grep GO             # GOGC=50 / GOMEMLIMIT=48MiB
grep -E 'VmRSS|VmSwap' /proc/$(pidof CrashCore)/status               # VmSwap 应为 0 kB
```

### 5.6 可选：开机全自动恢复（rc.local 后台块）

等待条件用 `nslookup testingcf.jsdelivr.net`（**不能用 ICMP ping**——DNS 未起时假阳性放行，下载死于域名解析）。jsDelivr 主源 + GitHub 兜底，实测开机后 14-60s 零人工恢复。完整脚本见 bench 档案（k2p-bench-20261214-oldfw.md）。

### 5.7 补丁内容与回退（`k2p-sc-patch` 自动完成）

- **P1 boot-race fix v2**：`start_service` 开机等 WAN（最长 180s）+ 防多实例（2026-12-04 开机自启竞态修复，重装后必须重打）
- **P2 GOMEMLIMIT/GOGC env**：§4.1 调优
- **hotplug 兜底**：`/etc/hotplug.d/iface/99-shellcrash-wan`（新固件已内置，脚本仅在缺失时补写）

回退：`cp /etc/init.d/shellcrash.bak-bootrace /etc/init.d/shellcrash`（或 .bak-env）后 restart。

### 5.8 坑台账（2026-12-15 四次重装实录）

| # | 坑 | 症状 | 对策 |
|---|---|---|---|
| 1 | jffs2 塞爆（tar.gz 落盘） | 重启 ro + crash loop | §5.2 symlink 必做 |
| 2 | .start_error 毒标记 | start 静默失败 | 启动前 rm |
| 3 | sed `&` 转义（`2>&1` 被吞） | init.d 语法炸 | 复杂补丁行重组 + `sh -n`；**用内置 k2p-sc-patch 别重写** |
| 4 | ICMP 假阳性 | 自启下载死于 DNS | 等待条件用 nslookup |
| 5 | overlayfs 缓存（改 upper 层 /etc 视图不变） | 补丁看似成功未生效 | 透过 /etc 视图直写或 mount --bind |
| 6 | jffs2 只读 ≠ 空间满 | remount 后仍写不进 | drop_caches + sleep 触发 GC |
| 7 | 「服务已启动」假象 | 日志正常出站全断 | 终验到出口层（curl trace） |
| 8 | 交互空回车 = 取消安装 | 安装静默退出 | 四问全显式作答 |
| 9 | LAN IP 被 uci-defaults 重置 | 刷后回 192.168.3.1 | AP 态需手动改回 |

## 六、r32 直连提升说明（PPE）

- r32（commit e6f96dd）预置 PPE 硬件转发：MT7621 主线 mtk_eth_soc 驱动原生支持 hw flow offload（非闭源 SDK），overlay 置 `flow_offloading + flow_offloading_hw + packet_steering`。长流卸载进 PPE 后，软转发 ~400-500Mbps 天花板上探接近线速（同机制 MT7981 实测 989Mbps）。
- AP 桥接态二层交换不进 netfilter，此开关无对象无副作用；网关态（备用角色）才生效。
- **刷 r32 注意**：初始形态 LAN = **192.168.3.1**（2026-12-12 两分支统一定编，原 2.254 废止）——与现役网络寻址不同，刷入后本机管理地址切换；且与 RAX 的 192.168.3.1 同址，**拓扑定型（阶段 3）时须协调两者**（RAX 网关化后二者必有一个让位）。无线回出厂默认（开放网络 + country=CN），刷后需手动重设加密/信道。

## 七、闭源驱动栈评估（结论：不投入）

用户提出「像 RAX 一样改闭源驱动栈可能提升更大」。评估：
- 直连侧：PPE（r32）已吃掉主要红利；闭源栈在 mt7621 上的增量只有无线（mt76 → mt_wifi 7.x SDK，AC 时代老驱动，生态陈旧、无 6.x 内核配套）
- 代理侧：闭源无线驱动不影响（CPU 加密是主瓶颈）
- 工程成本：一条全新构建线（SDK 5.4 内核 + 补丁集维护），对「AP + 备用网关」定位收益不成比例
- **结论：不投入**；若 AP 态实测无线吞吐/稳定性不满意，优先考虑硬件更替（RAX 已验证）而非 K2P 闭源化

## 八、验证命令速查

```sh
# 内核/固件身份
cat /etc/openwrt_release | head -2
# 代理路径归属（应见 DNAT 到 :7892，fake-ip 段）
grep -m1 '198\.18\.' /proc/net/nf_conntrack
# CPU 三态快照
top -bn1 | head -6
# 内存/zram
free; grep zram /proc/swaps; cat /sys/block/zram0/comp_algorithm
# mihomo env 是否生效
tr '\0' '\n' </proc/$(pidof CrashCore)/environ | grep GO
```
