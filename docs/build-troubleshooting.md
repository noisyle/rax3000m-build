# 构建失败排查最佳实践（对照同版本同布局项目）

> 适用范围：本仓库 `main` 分支的 OpenWrt **v25.12.6** / `mediatek/filogic` /
> `cmcc_rax3000m` / apk + firewall4 基座。2026-12-08 立档，起因是 run#14 / run#15
> 连续两次在配置门禁失败，最终靠对照 mzwrt 的同版本脚本定位。

## 0. 第一条纪律：先确认对照项目可比

只有**同版本 + 同 target/设备 + 同类包管理/路由栈**的项目，其结论才能直接搬过来：

| 维度 | 本仓库基线 | 可比项目 | 不可直接套用的项目 |
|---|---|---|---|
| OpenWrt 版本 | v25.12.6 | mzwrt-25-12（25.12 线） | mzwrt-openwrt/24.10（opkg 基座，结论会误导） |
| target / 设备 | mediatek/filogic / cmcc_rax3000m | mzwrt-25-12 的 `rax3000m-openwrt.yml` | N1/armsr、K2P/ramips 等异 target |
| 包管理 | apk | mzwrt-25-12 | 24.10 线用 opkg |
| 引导链 | fip-fit（现役）/ 官方链备件 | mzwrt Flash-NAND 同形态 | uboot.yml 自构建 bl-mt798x 线另论 |

同一项目里也要看清时间点：mzwrt 的 25.12 线与 24.10 线并存，克隆时确认分支/文件名。

## 1. 参考项目与获取方式

本机已配置 GitHub SSH 证书，直接用 SSH 克隆（比匿名 HTTPS 稳、不受限流影响）：

```bash
git clone --depth 1 git@github.com:mzwrt/mzwrt-25-12.git /tmp/mzwrt-25-12
git clone --depth 1 git@github.com:mzwrt/config.git      /tmp/mzwrt-config
```

| 资料 | 位置 | 用途 |
|---|---|---|
| 25.12 构建脚本 | `mzwrt-25-12/.github/workflows/rax3000m-openwrt.yml` | defconfig 钉线、feeds、体积门禁、产物收集的对照基准 |
| 配置基线 | `mzwrt-config/`（仓库根 `.config`） | 包选择对照（注意它用 OpenClash，本仓库当前不编代理） |
| 刷机四步 | `mzwrt-25-12/Flash-NAND/` | recovery / sysupgrade 两段式纪律 |

**关键行号（2026-12-08 核对）**：`rax3000m-openwrt.yml` 第 123-162 行是
`Configuration Customization`（配置钉线），第 164 行起是下载与编译。

## 2. 失败定位四步法

1. **先读 GitHub 注解，不要猜**。注解写明失败 step 和自定义错误文案；文案是本仓库
   workflow 写的，能直接反查到具体 `grep` 断言。日志正文在 Actions 页面动态加载，
   未认证 WebFetch 拿不到；本机 Windows 凭据管理器里已有 GitHub HTTPS 令牌，可用它
   调 API 直接下载纯文本日志（比网页可靠）：

   ```bash
   cred=$(printf 'protocol=https\nhost=github.com\n\n' | git credential fill 2>/dev/null)
   tok=$(printf '%s\n' "$cred" | sed -n 's/^password=//p' | head -1)
   # 查 runs / jobs：
   #   GET /repos/noisyle/rax3000m-build/actions/workflows/build.yml/runs?per_page=5
   #   GET /repos/noisyle/rax3000m-build/actions/runs/<run_id>/jobs
   # 下日志（响应是带 BOM 的纯文本，不是 zip）：
   #   GET /repos/noisyle/rax3000m-build/actions/jobs/<job_id>/logs
   ```

   下载到 `C:/Users/user/AppData/Local/Temp/` 下的 Windows 路径再用 `grep -n` 检索；
   Git Bash 的 `/tmp` 与 Windows Python 的 `/tmp` 不是同一目录，别混用。
