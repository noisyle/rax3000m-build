# MT7981 发射功率提升工程方案（路径 B）——改动范围与原理

> 2026-12-12 定稿。前置实测见本文 §1（全部数据来自 RAX3000M-NAND 实机 +
> mt76 39c960c3 源码静态分析）。结论：**驱动内存副本改写**是唯一有效杠杆，
> 法规表路径（fake regdb）已被探针实证死亡。

---

## 0. 结论速览

| 项 | 值 |
|---|---|
| 手段 | mt76 驱动补丁：EEPROM 载入后、上传固件前，在驱动内存副本中改写功率校准字节 |
| 量级 | 2.4G 17→20dBm（**+3dB**）；5G 20.5→22.5dBm 起步（**+2dB**，可阶梯试到 +3.5） |
| 改动范围 | 仅 1 个补丁文件（`package/kernel/mt76/patches/`）+ 我们的 `.config` 不动 |
| 闪存 | **不写**（factory 分区原样）——回滚 = 模块参数关掉或卸补丁，重启即净 |
| 远端收益 | 2.4G RSSI -67→约 -64dBm，ping 抖动 52±40ms → 约 45±30ms（「略稳」级） |
| 5G 远端 | 无解（缺口 >20dB，+2~4dB 从「扫不到」到「还是扫不到」） |
| 风险 | EVM 恶化/PA 未表征区/温升 +2~4°C；2.4G 超 20dBm EIRP 违反 CN 法规（灰色） |

---

## 1. 原理：功率管线的完整证据链

### 1.1 三层模型与本机实测真相

功率约束链理论上是 `min(EEPROM 校准表, 法规表)`，但本机实测推翻了「法规表参与」：

| 实验 | 2.4G SKU 表 | 5G 名义功率 | 结论 |
|---|---|---|---|
| CN 基线（2.4G 限 20 / 5G ch149-161 限 33） | 全速率 34 = **17dBm** | 27dBm | — |
| `iw reg set BO`（5G 低段限 30） | 34 不变 | 27 不变 | 5G 不看法规表 |
| `iw reg set US`（**2.4G 限 30dBm**） | **34 不变** | 27 不变 | **2.4G 也不看法规表** |

→ 本固件栈的数据帧功率 = **纯 EEPROM 出厂校准值**。伪造 regulatory.db（路径 A）
无论怎么改，固件 SKU 层根本不读它。唯一约束是 EEPROM。

### 1.2 EEPROM 实测解码（debugfs 全量转储 + 与 SKU 表交叉验证）

`/sys/kernel/debug/ieee80211/phy*/mt76/eeprom`（驱动内存副本，内容与
`/dev/mtd2 "factory"` 一致）中找到的功率字节：

| 区域 | 字节值 | 换算 | 对应 SKU 表实测 |
|---|---|---|---|
| 0x462-0x484（2.4G 功率块） | 0x24 / 0x22 交替 | 18 / 17 dBm | 全速率统一 34 = 17dBm（两条链路取 min）✓ |
| 0x441-0x450（5G 每链路块，stride 5） | 链路0 = 0x29 (20.5)，链路1 = 0x28 (20) | 20.5 / 20 dBm | VHT80 mcs0 = 41 = 20.5dBm ✓ |

对照：兄弟板卡（同为 MT7981 的小米 AX3000T 等）2.4G 普遍校准到 0x28 (20dBm)。
**RAX3000M 是 CMCC 出厂刻意压到 17dBm**（成本板散热/PA 设计保守）。

⚠ 两个待定钉细节（补丁开发首日一行 debug print 解决）：
- 0x462-0x484 块内 0x24/0x22 的逐字节语义（链路维 vs 逐速率维）；
- OpenWrt 对 mt76 快照可能携带本地补丁，V2 偏移定义与上游 header
  （`MT_EE_TX0_POWER_*_V2 = 0x441/0x445`）可能有 ±几字节的偏移差。
  5G 块与 V2 定义吻合良好，2G 块以实测为准。

