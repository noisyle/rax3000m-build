# MT7981 发射功率提升工程方案（路径 B）——v2 修订版

> **修订记录**：v1（EEPROM 字节改写）经代码审查作废——0x464-0x485 实为
> `MT_EE_TX0_POWER_6G_V2`(0x465) 起的 6G 区，本机无消费者，且 per-rate SKU
> 的真实来源根本不是 EEPROM 字节区。v2 基于 mt76 39c960c3 源码调用链完整
> 追踪重写，公式精确复现全部实测值（2G 全表 34 / 5G VHT80 41 / OFDM 45）。
> 补丁实现于 `patches-openwrt/mt76/999-rax3000m-txpower-boost.patch`（v2）。

---

## 0. 结论速览

| 项 | v2 值 |
|---|---|
| 手段 | `mt7915_mcu_set_txpower_sku()` 处回收 path_delta（双链 MIMO 合成修正，+3dB/流） |
| 2.4G | 默认开：SKU 基线 34→40（17→**20dBm/流**），模块参数 `txpower_boost_2g` |
| 5G | 默认关：`txpower_boost_5g=1` 时 40→46（**阶梯验证后再启用**） |
| EEPROM/factory | **零写入**（v1 字节循环删除） |
| 参数语义 | 0444，probe 一次性读取；回滚 = `modprobe mt7915e txpower_boost_2g=0`（模块重载） |
| 预期 | 远端 2.4G RSSI -67→约 -64dBm，ping 抖动 52±40 → 约 45±30ms |
| 实测（§4.2） | RSSI -67→**-63**（+4dB ✓）；ping 判据被当日拥塞污染（ch1 繁忙 51%），同窗口 K2P 对照与受控复测见 §4.2 |

---

## 1. 机制（源码级，全部实测值精确复现）

### 1.1 per-rate SKU 表生成链（mt76 39c960c3）

```
mt7915_mcu_set_txpower_sku()                          # 信道生效时执行
  tx_power = mt76_get_power_bound(mphy, hw->conf.power_level)
           = mt76_get_sar_power(conf.power_level × 2) − mt76_tx_power_path_delta(2 链)   # −6
  la[] 全部填充 tx_power（无 DTS power-limits 节点 → get_rate_power_limits 原样透传）
  la 表发给固件（TX_POWER_LIMIT_TABLE_RATE）
    → 固件叠加内部 per-rate 修正（+0.5~+2.5dB 观测）→ txpower_sku debugfs 所见

conf.power_level ← chan->max_power ← __mt7915_init_txpower()：
  chan->max_power = min(max_reg_power(法规域), ceil((EEPROM_target_合成 + path_delta) / 2))
  其中 EEPROM_target_合成 = max over chains of mt7915_eeprom_get_target_power()
```

### 1.2 数值复算 vs 实测

| band/信道 | 计算 | 结果 | 实测 txpower_sku |
|---|---|---|---|
| 2.4G ch1 | min(20[CN], 24[0x29=41,+6,/2]) = 20 → 2×20−6 = **34** | 17dBm/流 | 全表 34 ✓ |
| 5G ch157 | min(33[CN], 23[0x28=40,+6,/2]) = 23 → 2×23−6 = **40** | 20dBm 基线 | VHT80 mcs0 41、OFDM 45（固件修正 +0.5~+2.5dB）✓ |

**关键结论**：2.4G 的 17dBm 来自「**法规域 20dBm ×2 − 双链合成修正 3dB**」的
驱动层算术，EEPROM 的 per-rate 字节区在此链路零参与。回加 path_delta 即精确
还原 +3dB，其余环节（法规层、固件修正、TSSI）全部原样。

### 1.3 v1→v2 修正记录（2026-12-12 代码审查采纳）

