# 闭源驱动固件（shiyu1314/openwrt-rax3000m）无线优化借鉴分析

> 2026-12-12。用户问题：「很多固件宣称使用闭源驱动并对无线有优化，是否可以借鉴？」
> 背景：远端房间覆盖优化（路径 B 文档：mt7981-txpower-path-b-20261212.md）。

## 1. 仓库解剖（实证）

| 层 | 实体 | 证据 |
|---|---|---|
| 构建编排仓库 | shiyu1314/openwrt-rax3000m（25.12 分支） | patch/diy 仅 3 个无关补丁（rust/模块符号/firewall4）；config-common 是关键 |
| 源树 | shiyu1314/openwrt-source（workflow clone） | op.yml：`REPO_URL=.../openwrt-source` |
| 上游技术源 | **chasey-dev/immortalwrt-mt798x-rebase** | README：ImmortalWrt @7e9c221 + **mediatek/mtk-openwrt-feeds @fed7034**（kernel-6.12 补丁）导入 |

config 实证（config-common 全文 grep）：

```
CONFIG_MTK_MT_WIFI=y              ← MTK 闭源 mt_wifi 全栈驱动（20260601 版）
CONFIG_MTK_WHNAT_SUPPORT=m        ← WiFi 硬件 NAT（WED 引擎）
CONFIG_PACKAGE_kmod-mediatek_hnat=y ← HNAT/PPE 硬件转发
CONFIG_WED_HW_RRO_SUPPORT=y       ← 硬件接收重排序卸载
CONFIG_MTK_APCLI_SUPPORT=y        ← ApCli（闭源栈自己的中继接口）
```

## 2. 重要事实修正

此前判断「MTK 闭源驱动锁 4.x/5.4 老内核、与 6.12 不可移植」**已过时**：
chasey-dev 已把 mtk-openwrt-feeds（官方 6.12 世代）rebase 进 ImmortalWrt，
mt_wifi 20260601 版可在 6.12 内核工作。闭源栈与 25.12 共存**技术上成立**。

## 3. 「无线优化」的构成拆解

| 优化项 | 实质 | 对「信号覆盖/RSSI」的作用 |
|---|---|---|
| WHNAT/WED | 无线流经 PPE 硬件转发（省 CPU、多流吞吐） | **零** |
| HW RRO | 接收重排序硬件卸载（省 CPU） | **零** |
| mt_wifi 速率栈 | 闭源 rate adaptation/漫游策略（体感差异） | **零**（不碰功率表） |
| ApCli 中继 | 闭源栈自带的 STA+AP 中继 | 间接（与 mt76 的 sta+ap 同级） |
| **发射功率** | **同一份 EEPROM（factory 分区）校准字节** | **无免费午餐——校准天花板一致** |

关键判据：mt_wifi 与 mt76 读的是**同一份 factory 分区 EEPROM**（含每链路
目标功率/回退表）。闭源驱动的「信号好」传闻来自速率策略与吞吐手感，
不是功率超频。功率提升的路径 B 补丁结论**不受影响**。

## 4. 借鉴可行性分级

> 2026-12-12 深挖补充（官方 feeds 实证）：
> - chasey-dev 树（分支 25.12）的闭源栈是 **vendor 进树**的：`package/mtk/drivers/`
>   = conninfra + mt_wifi(7673) + warp + wifi-profile 四件套，外加 558 颗内核补丁
>   （含私有 WED 变体：`999-dts-99 use logan-wed instead of upstream-wed`）。
> - **官方公开 mediatek/mtk-openwrt-feeds 里没有 mt_wifi 驱动本体**：feed/kernel
>   只有 crypto-eip/fips-debugfs/mtk_npu/pce（mt7987/7988 世代），25.12/files 的
>   package/mtk 仅 optee 等小件。闭源 WiFi 驱动走 MTK 私有 SDK 渠道发放，
>   chasey-dev 的四件套来自 SDK drop 而非公开 feeds。
> - 官方 feeds 对本项目真正沾边的只有 `0014 add-mtkhnat`（我们已有 mt76+PPE
>   流卸载，不需要）与 BMT/NMBM NAND 补丁（上游已覆盖）。
> - mt_wifi 的 `mt7981-fw-20260601` blob 是闭源驱动私有格式，与 mt76 期望的
>   WM/WA 固件接口未必同构——「换装试验」成功率需下调；mt76 生态内的干净
>   路径是核对 linux-firmware 上游有无更新版 mt7981 blob。

| 项 | 可借鉴度 | 代价 | 对本场景收益 |
|---|---|---|---|
| 功率/覆盖 | **无可借鉴** | — | 功率约束在驱动算术层（SKU = 2×chan->max_power − path_delta，见 path-b 文档 v2），与驱动闭源与否无关 |
| WHNAT+mt_wifi 全栈 | 原则可移植，实际不建议 | mt_wifi 是非 mac80211 全栈驱动（自带 cfg80211 胶水），移植=替换整条无线栈+hostapd 适配+维护 MTK feeds 同步；与 ImmortalWrt 树深度耦合 | ≈0（瓶颈是 RSSI，不是 CPU/吞吐） |
| 新版 MCU 固件 blob（mt7981-fw-**20260601**） | **可廉价试验** | 把 feeds 的新固件文件换给 mt7981-firmware 包；mt76 与新 MCU ABI 兼容性需实测，失败即回退旧 blob | 未知但免费：速率自适应/稳定性或有改善 |

## 5. 结论

1. 该仓库的「闭源驱动无线优化」= **转发吞吐/CPU 卸载/速率手感**，无一触及
   发射功率与覆盖半径；功率瓶颈仍是 EEPROM 校准（17dBm/2.4G），路径 B 补丁
   是唯一有效杠杆，方案不变。
2. WHNAT 全栈移植属「整套换心脏」工程，收益与远端覆盖痛点不匹配，放弃。
3. **值得顺手一试**：20260601 版 MCU 固件 blob 换装试验（独立小实验，
   回退容易；成功率中等，失败无损失）。
4. 情报价值：chasey-dev 的 6.12 rebase 树确认了「闭源栈在 25.12 可行」——
   若未来需要 WHNAT（如无线多流满载 CPU 瓶颈），此路线保留为已知选项。