### 1.3 「iw 显示 20/27」是假象

hostapd/LuCI 显示的 20dBm/27dBm 是**名义值**（hostapd 按 regdom 上限设置的
`power_level`），只进控制帧策略和 UI；数据帧实际功率由固件 SKU 表执行
（即 §1.2 的 17/20.5dBm）。这就是「LuCI 拉功率无效果」的机制解释。

### 1.4 数据通路（补丁视角）

```
开机 probe
 → mt7915_eeprom_load()
     ← NAND: /dev/mtd2 "factory" 读入 → 驱动内存副本 dev->mt76.eeprom.data
 → [补丁插入点] mt7915_eeprom_boost_txpower()   ← 唯一改动点
 → mt7915_eeprom_parse_hw_cap() / MCU 初始化
     mt76_connac_mcu_set_rate_tx_power()
       ├ mt7915_eeprom_get_target_power()   ← 读的已是改写后的副本
       ├ mt7915_eeprom_get_power_delta()    ← (0x7d3 EN 位=0，未启用，不参与)
       └ build_sku() → MCU CMD → WM 固件按表发射
```

关键事实：**驱动内存副本是 WM 固件功率表的唯一来源**。改它 = 改全部；
而 `txpower_sku` debugfs 节点直接向 MCU 查询在用表值——天然就是验证探针。

---

## 2. 改动范围

### 2.1 核心（唯一必改件）：mt76 驱动补丁

文件：`package/kernel/mt76/patches/399-mt7981-txpower-boost.patch`
（OpenWrt 树内 mt76 位于 `package/kernel/mt76`，patch 目录自动套用）

改动内容（约 40 行）：

```c
/* mt7915/eeprom.c 增补 */
static bool txpower_boost = true;           /* 模块参数，运行期可关 */
module_param(txpower_boost, bool, 0444);

#define BOOST_2G_NEW 0x28   /* 20 dBm：对齐兄弟板卡校准值 */
#define BOOST_5G_NEW 0x2d   /* 22.5 dBm：第一步阶梯 */

static void mt7915_eeprom_boost_txpower(struct mt7915_dev *dev)
{
	u8 *eeprom = dev->mt76.eeprom.data;
	int i, n = 0;

	if (!txpower_boost || !is_mt7981(&dev->mt76))
		return;

	/* 只升不降、跳过 0x00 填充字节；偏移以 debug print 定钉为准 */
	for (i = 0x462; i <= 0x484; i++)          /* 2.4G 块 */
		if (eeprom[i] && eeprom[i] < BOOST_2G_NEW) { eeprom[i] = BOOST_2G_NEW; n++; }
	for (i = 0x441; i <= 0x450; i++)          /* 5G 每链路块 */
		if (eeprom[i] && eeprom[i] < BOOST_5G_NEW) { eeprom[i] = BOOST_5G_NEW; n++; }

	dev_info(dev->mt76.dev, "txpower boost: %d bytes raised (RAM copy only)\n", n);
}
```

调用点：`mt7915_eeprom_init()` 中 `mt7915_eeprom_load()` 成功之后、
`parse_hw_cap()` 之前（此窗口内副本尚未被任何消费者读取）。

集成方式：
- 补丁文件进我们 build 仓库（main 分支），CI 自动套用，产物命名/体积闸不变；
- 体积代价 ~2-4KB（15744KiB 硬顶余量充足）；
- 无 kmod ABI 变化（不改版本串）；mt76 快照升级时可能需 rebase（维护项）。

### 2.2 明确不改的东西（均经实证或论证排除）

| 不改 | 理由 |
|---|---|
| regulatory.db / regdom | §1.1 探针实证固件 SKU 层不读法规表 |
| hostapd txpower 配置 | 名义值（§1.3），对数据帧无效 |
| factory 分区（mtd2） | 驱动内存副本已足够；写 flash 引入变砖面且无增益 |
| RATE_DELTA 表（0x7d3/0x81e） | EN 位 = 0，未启用，不参与功率计算 |
| TSSI 校准/precal 组 | 闭环温控系数与功率目标解耦；动了反而可能打架 |
| country=CN uci 预置 | 保持合规域声明不变（灰色操作发生在驱动层，无需伪装域） |

