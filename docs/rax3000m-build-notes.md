# RAX3000M 构建工程化与 CI 防呆

> 依据 `.github/workflows/build.yml`、仓库根 `.config` 与 `files/` 预置脚本整理。
> 基座 OpenWrt v25.12.6，`ubuntu-24.04` runner，手动 `workflow_dispatch` 触发。

## 一、流水线结构

```
Checkout
→ Install toolchain（apt 重试加固）
→ Clone OpenWrt v25.12.6
→ Setup feeds（official + passwall + passwall_packages）
→ Apply config（仓库根 .config → openwrt/.config）
→ Apply rootfs overlay（files/ → openwrt/files/）
→ make defconfig
→ Verify target device（五项快速失败）
→ make download -j8
→ make -j$(nproc) || make -j1 V=s
→ Show firmware output
→ Upload artifact（rax3000m-nand，90 天）
```

定时 cron 在 workflow 内注释保留，未启用（60 天无活动会被 GitHub 自动停用）。

## 二、五项防呆（Verify target device）

`make defconfig` 会**静默丢弃**不满足条件的符号；若不校验，可能构建出默认机型 `openwrt_one`
或缺关键包的固件，白费约 3.5 小时。CI 在 1 分钟内快速失败：

| # | 校验 | 防的是什么 |
|---|---|---|
| 1 | `CONFIG_TARGET_DEVICE_mediatek_filogic_DEVICE_cmcc_rax3000m=y` | 缺 `TARGET_MULTI_PROFILE=y` 时设备符号被丢弃 → 回退默认机型 |
| 2 | `CONFIG_PACKAGE_luci-app-passwall=y` | PassWall feed 失效/地址错 → 符号被静默丢弃 |
| 3 | `CONFIG_USE_APK=y` | apk 源列表 `/etc/apk/repositories.d/distfeeds.list` 不生成 → 换源脚本 sed 目标不存在 |
| 4 | `CONFIG_PACKAGE_kmod-tcp-bbr=y` | BBR 必须走 kmod 包；裸 `CONFIG_TCP_CONG_BBR=y` 会被 defconfig 丢弃 |
| 5 | `CONFIG_PACKAGE_v2ray-geoip=y` | PassWall 分流需要 geo 数据，但其 LUCI_DEPENDS 不含它，须显式勾选 |

> K2P 分支的防呆还查 DTS 布局与 `kmod-nft-tproxy` / `kmod-tun` / eip93；
> 本分支无 DTS 覆盖、不需要透明代理内核模块，故不套用那六项。

## 三、defconfig 静默丢弃机制

- 设备符号只在 `CONFIG_TARGET_MULTI_PROFILE=y` 时存在；缺了它，
  `CONFIG_TARGET_DEVICE_mediatek_filogic_DEVICE_cmcc_rax3000m` 会被静默丢弃。
- 第三方 feed 未成功 `feeds update/install` 时，`luci-app-passwall` 等符号也会消失。
- 裸内核符号（如 `CONFIG_TCP_CONG_BBR`）不是 buildroot 的 Kconfig 符号，
  写进 `.config` 无效；必须选 `kmod-tcp-bbr` 包。
- `kmod` 包的 `DEPENDS` 会自动带入一串依赖；manifest diff 时不要误判为“多选了”。

## 四、runner 网络加固

故障史：`security.ubuntu.com` 偶发 `Connection failed / 503`，apt 重试 37 分钟后 exit 100。
workflow 加固两层：

1. `Acquire::Retries "8"`（单包下载重试）；
2. `apt-get update` 与 `apt-get install` 各整体重试 3 次，间隔 60s。

依赖清单按官方 README；**不含 `python3-distutils`**（Python 3.12 / Ubuntu 24.04 已移除）；
`bzip2 + libbz2-dev` 是 runner 未预装但源码解包需要的。

## 五、files/ 是 rootfs overlay，不是源码树覆盖

OpenWrt 的 `include/image.mk` 用 `prepare_rootfs(...,$(TOPDIR)/files)` 自动把仓库根
`files/` 烤进镜像 rootfs。workflow 用 `mkdir -p openwrt/files && cp -r files/. openwrt/files/`
合并，保证 `openwrt/files` 已存在也不丢文件。

本分支随镜像烤入三份预置：

| 文件 | 作用 |
|---|---|
| `files/etc/uci-defaults/99-rax3000m-custom` | LAN IP、apk 源、时区/NTP、无线启用、dropbear 解绑 |
| `files/etc/uci-defaults/zz-rax3000m-passwall` | PassWall geo 源换 jsdelivr + 每日 4:00 自动更新 |
| `files/etc/sysctl.d/99-rax3000m-tuning.conf` | BBR + cake + tcp_fastopen + MTU probing |

**源码树级改动（如 DTS）不能放 `files/`。** 本分支当前不需要 DTS 覆盖；
若未来要改分区表，必须直接覆盖 `openwrt/target/...` 对应文件，并在 workflow 单独加步骤与防呆
（K2P 分支的做法可借鉴，但布局结论不可照搬）。

## 六、预置脚本经验

- `uci-defaults` 按文件名字典序执行；依赖其他预置先落地的配置要用靠后前缀。
  `zz-rax3000m-passwall` 必须在 PassWall 自带 `luci-app-passwall` 之后，否则
  PassWall 的 `[ ! -s /etc/config/passwall ]` 判否，默认配置骨架不会生成。
- `/etc/init.d/boot` 的 `uci_apply_defaults()` 在**子 shell** 中 source 脚本，
  故脚本 `exit 0` 安全；`uci commit` 由外层统一执行，本仓库预置不显式 commit。
- 无线启用要动两层：`radioX`（射频）与 `default_radioX`（SSID）出厂同为 `disabled=1`；
  只开 radio 会出现“射频开但 SSID 不广播”。脚本遍历所有含 `disabled` 的 wireless 段统一置 0。
- dropbear 取消 `DirectInterface` / `_direct` 绑定，规避“改 LAN IP 与 dropbear 启动时序竞争”
  导致 22 端口不通。
- 预置脚本是 ash 脚本，改动后必做 `sh -n`；CRLF 是常见失败源。

## 七、编译与产物

- 下载：`make download -j8`；编译：`make -j$(nproc)`，失败回退 `make -j1 V=s` 输出详细日志。
- 产物目录：`openwrt/bin/targets/mediatek/filogic/`。
- Actions artifact：`rax3000m-nand`，`retention-days: 90`。
- 本地归档原则：只留可刷镜像 + `manifest` + `sha256sums` + `config.buildinfo`；
  记录 SHA256 与对应 commit / tag。超过 90 天后 Actions 产物会被删除，只能重跑构建。

## 八、变更纪律

改 `.config` 时同步做三件事：更新 workflow 防呆 grep、更新
[package-selection.md](rax3000m-package-selection.md)、本地重跑一次完整构建验证。
不要把节点域名、订阅地址、UUID 或公网 IP 写进构建文件或文档。