2. **确定失败阶段**：配置门禁（分钟级）／下载／编译／产物收集。配置门禁失败时不要
   去动包清单或 Makefile，它和编译错误是两回事。
3. **克隆同版本参考，逐行对照功能等价段**（忽略命名、路径、仓库布局差异）。只对比
   "做了什么"，不对比"怎么写"：mzwrt 用 `/mnt` 大盘和独立 config 仓库，本仓库不用，
   但钉线顺序必须一致。
4. **一次只改一个变量**，改完先用静态检查（`grep`/`bash -n`/YAML 解析）确认门禁文案
   与判据自洽，再提交触发 CI。失败结论与 run 编号写回本文档。

## 3. 案例 A：OPENSSL_ENGINE 二次钉线（run#14 / run#15 / run#16）

**现象**：run#14（12-07，4m25s）在 Defconfig 步红；run#15（12-08，3m7s）与
run#16（12-08，约 4 分钟）在 Verify target device 步红，注解为
`OPENSSL_ENGINE 未锁定关闭`。均无产物。

**根因（可实证）**：v25.12.6 `package/libs/openssl/Config.in`：

```
config OPENSSL_ENGINE
	bool "Enable engine support"
	select OPENSSL_WITH_DEPRECATED
	default y
```

`default y` 意味着每一次 `make defconfig` 只要 `.config` 没有显式 n，就把它设回 `y`。
所以 `.config` 里写 `# CONFIG_OPENSSL_ENGINE is not set` 只是**意图锚点**，不是持久状态。
注解里"有 select 在强制它"的说法不准确——`default y` 本身就足够，不需要额外 select。

**错误写法（run#15，`119c9a8`）**：

```
make defconfig → sed 钉回 not set → make defconfig → 复验
                                    ↑ 最后一次写 .config 的是 defconfig，必然回填
```

**正确写法（mzwrt 第 128-156 行，本仓库 2026-12-08 采纳）**：

```
make defconfig → sed 钉回 → make defconfig → 【再 sed 钉回】 → 复验
                                             ↑ 最后一次写 .config 的必须是 sed
```

**run#16 暴露的第二种失败形态**：三项 `OK pin` 全部打印，Verify 却仍红。
原始日志证明两次 defconfig 与两次 sed 都执行了，唯一解释是二次 defconfig 后
`CONFIG_OPENSSL_ENGINE` **整行消失**——既不是 `=y/=m`，也不是注释行。此时 sed
匹配不到任何内容，否定式复验 `grep '^SYM=y\|=m'` 为假即"通过"，一直拖到 Verify
的肯定式 grep 才暴露。所以"补第二次 sed"只覆盖 `=y` 回填，覆盖不了行消失。

最终复刻片段（已落地 `build.yml` 的 Defconfig 步）：

```bash
set -euo pipefail
blacklist=(
  CONFIG_OPENSSL_ENGINE
  CONFIG_PACKAGE_kmod-cryptodev
  CONFIG_PACKAGE_kmod-crypto-user
)
make defconfig
for sym in "${blacklist[@]}"; do
  sed -i "/^${sym}=/d; /^# ${sym} is not set$/d" .config
  echo "# ${sym} is not set" >> .config
done
make defconfig
for sym in "${blacklist[@]}"; do
  sed -i "/^${sym}=/d; /^# ${sym} is not set$/d" .config
  echo "# ${sym} is not set" >> .config
  # 肯定式断言，与 Verify 同判据；否定式会把「行消失」误判为成功
  if ! grep -q "^# ${sym} is not set$" .config; then
    echo "::error::${sym} 钉线失败：最终形态不是注释行"
    grep -E "^${sym}=|^# ${sym} is not set" .config || true
    exit 1
  fi
  [ "$(grep -c "^# ${sym} is not set$" .config)" -eq 1 ] \
    || { echo "::error::${sym} 出现重复注释行"; exit 1; }
  echo "OK pin: ${sym}"
done
```

要点：

