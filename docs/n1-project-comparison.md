# N1 参考项目对比与基座选择（2026-12-11 调研）

> 调研对象：`nantayo/N1-OpenWrt` 与 `huangqian8/Cloud-N1-OpenWrt`。
> 目的：为 `n1-s905d-minimal` 分支选基座、定借鉴边界。结论已落实到 `n1-build-design.md`。

## 一、nantayo/N1-OpenWrt

当前 master 上的 `.github/workflows/armsr_armv8.yml`、`armsr/armv8/diy/diy.sh`、`armsr/armv8/N1/.config`：

| 维度 | 情况 |
|---|---|
| 基座 | ImmortalWrt `openwrt-25.12` 分支（跟踪分支，不钉 commit） |
| 结构 | 仓库内存 `.config` + `files/` overlay；Actions clone → feeds → 配置 → `defconfig` → `make download` → 编译 → 打包 → 上传 |
| 打包 | `ophub/amlogic-s9xxx-openwrt@main`；内核 `6.12.y` 浮标 |
| 第三方包 | `diy.sh` 替换/补丁 dae、PassWall、podman、amlogic、samba，基本不钉 commit |
| 触发 | 手动 + 每月 1/16 日定时 |
| 发布 | 自动 `gh release`，只保留 2 个版本 |

**可借：** `diy.sh` 的包替换组织方式、`files/` overlay 保留、旁路由轻量包集思路。

**不可继承：** 跟分支不钉版、`@main` action、浮标内核、无断言、自动 release 公开分发。

## 二、huangqian8/Cloud-N1-OpenWrt

仓库状态：328 star / 188 fork / GPL-2.0 / 2020 创建 / 2026-12-06 仍 push / 0 open issue；独立仓库非 fork；无 `curl|sh`、base64、后门、挖矿等恶意模式。

| 维度 | 情况 |
|---|---|
| 基座 | `coolsnowwolf/lede` master（Lean，opkg）——与现役 R24.01.26 同生态不同代 |
| 构建链 | armsr/armv8 generic rootfs → `ophub/flippy-openwrt-actions@main` → 内部调 `unifreq/openwrt_packit` 的 `mk_s905d_n1.sh` → s905d.img |
| 内核 | 6.12.y / latest 动态解析；关闭 `AUTO_LATEST` 后可固定 |
| 插件集 | docker / adguardhome / ssr-plus / opentomcat 等全家桶 |
| 发布策略 | 保留 5 个 Release / 5 次成功构建，清理失败的 |

**可借（工程纪律层）：**

- git clone / feeds update 三次重试
- defconfig 后 target + 必需包正向门禁
- erofs-utils 下载 sha256 校验 + 镜像回退
- paths 限定触发 + schedule + 手动
- 依赖冲突显式处理（ksmbd × 内核 6.12 不兼容 → 显式删包，隐性依赖审计实例）

**不可继承（与"保留工程记录"目标相反）：**

- 全链路不钉版：lede master / feeds 不钉 commit / action `@main` / `KERNEL_VERSION=latest`
- Organize 步主动 `rm -rf manifest sha256sums version.buildinfo feeds.buildinfo` → 溯源件被丢弃
- 无体积门禁、无镜像哈希校验
- 插件集与 RAX 极简路线不符

## 三、基座四候选评估

| 候选 | 评估 | 结论 |
|---|---|---|
| **OpenWrt 官方 v25.12.6 `armsr/armv8`** | 与 RAX `main` 同源（tag、apk、manifest、Verify、体积闸可直接迁移）；官方 25.12 armsr 默认内核 6.12，与 flippy 6.12 同代；不引入 fork 漂移面 | ✅ **首选** |
| ImmortalWrt 25.12 钉 tag | 更接近 nantayo，本地化包多，`diy.sh` 可借；但 25.12 起转 apk、仍为 fork，若跟分支即违背可复现 | ⏸ 备选（功能丰富路线时） |
| Lean / coolsnowwolf + flippy 生态 | 与现役 N1 同生态、配置迁移省；但 master/feeds 不钉版、溯源件被删、opkg 旧线 | ❌ 仅借经验细节 |
| 现役 flippy R24.01.26 快照 | 2024-01 二进制，内核 5.15.148-flippy-87+o，无源码坐标 | ❌ 仅作回滚基线/配置对照 |

## 四、基座三元组（最终选择）

```text
rootfs:   openwrt/openwrt  v25.12.6  tag
target:   armsr / armv8 / generic
images:   tar.gz only
kernel:   ophub/kernel flippy 6.12.121（固定，auto_kernel=false）
packer:   ophub/amlogic-s9xxx-openwrt @57230c29（不用 @main）
board:    s905d
role:     旁路由，沿用单 eth0 现状
```

**打包器选 `amlogic-s9xxx-openwrt` 而非 `flippy-openwrt-actions`：** 前者对 OpenWrt 官方 / ImmortalWrt rootfs 支持描述更明确，参数化更清晰（`openwrt_path` / `openwrt_board` / `openwrt_kernel` / `auto_kernel` / `openwrt_files`），更适合"官方 rootfs + flippy 内核"组合；后者更贴近 Lean/flippy 生态，若走备选 ImmortalWrt 或延续 Lean 可再评估。

## 五、借鉴边界（工程纪律对照）

| 来源 | 借鉴项 | 必须加上的本项目纪律 |
|---|---|---|
| nantayo | 第三方包替换组织、`files/` overlay、旁路由轻量包集 | commit 钉版 + 断言 |
| Cloud-N1 | clone/feeds 重试、内核版本解析后固定、依赖冲突显式处理、构建记录保留策略 | 三元组全钉、溯源件全留、镜像 sha256 + 内核版本 + packer commit 写进 kit README、Verify、隐性依赖审计、U 盘先行 runbook |

## 六、两个参考项目与本项目工作流的关系

nantayo 只在"GitHub Actions 云编译骨架"层面更接近（基座同属 OpenWrt 生态、结构相同、旁路由/代理路线），工程纪律层面并不接近。Cloud-N1 版本管理更松，且主动删溯源件。

**结论：不切过去。** 只借局部做法，不替换现有工作流形态。N1 分支继续保留手动触发、钉版、强门禁、artifact-only 口径。nantayo 的每月定时只适合作上游漂移哨兵，对刻意钉版的项目价值低。