1. v1 的 EEPROM 字节循环（0x464-0x485）按钉线版头文件实为 `MT_EE_TX0_POWER_6G_V2`
   (0x465) 起的 6G 功率区——RAX3000M 无 6G、该区无消费者，2G 提升不会发生。
   2G 的真实取值路径是 `get_target_power` 读 `eeprom[0x441+chain]`（0x29=20.5dBm，
   本已够用），与 per-rate SKU 无直接映射。**（审查第 1 条，成立，v2 弃用该路径）**
2. v1 的 `module_param(..., 0644)` + 「运行期可关闭」表述误导——参数 probe 时
   一次性读取，sysfs 写入不回滚已构建的 SKU。v2 改 **0444** 并以模块重载为
   唯一回滚路径（mt7915e 为 kmod 包 = .ko 模块，rmmod 可行）。**（审查第 2 条，成立）**
3. v1 的 5G 循环把低于 0x2d 的字节一律抬平（抹平信道组差异）且未做合规账。
   v2 改**加性补偿**（固件 per-rate 修正原样保留），5G 默认关、仅 ch157 域
   (5725-5850，CN EIRP 33dBm) 下评估启用；36-48 低段域(23dBm) 启用会超规，
   已写入操作警告。**（审查第 3 条，成立）**
4. 探针唯一化：`txpower_sku`（固件 TMAC 表）与 `iw txpower`（mac80211 运营值，
   走 `mt76_get_txpower`）与 `mphy->txpower_cur` 是三个不同的数，判据只认
   `txpower_sku` + dmesg boost 行。**（审查第 4 条，采纳）**
5. 另一处自纠：v1 的「法规表不参与（US/BO 探针）」结论作废——探针未触发
   信道重建，SKU 表是陈旧值；真实机制下 regdom 经 `chan->max_power` 参与
   2.4G 约束（本方案不动法规层，只回收合成修正，故不受影响）。

---

## 2. 改动范围

### 2.1 补丁（mt7915/mcu.c，+41 行）

- 头部注释块：机制、预期值、参数语义、回滚命令
- `txpower_boost_2g`（默认 **true**）/ `txpower_boost_5g`（默认 **false**），
  `module_param(..., bool, 0444)`
- `set_txpower_sku` 中 `get_power_bound()` 之后：按当前 band 回加
  `mt76_tx_power_path_delta(hweight16(chainmask))`，并 `dev_info` 打印抬升证据行

### 2.2 明确不改

| 不改 | 理由 |
|---|---|
| EEPROM 字节 / factory 分区 | 链路无消费者，写了也白写（v1 教训） |
| regdom / chan->max_power / DTS | 法规层保持原样；2.4G 超限为灰色操作记录在案 |
| 固件 per-rate 修正 | 加性补偿自动保留相对关系，无抹平 |
| hostapd / uci 无线配置 | 与本补丁正交 |

### 2.3 回滚（唯一有效路径）

```sh
# 现场（模块重载）
wifi down; rmmod mt7915e
modprobe mt7915e txpower_boost_2g=0 txpower_boost_5g=0
wifi up
# 持久化
echo "mt7915e txpower_boost_2g=0" > /etc/modules.d/mt7915e && reboot
```

mt7915e 为 kmod 包（.ko 模块），rmmod 可行；sysfs 写参数无效（0444 + probe 一次性）。

---

## 3. 量级与合规

### 3.1 2.4G（默认开）

- 每流 17→20dBm（+3dB）；双链合成 23dBm；按 3dBi 天线假设 EIRP ≈ 26dBm，
  **超 CN 2.4G 20dBm 上限 ~6dB**——灰色操作，记录在案，用户自担
- EVM 风险低：EEPROM target 0x29(20.5dBm) 合成本来就是 24dBm 出厂设计点，
  20dBm/流在表征区内（比 v1 假设的「越区改写」安全）

### 3.2 5G（默认关，阶梯验证）

- `txpower_boost_5g=1`：ch157 域(5725-5850, CN EIRP 33dBm) 每流 20→23dBm，
  合成 26dBm + 3dBi ≈ 29dBm EIRP < 33 ✓
