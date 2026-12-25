# K2P A2 固件精简：调研、执行与结果

> 背景：16MB NOR flash 上跑 OpenWrt 25.12.6 + LuCI + 用户软件，固件体积直接决定
> overlay 余量。本文记录 2026-12 精简调研 → 拍板 → run #8 执行的完整闭环。
> 基座：本仓库 `k2p-a2-minimal` 分支（官方 OpenWrt 25.12.6，apk 包管理，内核 6.12.x）。

## 一、空间基线（精简前，run #7 实测）

| 项 | 值 |
|---|---|
| sysupgrade.bin | 11,207,208 B = 10.69 MiB |
| IMAGE_SIZE 上限 | 15,125,248 B ≈ 15.38 MiB |
| overlay（rootfs_data） | 5.0 MiB 总量 / 4.7 MiB 可用 |
| 安装包数 | 160 |

## 二、可精简项的核查方法（先证据后动手）

逐项确认三件事再动手：**apk 压缩大小 ≈ squashfs 增量**、**依赖链上有人反向依赖吗**
（apk installed db 的 D 字段实查）、**移除后跟随消失哪些包**。

| 项 | 大小 | 核查结论 |
|---|---|---|
| kmod-crypto-hw-eip93 | 13.6 KiB | target DEFAULT_PACKAGES 注入项；无人反向依赖；仅 IPsec/L2TP 场景用 |
| bash + libncurses6 + libreadline8 + terminfo | 646 KiB | 无人依赖 bash、系统零 bash 脚本、root 登录 shell 本就是 /bin/ash |
| wget-ssl + libpcre2 | 306 KiB | curl 链留任覆盖下载/API（注意确认 curl 链接的 TLS 库，见 §五） |
| ip-full → ip-tiny + libbpf1 + libelf1 | 258 KiB | 无 xfrm/bpf 细节需求；ip-tiny 仍提供虚拟包 `ip`，ddns 等依赖不受影响 |

**不可删项（依赖链硬约束，曾误判可删）**：

- `ubi-utils`：`base-files` 和 `fstools` 的硬依赖——删不了。
- `uboot-envtools`：device_packages 负号（`-uboot-envtools`）已生效，实机本就没装；
  manifest 里见到它属 target 级清单的干扰项。
- PPPoE 全栈（`kmod-ppp*` + `luci-proto-ppp`，179.5 KiB）：`luci-proto-ppp` 是
  luci-light 硬依赖；按拍板保留（拆 luci 集合不值当）。

## 三、底座评估：24.10 不值得换（数据在案）

| 对比项 | 24.10.4 | 25.12.6 |
|---|---|---|
| 官方 K2P 同口径固件 | 7.31 MiB | 7.75 MiB |
| 内核 | 6.6.x | 6.12.x |
| 包管理 | opkg（非主线方向） | apk（上游主线） |

自编译比官方大 3 MiB 的全部来源 = luci + 用户软件；底座差异仅 0.44 MiB。
换底座 = 内核倒退 + 包管理倒退 + 预置脚本重写 + .config 重做，**无体积红利**。
除非 apk 生态遇到实际障碍，否则不动。

## 四、执行内容（run #8，commit `68291aa`）

```kconfig
# A 组：target DEFAULT 注入项，需显式 not set 覆盖
# CONFIG_PACKAGE_kmod-crypto-hw-eip93 is not set

# B 组：CLI 取舍（bash 全家桶 / wget-ssl / ip-full→ip-tiny）
# CONFIG_PACKAGE_bash is not set
# CONFIG_PACKAGE_wget-ssl is not set
CONFIG_PACKAGE_ip-tiny=y
```

同步增补透明代理内核支撑（ShellCrash/mihomo 前置，详见 shellcrash 文档）：

```kconfig
CONFIG_PACKAGE_kmod-nft-tproxy=y   # DEPENDS 自动带入 nft-core + nf-tproxy + nf-conntrack
CONFIG_PACKAGE_kmod-tun=y          # TUN/TAP，AutoLoad 30，无外部依赖
```

## 五、执行结果（run #8 实测，均优于预期）

| 项 | 预期 | 实测 |
|---|---|---|
| 固件体积 | ~9.5 MiB | **8.44 MiB**（10.69 → 省 2.26 MiB） |
| 包数 | — | 160 → 144（移除 20 / 新增 4） |
| overlay 余量 | ~5.9 MiB | 待刷入实测 |

比预期多省约 1 MiB 的原因（跟随消失链比预想长）：

- `libopenssl3` 离场——**唯一消费者是 wget-ssl**。curl/libcurl4 本就链接
  `libmbedtls21`（openwrt 的 curl 默认 mbedtls flavor），TLS 链完好，
  ca-bundle / apk-mbedtls / libustream-mbedtls 全保留。
- `libbpf1` + `libelf1`（ip-full 跟随）、`libatomic1`（bash/readline 跟随）。
- eip93 的 crypto 依赖链（authenc/des/md5/sha1/manager/aead 等 8 项）跟随 =m
  全部不进镜像。

manifest diff 逐包核对（移除 20：bash/wget-ssl/ip-full/eip93 + 上述跟随项；
新增 4：ip-tiny、kmod-nft-tproxy、kmod-nf-tproxy、kmod-tun）。

## 六、eip93 的 kconfig 行为备注（对未来同类操作有普适价值）

对 target DEFAULT_PACKAGES 注入的包，`.config` 写显式 not set 后经 `make defconfig`
会**回填为 `=m`**（模块默认），而不是保持 n：

- `=m` 的效果：apk 仍被**构建**（出现在构建产物 packages/ 目录），但**不装进镜像**
  （manifest 实证无此项）——固件/overlay 零占用，精简目标达成；
- 依赖链跟随：`=m` 包的依赖同样 `=m` 构建不安装；
- **CI 防呆只拦 `=y` 是正确判据**——拦 `=m` 会永远失败（`=m` 是 kconfig 的稳定回填态），
  想彻底不构建只能改 target 层定义（patch 源码树，不值得）。

## 七、产物验证方法论（每次构建后执行）

1. **CI 防呆全绿**：defconfig 后逐项 grep 校验（设备符号 / DTS 布局 / USE_APK /
   kmod-nft-tproxy / kmod-tun / eip93 不得为 y / uhttpd 修复版版本断言），任何一项失败 1 分钟内快速失败。
2. **体积对照**：sysupgrade.bin 与基线/预期对比，异常缩小也要查 diff（可能丢了不该丢的）。
3. **manifest diff**：与上一版逐包对比，精确核对增删项与预期清单一致。
4. **SHA256 三方核对**：构建产出的 sha256sums ↔ 实际下载文件 ↔ 档案记录值。
5. **关键功能链抽查**（本次：curl→libmbedtls TLS 链、ca-bundle、apk-mbedtls 在位）。

## 八、同日关联结论

- 官方 feed 现代代理核心全部超 16M 预算：xray-core 10.3 MiB / sing-box 14.6 MiB /
  v2ray-core 11.9 MiB（apk 实测）——科学上网走"核心驻留 RAM"路线，
  见 [k2p-a2-shellcrash-mihomo.md](k2p-a2-shellcrash-mihomo.md)。