- **最后一次写 `.config` 的必须是钉线循环，之后不能再跑 defconfig**——这是整套机制的核心。
- **每轮都「删除该符号所有形态 + 唯一写入注释行」**：`sed s/^SYM=/# .../` 只能处理
  `=y/=m`，Kconfig 直接删掉符号行（run#16 实证）或留下重复行时都会静默失效；
  删除式写法一次性覆盖回填 / 行消失 / 重复三种形态。
- **两道门禁必须用同一肯定式判据** `^# SYM is not set$`。否定式只排除 `=y/=m`，
  无法区分"钉成注释行"与"符号行不存在"，这正是 run#16 拖到 Verify 才红的原因。
- `kmod-cryptodev` / `kmod-crypto-user` 一并黑名单（mzwrt 同款），从内核模块源头绕开
  MTK `/dev/crypto` 路径；只关 engine 框架而留这两个模块，属于半套防御。
- 兼容垫 `OPENSSL_WITH_DEPRECATED=y` 要保留：关闭 engine 后与官方源里 engine-enabled
  编译的包混用才不出运行期问题（mzwrt 也校验这一项）。
- `OPENSSL_WITH_TLS_COMPRESSION` 是**不存在的符号**；真名 `OPENSSL_WITH_COMPRESSION`
  默认 n，无需写行（`119c9a8` 已勘误）。

**是否因 PassWall 引起？否。** SSH 克隆两个 passwall feed 全文检索，没有任何 Makefile
出现 `select OPENSSL_ENGINE`；mzwrt 不用 PassWall 也要写二次 sed，说明这是 25.12
的普遍行为，与代理包选择无关。

## 4. 案例 B：feed 钉版漂移（run#9 / run#10，历史参考）

2026-12-03 run#9：`passwall_packages` 未钉死，上游把 `v2ray-plugin` 升到 5.57.0
（要求 Go ≥1.26.11），而 v25.12.6 基座 host Go 仅 1.26.9 → 编译失败。run#10 把钉版
写成 `;commit=<sha>`，被 `scripts/feeds` 当分支名解析 → feeds update 全挂。

**语法铁律**：`;` 后接**分支名**，`^` 后接**commit 完整 SHA**（detached HEAD）。钉版必须：

```
src-git <feed> <url>^<完整sha>
```

2026-12-08 起基础镜像不再追加 PassWall feed，此案例作为通用经验保留：今后引入任何
第三方 feed，都要钉到已验证 commit，并把该 commit 与构建 run 号一起记录。

## 5. 当前构建的门禁清单（改 `.config` 前后对照）

| 判据 | 理由 |
|---|---|
| `CONFIG_TARGET_DEVICE_mediatek_filogic_DEVICE_cmcc_rax3000m=y` | 防回退默认机型 `openwrt_one`（需 `TARGET_MULTI_PROFILE=y`） |
| `CONFIG_PACKAGE_luci=y` | 瘦镜像必须有 web 界面 |
| `CONFIG_PACKAGE_dnsmasq-full=y` | nftset 支持，避免运行时包替换中断 DNS |
| `CONFIG_USE_APK=y` | 换源脚本依赖 `/etc/apk/repositories.d/distfeeds.list` |
| `CONFIG_PACKAGE_kmod-tcp-bbr=y` | 裸内核符号会被 defconfig 丢弃，必须 kmod 包 |
| `CONFIG_PACKAGE_ip-tiny=y` 且 `ip-full` 非 y | K2P run#8 精简经验移植 |
| `CONFIG_PACKAGE_ddns-scripts=y` / `miniupnpd-nftables=y` | 主路由身份烤入项 |
| `CONFIG_TARGET_ROOTFS_INITRAMFS=y` | recovery 件产出前提（mediatek 默认 y，漂移则提前暴露） |
| `CONFIG_PACKAGE_kmod-nft-offload=y` | MT7981 PPE 硬件 NAT 的 flowtable 支撑 |
| `# CONFIG_OPENSSL_ENGINE is not set` / `CONFIG_OPENSSL_WITH_DEPRECATED=y` | MTK /dev/crypto 规避 + 兼容垫——**仅当 libopenssl 入选时校验**（当前基础镜像 SKIP） |

