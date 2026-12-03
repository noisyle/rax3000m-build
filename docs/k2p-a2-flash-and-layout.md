# K2P A2 分区布局两制式与刷机经验

> 核心结论先行：**K2P 的固件布局有两种制式且互斥**——刷错布局 = panic 循环重启；
> 跨布局切换的正确入口是 OpBoot `upgrade.html` 的布局选择，而不是 sysupgrade。
> 本文所有机制结论来自 2026-12-01 一次真实"翻车→定位→修正"全过程与内核源码证据。

## 一、两种布局制式

| | 0x50000（公版 / breed 布局） | 0xa0000（原厂 / 上游官方布局） |
|---|---|---|
| firmware 分区起点 | `0x50000`，大小 0xfb0000 | `0xa0000`，前面有 320KB `permanent_config` 分区 |
| permanent_config | **无**（`/proc/mtd` 无此分区） | 有（320K） |
| 谁在用 | breed/OpBoot 公版分区表、恩山 sssddddff 系固件、**本仓库产出**（DTS 覆盖） | 上游官方 OpenWrt/ImmortalWrt 固件 |
| 刷入方式 | OpBoot 默认布局直刷 | OpBoot `upgrade.html` 选 0xa0000 |

**布局互斥铁律**：两种布局的固件**不可 sysupgrade 互刷**。固件镜像本身
（uImage + squashfs）不含布局信息、完全同构；布局差异全在**内核 DTS 分区表**。
DTS 声明的 firmware 起点与固件实际落位不一致时，内核 mtdsplit 解析失败 → 无 rootfs
→ panic → watchdog 复位 → 循环。

## 二、panic 循环的根因（源码级）

`target/linux/generic/files/drivers/mtd/mtdsplit/mtdsplit_uimage.c` 的行为：

- 内核**只在 firmware 分区内、按 64K 擦除块边界**逐块找 uImage magic；
- **rootfs（squashfs）搜索仅发生在"找到 uImage 之后"**；
- 找不到即 `no uImage found` → 无 rootfs 可挂载 → panic 循环；
- **没有任何"任意位置找 squashfs 签名"的兜底**。"squashfs 落在扫描区内所以能启动"
  属错误推断，已被实测推翻。

错位模型（首刷翻车现场还原）：

```
固件实际落位:  0x50000（OpBoot 公版布局刷写）
内核 DTS:      firmware@0xa0000（原厂布局）
内核扫描区间:  [0xa0000, 0x1000000) 按 64K 边界找 magic
              0xa0000 处 = uImage 内部数据（非 magic），其后全是 squashfs
→ no uImage found → panic → watchdog → 循环
```

## 三、OpBoot 实操要点

1. **OpBoot ≠ breed**：HackPascal 的 OpBoot 复用 breed 的 Web 控制台框架，
   页面标题同样是"Breed Web 恢复控制台"。确认 bootloader 身份的正确姿势：
   **读 mtd0 内嵌 HTML** 找 `opboot.html` / `Version:` 字样，别信页面标题。
2. **入口**：断电 → 按住 reset → 上电 3–5 秒 → 松开 → 电脑接 LAN 口设
   `192.168.1.x` → `http://192.168.1.1`。
3. **`upgrade.html` 原生支持布局选择**（下拉：0x50000 默认 / 0xa0000）——
   这是跨布局刷入的正确入口，比"initramfs 中转 + 手工 mtd"简单一个数量级。
   遇到布局问题先翻 bootloader 页面功能，再设计绕路方案。
4. **OpBoot 有固件数据 CRC 校验**：切换布局直刷时，旧布局位置残留的残缺 uImage
   会被 CRC 校验自动跳过——**无需清残留**（320KB 0xFF 填充件方案可备而不用）。

## 四、本仓库的 DTS 覆盖方案

本分支产出 0x50000 布局固件：仅覆盖一个 DTS 文件
（`files/target/linux/ramips/dts/mt7621_phicomm_k2p.dts` → 源码树同名文件，
分区表改 `firmware@0x50000` 0xfb0000、删 permanent_config），配合 workflow
"Verify target device" 步骤防呆（grep `reg = <0x50000 0xfb0000>`，覆盖失败即
1 分钟内快速失败）。已历经 OpBoot 直刷（0x50000 默认布局）与 LuCI sysupgrade
同布局升级两个方向实测。

注意事项：

- `files/target/...` **不属于 rootfs 覆盖层**——`$(TOPDIR)/files` 只进 rootfs，
  源码树级别的覆盖必须直接 `cp` 进 openwrt 源码（详见 build-notes 文档）。
- 上游官方固件（0xa0000）与本分支固件不可 sysupgrade 互刷；从官方固件切换到本分支
  固件必须经 OpBoot 布局选择（选 0x50000）。

## 五、恢复手段清单（刷机前逐项确认）

| # | 手段 | 说明 |
|---|---|---|
| R1 | OpBoot 网页刷机（含布局选择） | 救砖第一入口，全程未动的 bootloader |
| R2 | 旧现役固件（同布局 zip） | OpBoot 刷回 = 回到旧稳定态；实测一次成功 |
| R3 | 整片 flash 转储 + CH341A 编程器 | 救砖底线：bootloader/factory/固件全量回写 |
| R4 | factory 分区单独备份（64K） | 无线校准数据；md5 校验三方一致后才可信 |
| R5 | 刷前固件区转储 + `sysupgrade -b` 配置备份 | 翻车变"零损耗排错"的基石 |
| R6 | 本仓库构建归档（Actions 保留 90 天 + 本地 SHA256 记录） | 重装/恢复到任一历史构建态 |

## 六、刷机纪律（经验教训浓缩）

1. **刷前必做**：恢复手段 R1–R5 逐项确认可用；SSH 免密/管理通道基线核验。
2. **Web 刷写"页面崩溃"= 刷写中断**：固件区只写入部分数据。刷写中切勿刷新/关闭
   页面；页面卡住属正常（SPI 写 8MB 需 1–2 分钟），等 2–3 分钟再处理。
3. 中断后**必须完整重刷**，不可带着残缺固件重启。
4. **bootloader 全程不动**是底线。
5. **uImage 头四元组**（magic/comp/load+entry/type）是格式兼容性快速判据：
   出问题时先比对"能启动的基准固件"与"翻车固件"的头 64 字节，同构即可排除
   bootloader 格式嫌疑，把排查收敛到分区解析阶段。
6. 未保留配置的刷入 = 全新初始化（authorized_keys / host key / 手装包全部重置），
   远程运维通道要有重建预案（预置脚本见 build-notes 文档）。

## 七、实测换机路径备忘（0x50000 体系内）

- 本分支固件 → 本分支固件：LuCI sysupgrade / `sysupgrade` 直刷 ✓
- 上游官方（0xa0000）→ 本分支：OpBoot 选 0x50000 布局刷入
- 本分支 → 上游官方：OpBoot 选 0xa0000 布局刷官方 sysupgrade.bin
- 回到任何旧状态：OpBoot 刷旧固件（R2）或编程器整片回写（R3）