### 2.3 可选变体：直接改 flash（不推荐）

`mtd_write` 改写 mtd2 对应字节同样生效（驱动每次 probe 从 flash 重读）。
**不推荐**理由：factory 分区含 MAC 地址/射频校准全量数据，误写无回滚；
且 achieve 同样效果只需要驱动层字节改写。仅当「不想维护补丁」时才考虑，
并须先 `dd if=/dev/mtd2 of=/tmp/factory.bak` 全量备份。

---

## 3. 量级预期与物理风险

### 3.1 收益账

| 项 | 现值 | 提升 2.4G 后 | 预期体感 |
|---|---|---|---|
| 2.4G 数据帧功率 | 17dBm | 20dBm（+3dB = 2×） | 远端 RSSI -67→-64 |
| 远端 ping（平板实测） | 52ms ±40 | 约 45ms ±30 | 「略稳」，有感但非质变 |
| 5G 远端覆盖 | 扫描消失 | +2~3.5dB 仍 < -80 | **无解，不变** |

### 3.2 风险清单

1. **EVM/误码**：0x22→0x28 超出本板出厂表征点。同为 MT7981 的兄弟板在
   0x28 正常工作 → 硅片余量大概率足够；但「本板 PA 网络 + 散热」的组合
   未经验证。表现：高 MCS 吞吐不升反降（近场 iperf 对比即可检出）。
2. **温升**：PA 功耗 ∝ 功率，+3dB 约 +2×电流 → 满载 +2~4°C。
   RAX 无风扇、屏蔽罩内散热受限，夏季高温需复测。
3. **TSSI 适配**：闭环校准的目标点被抬高后，补偿范围外移，极端温度下
   实际发射功率可能偏离目标（这是「阶梯试探」而非一步到位的原因）。
4. **合规**：CN 2.4G EIRP 上限 20dBm。EEPROM 17dBm 时 EIRP ≈ 20~22dBm
   （+天线增益），改 20dBm 后 EIRP 明确超限。干扰邻居的道德/执法风险自担。
5. **芯片寿命**：连续满功率长流下 PA 老化加速——家用场景实际影响可忽略。

---

## 4. 实施顺序（每步可独立回滚）

1. **定钉**（开发首日）：补丁 v0 = 只加 debug print（打印 0x440-0x490 区
   逐字节 + get_target_power 的返回值），dmesg 对照 SKU 表 → 钉死偏移映射。
2. **补丁 v1（仅 2.4G）**：0x22→0x28（+3dB）。模块参数 `txpower_boost`
   可在 `/etc/modules.d/` 传参关闭，实现 A/B 对照。
3. **验收三件套**：
   - `cat .../phy0/mt76/txpower_sku` → 全速率 34→40；
   - 平板远端房间复测 RSSI + ping（对照基线：-67dBm / 52ms±40）；
   - 近场 iperf3（高 MCS 吞吐不得下降 = EVM 未恶化）+ 温度读数对比。
4. **补丁 v2（5G，视 v1 结果）**：0x28→0x2d（+2dB）起步，同法验收；
   有效再试 0x30（24dBm）。注意高 MCS 的 backoff 字节同步保留相对关系
   （补丁只抬基线，不抹平 backoff）。
5. **回滚**：`txpower_boost=0`（或卸补丁重编）→ 行为与原厂逐位一致；
   flash 全程未动。

---

## 5. 与整体覆盖方案的定位

路径 B 是**微调工具**（+3dB 级），不是覆盖方案：远端房间的链路预算缺口
是 10-20dB 级，正解仍是 K2P 有线 AP（+20dB 级）。若决定做路径 B，
建议放在 K2P 落地**之后**作为锦上添花——先拿到 20dB，再锦上 +3。