另有体积门禁：sysupgrade >28MB 警告、>29MB 失败；recovery >24MB 警告、>30MB 失败。
依据是 fip-fit 大卷挂死实证域（22.56/28.25MiB 安全，48/65MB 挂死）。

## 6. 2026-12-08 变更记录（基础镜像优先）

- 撤出 PassWall 全部构建链路：两个第三方 feed、`=m` 包集、`passwall-apk` artifact、
  对应 Verify 门禁；目的为先跑通基础镜像编译、缩短构建耗时。
- 保留 dnsmasq-full 与 kmod-nft-tproxy/socket/nat/tun 作为运行时装代理的底座；
  `files/` 里的 geo 源预置脚本保留但自适应（未装 PassWall 时跳过）。
- 采纳 mzwrt 的 `defconfig → sed → defconfig → 再 sed` 钉线，修复 run#15。
- run#16 实证「符号行整行消失」是第二种失败形态：钉线循环改为「删除该符号所有
  既有行 + 唯一写入注释行」，两道门禁统一肯定式判据并加唯一性断言，修复 run#16
  （详见第 3 节）。
- 恢复代理能力时，按 `rax3000m-proxy-integration.md` + git 历史 `119c9a8` 回补，
  并按本文档第 4 节钉死 feed。

## 3.1 案例 A2：条件块符号——撤 PassWall 后的 vacuous 门禁（run#16 / run#17）

run#16 修好"符号行整行消失"后，`OPENSSL_ENGINE` 门禁通过，但 run#17 又红在
下一项 `CONFIG_OPENSSL_WITH_DEPRECATED=y` 丢失。这次不是钉线问题，而是
**整个门禁失去了作用对象**：

**上游 Config.in 的结构（v25.12.6 实证）**：

```
第 1 行:  if PACKAGE_libopenssl
第 50 行: config OPENSSL_WITH_DEPRECATED  (default y)
第 247 行: config OPENSSL_ENGINE  (default y, select OPENSSL_WITH_DEPRECATED)
第 310 行: endif
```

两个符号都包在 `if PACKAGE_libopenssl` 里。撤出 PassWall 后基础镜像**没有
libopenssl**，于是两个符号根本不进 `.config`——这正是 run#16 "ENGINE 整行
消失"的真正原因：不是 Kconfig 随机丢行，是条件块没生效。run#17 里我加的
echo 兜底把 ENGINE 注释行强制写进去了（门禁通过），但 `WITH_DEPRECATED`
没兜底，符号不存在 → 门禁红。

**教训**：MTK `/dev/crypto` 规避以 openssl 存在为前提。没有 openssl 时这套
门禁 vacuously true，不该无条件校验。修法是**条件化门禁**而非继续钉不存在的
符号：

```bash
if grep -qE '^CONFIG_PACKAGE_libopenssl=(y|m)$' .config; then
  # 有 openssl：校验 ENGINE 关闭 + WITH_DEPRECATED 兼容垫
else
  echo 'SKIP: 无 libopenssl——OPENSSL_* 不在 Config.in 生效范围，规避无对象'
fi
```

恢复代理拉入 openssl 后门禁自动启用，无需再改脚本。这也说明排查时要先看
**符号所在的条件块是否生效**（`grep -n '^if ' Config.in`），再谈钉线。

**待观察噪音**：run#14/#15/#16 的 Defconfig 步都有
`recursive dependency detected`：`luci-app-weechat ↔ weechat-full ↔ weechat-minimal`
循环依赖，来自官方 `packages` feed；mzwrt 同版本脚本无此报错。它可能是 Kconfig
跳过部分符号的诱因，也可能只是无害警告——目前未证实为直接原因，但每次失败日志
都应统计该行出现次数。

> 历史文档（`rax3000m-build-notes.md`、`rax3000m-package-selection.md`、
> `rax3000m-proxy-integration.md`、`run11-flash-findings-20261205.md` 等）记录的是
> 各时间点的构建形态，可能仍描述 PassWall `=m` 路线；以 `build.yml` 与 `.config`
> 现状为准，本文记录当前基线。