- ⚠ 5G 若日后挪到 36-48 段（CN EIRP 23dBm），必须先 `txpower_boost_5g=0`，
  否则超规——写入刷机后配置注释
- PA/EVM 风险高于 2.4G（高 MCS 首当其冲），近场 iperf 验收不过即关

### 3.3 其他风险

温升 +2~4°C 级（满载）；远端 5G：2026-12-13 对照实测修订——「扫描消失」但实测仍可关联（-78dBm/65Mbps，见 §4.1），口径从「无解」改为「边缘可关联但不可靠」。

---

## 4. 验收（探针唯一化）

| 判据 | 探针 | 预期 |
|---|---|---|
| 补丁生效证据 | `dmesg \| grep "txpower boost"` | `2.4G SKU base 34 -> 40 (0.5dBm)` |
| SKU 表 | `cat /sys/kernel/debug/ieee80211/phy0/mt76/txpower_sku` | 2.4G 全速率 34→**40**；5G 默认不变 |
| 覆盖 A/B | 平板远端房间复测 | RSSI -67→约 -64；ping 52±40 → 约 45±30 |
| EVM 无恶化 | 近场 iperf3 高 MCS 吞吐 | 不降（降则关 boost 复测归因） |
| 温度 | `cat /sys/class/thermal/thermal_zone*/temp` 对比 | 满载 ≤ +4°C |

⚠ `iw dev ... info | grep txpower` 与 `iw phy` 显示值是 mac80211 信道功率
（mt76_get_txpower 运营值），**不随本补丁变化，不作判据**。

### 4.1 K2P 同位对照实测（2026-12-13，刷机前归因）

方法：K2P（k2p-a2-minimal，country=CN）置于 RAX 主路由原位（WAN MAC 克隆
RAX 的 `2c-15-e1-09-8f-7e`，K2P 2.4G BSSID 因此为 `2e:15:e1:09:8f:7e`），
RAX 断电；同一平板（MI-PAD-4，随机 MAC `66:34:11:84:99:68`）同一远端房间
测量点，2.4G 同为 ch1；读取手段 ADB `cmd wifi status`（该平板 shell 无 iw）
+ 平板内 `ping -c 60` 网关。

| 指标 | RAX3000M（2026-12-12 基线） | K2P（2026-12-13） | 差 |
|---|---|---|---|
| RSSI | -67 dBm | **-61~-62 dBm**（5 连采稳定） | K2P 强 ~5dB |
| 链路速率 | 115 Mbps | **144 Mbps** | 高一档 MCS |
| ping avg/抖动 | 52 ms ±40 | 36.6 ms ±30 / 33.2 ms ±21（两轮 60 包） | 快 15~19ms、抖动减半 |
| 丢包 | 未记录 | 5%、3%（3/60、2/60） | 基线缺测，无法对比 |

归因：

1. RSSI 是「发射功率+天线增益+路径损耗」的直接测量，不受干扰/时段影响。
   同台平板同位置同信道下 K2P 强 ~5dB，坐实 RAX 的 2.4G 出厂定校保守：
   K2P 的 MT7602（WiFi5，射频纸面不比 MT7981 强）在 ch1 跑 20~23dBm，
   RAX 被 SKU 压在 17dBm/流。
2. 对 v2 补丁的意义：+3dB（SKU base 34→40）预期收复 5dB 缺口的六成
   （-67→约 -64），剩余 ~2dB 属天线/FEM/个体校准差异，路径 B 覆盖不到；
   链路速率与延迟的改善随 RSSI 同向。
3. -61~-62dBm 下仍有 3~5% 丢包——远端房间本质是边缘 RF 位置，功率补丁
   改善余量但不改变其边缘属性；ping 抖动改善主要来自 MCS 提高（重传减少）。

测量口径与噪声：

