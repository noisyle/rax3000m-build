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

温升 +2~4°C 级（满载）；远端 5G 覆盖无解（链路缺口 >20dB）不变。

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

---

## 5. 与整体覆盖方案的定位

不变：路径 B 是 +3dB 级微调工具，远端覆盖正解仍是「AP 挪近」（K2P）。
2.4G 提升后若远端体感达阈，K2P 优先级可再议——数据说话。