- 平板摆放姿态差异引入 ±2~3dB 量级噪声；~5dB 的结论方向稳健，绝对值按区间理解。
- ping 目标 = 各自主路由网关（.1/.254），有线侧路径差异可忽略；时段干扰影响
  抖动不影响 RSSI。
- 平板对每个 SSID 用独立随机 MAC，换网络后 ADB 需经 mDNS 重新发现；
  MIUI「自动关闭无线调试」会令端端口消失，测试期间需保持屏幕常亮。
- K2P 固件版本口径：对照测试用的是现役 run#8（2026-12-02，无 PPE、无
  country 预置），非现分支 #32（9ee3a8a）。两版源码同钉 OpenWrt v25.12.6、
  驱动/固件 blob/DTS 零改动，.config 仅 +kmod-nft-offload——RSSI/链路速率
  不受影响；ping 到网关本机不进转发路径，PPE 缺席亦不影响延迟/丢包。
  PPE 差异只在 LAN↔WAN 路由吞吐类测试中才兑现（软转发 ~400-500Mbps vs
  硬转发近线速）。2.4G ch1 在默认域与 CN 域的上限同为 20dBm，country
  缺席不影响本节；若日后将 5G（149-161 需 CN 域解锁高功率）纳入对比，
  需注意现役机的法规域状态。

意外修订：断电前平板在远端实测仍关联着 5G ch161（-78dBm/65Mbps）——
此前「5G 扫描消失判无解（缺口 >20dB）」按本节口径修订为「边缘可关联但不
可靠」；扫描列表不可见 ≠ 无法关联。

**BSSID 归属歧义注记（2026-12-13 追加）**：K2P 克隆 RAX 的基础 MAC
（`2c-15-e1-09-8f-7e`）后，mt76 系驱动用同一套约定派生各射频 BSSID，
导致**两台设备的 5G BSSID 完全相同（`2c:15:e1:09:8f:7f`）**、2.4G 仅差
本地管理位（`2e:...:7e`）。双 AP 同网期间无法凭 BSSID 判归属（前述
-78dBm 链路的归属由时间线判定：RAX 断电瞬间该链路消失）。r34/r35 复测
时 K2P 断电、单 AP 在网，归属天然无歧义。

**LuCI「8dBm」显示假象定案（2026-12-13 追加）**：K2P LuCI 无线页
最大/当前功率显示 8dBm，疑其真实功率仅 8dBm（若真则 5dB 缺口归因翻转为
硬件缺陷）。近场裁决（平板距 K2P 1~2m，2.4G ch1）：实测 RSSI
**-17~-18dBm**、满速率 144Mbps（5G 近场 -24dBm/866Mbps 同证）。
8dBm 发射在此距离只能给到约 -35dBm 以弱，-18dBm 对应实际发射 ~20dBm 级
——LuCI 显示为 mt76 系「当前功率」（mac80211 运营值）假象，与实际
per-rate SKU 表脱节（同 §4 ⚠ 的 mt7915 口径），**§4.1 归因不变**。
近场 -18 → 远端 -61/-62 合计 ~43dB 路径损耗，室内多墙量级自洽。

### 4.2 r34 实机验收（2026-12-13，二级路由形态 + K2P 同窗口对照）

环境：r34 刷入（不保留配置），RAX 以二级路由接入 K2P 主路由（K2P
192.168.2.254 网关 + PPPoE，RAX LAN 192.168.3.1）；2.4G ch1 / HE40 / CN /
sae-mixed（r34 出厂默认 HE20，验收手动定 HE40；实验验证 HT40 行为等价后
回归 HE40，现代 ax 手机受益）。烧机后 RAX 露出真身 MAC（BSSID
`c8:75:f4:5c:e9:xx`——历史 `2c:15:e1` 系旧配置的覆盖值），BSSID 撞号随之
消失。平板 MI-PAD-4（11ac，2.4G 上限 HT40/144Mbps，与 K2P 对照同 PHY）。

验收探针结果：

| 判据 | 实测 | 判定 |
|---|---|---|
| dmesg boost 行 | `txpower boost: 2.4G SKU base 34 -> 40 (0.5dBm)`（开机 + wifi reload 共 4 条） | ✓ |
| SKU 表 | phy0/ch1 全基线 **40**（原 34）；HT/VHT mcs3-9 固件回落 38/35（EVM 保护，低速档满额 +3dB）；5G 未动（boost_5g=N） | ✓ |
| 远端 RSSI | -62~-65（5 连采均值 ~-63），基线 -67 → **+4dB**；同会话 K2P 同位 -54（摆放噪声 ±7dB 未受控） | ✓ |
| 近场吞吐 | 空口 **MCS15 满速率**（UL 144.4 / DL 130Mbps，expected 117Mbps）；应用层 26-29Mbps（ADB TLS 协议开销封顶，非空口瓶颈） | ✓（EVM 无塌） |
| 温度 | 开机闲置 53.6°C → 持续满速率负载稳态 **60.4~60.7°C**（远低于 ~105°C 降频阈；同条件无 boost 对照不可得，严格 +4°C 判据挂账） | ✓（绝对裕度大） |

同窗口 K2P 对照与延迟异常（重要负面结果）：

- 拥塞窗口（ch1 瞬时繁忙 51~54%，同频邻区 7 个、其一 40MHz 副信道压 ch5），
  r34 远端 ping **108~128ms ±150~183、秒级尖峰、丢包 0%**（重传吸收）；
  同分钟窗口切回 K2P（临时 SSID k2p-test）：**33.5ms ±16.7 干净**。
- AP 侧视角：RAX 听平板 -67dBm（SNR 16~19），**上行 MCS2~3 爬行**——ping
  请求走上行，低 MCS + 忙空口重传 = 队列堆积，TCP/ICMP RTT 随之崩塌
  （远端 adb pull 30MB 仅 0.2MB/s）。K2P 侧 UL 优势（互易性：平板听它
  -54 vs 听 RAX -62/-63）。
- HE40 与 HT40 实测等价（尖峰同现、近场同 MCS15 满速）→ HE 帧格式排除；
  HE20 下瞬时繁忙度同为 51% → 副信道暴露非主因；RAX CPU 空闲 95%、有线
  路径 dd 182Mbps → CPU/转发排除。
- 近场 ping 也只有 62~66±52ms（0% 丢包）——当日拥塞全域性，近场同样排队。
- 归因修订（r35 + K2P 终极对照后）：**远端 UL 大流量崩塌是平板侧问题**
  ——K2P 同窗对照同样崩（0.3MB/s + 链路死亡），三 AP 两驱动同一崩法；
  MI PAD 4 的 WCN3980 在 -58dBm 级信号下的 UL 批量传输出问题，与 AP 固件
  无关。r34 特有的「ping 秒级尖峰」仍是驱动级差异（同平板同窗 K2P/r35
  干净而 r34 尖峰），AP 侧 UL MCS2-3 爬行为其表象；受控摆放 A/B 复测
  仍挂账（控朝向噪声）。

口径与坑（运维注记）：

- 平板摆放重现性误差实测 ±7dB（同 AP 同位置：今早 -61/-62 vs 午间 -54），
  横向 RSSI 对比必须以同会话连续读数为准，跨会话只作方向参考。
- 平板每次在 AP 重启（wifi reload）后重关联卡死（3/3 复现，其他客户端
  正常），需手动开关 WiFi 恢复；换网后 adbd 有广播陈旧地址/端口全死的
  粘滞状态——MI PAD 4 + 今日 ROM 的组合行为，测试流程需预留人工干预。
- 满速负载下 ADB WiFi pull 应用层上限 ~26-29Mbps（TLS 协议开销），不能
  当空口吞吐用；真实空口速率看 assoclist 的 bitrate / expected throughput。

### 4.3 r35（mt_wifi 闭源栈）实机首测（2026-12-13）

环境：r35 刷入（无线全默认），RAX 仍为二级路由（LAN 3.1 / WAN 2.207 经
K2P DHCP，K2P 分发 IPv6 GUA）。闭源栈首启状态实证：mt_wifi + conninfra +
mtk_warp(+proxy) + **mtkhnat** 全装载、内核 taint ✓；blob `/lib/firmware/
MT7981_*`（EEPROM×2 / RAM_CODE / patch）✓；**无线首启自动拉起**（ra0/rax0
Master 直接可用）✓——§八待验证项之一关闭。

默认配置要点：schema 为 mtwifi 型（`MT7981_1_1`=ra0 2g + `MT7981_1_2`=
rax0 5g；`txpower='100'`、2.4G `noscan=1`、mu_beamformer=1、country=CN）；
2.4G auto→选中 ch13 HE40，手动定 **ch1**（对齐全部基线）；5G auto→ch60
HE160，手动定 ch161（HE160@161 不可用自动落 HE80，与历史形态一致）；
SSID 默认 OpenWrt-2.4G/5G **开放无加密**（已见陌生客户端 06:3C:5E 搭载，
日常使用应设密码）。

实测（远端房间 ch1，与 r34/K2P 同口径）：

| 指标 | r34（开源） | **r35（闭源）** | K2P |
|---|---|---|---|
| RSSI | -62~-65 | **-57~-61（均值 ~-58）** | -54~-62（噪声带） |
| ping | 108~128ms 尖峰 | **31.3ms ±26.2 干净** | 33.5±16.7 |
| 链路速率 | 65~144 波动 | 180~360Mbps（**2.4G VHT**） | 144 |
| DL push 10MB | 未测 | **50Mbps 应用层** | 未测 |
| UL pull | 0.2MB/s 爬行 | 爬行 + 链路死亡×3 | **0.3MB/s + 链路死亡** |

结论：

1. **RSSI 与 ping 双达标**：闭源驱动有效 EIRP ≥ K2P（txpower=100%，iwinfo
   报运营值 23dBm），小包延迟达 K2P 水平——r34 的 ping 尖峰病灶是开源
   驱动速率控制所致，闭源栈原生免疫（无需补丁）。
2. **2.4G VHT 是闭源栈真本事**：mt_wifi 在 2.4G 提供 VHT 编码（本平板
   VHT40 MCS9=200Mbps），速率天花板高于 11n 的 150。
3. **UL 大流量崩塌与 AP 无关**：K2P 终极对照同崩（0.3MB/s + 链路死亡），
   坐实平板侧（MI PAD 4 弱信号 UL 批量传输缺陷）；r35 症状更烈（死亡
   3 次，需 kill-server 或等自愈恢复）。
4. **闭源栈工具链局限**：iwinfo assoclist 不全（平板在线亦不列其条目）、
   `iwpriv ra0 get_mac_table` 段错误——AP 侧视图不可用。
5. 温度：闭源栈闲置 61.5°C → 负载 64.5~65.4°C，较 r34 高 ~4-5°C，裕度内。
6. fw4 flow_offloading_hw 与 mtkhnat 叠加：未测（需网关态吞吐压测），挂账。

---

## 5. 与整体覆盖方案的定位

不变：路径 B 是 +3dB 级微调工具，远端覆盖正解仍是「AP 挪近」（K2P）。
2.4G 提升后若远端体感达阈，K2P 优先级可再议——数据说话。
2026-12-13 对照后补充：K2P 本身就是 +5dB 级的即效方案（已实证），若对
远端体感不满意，K2P 长期作主路由、RAX 挪近是比刷补丁更大的杠杆；路径 B
是「留在 RAX 原位」时的对冲手段。
