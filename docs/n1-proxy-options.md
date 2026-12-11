# N1 科学上网方案候选（待定，2026-12-11）

> 用户确认第 3 项：继承极简思路，仅引入必要或有明显收益的依赖，具体方案待定。
> 本文记录候选与取舍依据，不做方案定稿；定稿前 Layer 0 镜像不烤任何代理核心与 geo 数据。

## 现役基线（只读调研所得）

| 项 | 现役值 |
|---|---|
| 代理软件 | passwall `4.72-2`，enabled=1 |
| 主节点 | VLESS + Reality + `xtls-rprx-vision` |
| SNI / 地址 | `<节点域名>` / `<节点地址>:443`（脱敏） |
| fingerprint | chrome |
| TLS | `allowInsecure=1`（新体系应恢复校验） |
| UDP | 节点=tcp，走 TCP |
| DNS 链 | dnsmasq → smartdns → passwall conf-dir（chinadns-ng / dns2tcp） |

现役是 lean/opkg 全家桶（passwall + passwall2 + openclash + smartdns + v2ray-server），新体系为官方主线 apk，**配置不可整文件导入**，只能按 `n1-current-state.md` 的清单逐项重建。

## 候选方案

| 方案 | 优点 | 代价 / 风险 | 状态 |
|---|---|---|---|
| **PassWall + xray**（RAX `main` 同款） | 与 RAX 主线经验一致，隐性依赖审计已有记录（`chinadns-ng`/`dns2socks`/`tcping`/`ipt2socks`/`ip-full`/`unzip`）；VLESS+Vision 现役节点参数可直接沿用；xray 单核 ~25MB，App Update 预检可通过 | 包集比 dae 大；app/i18n 需 GH release 钉版；apk 体系下依赖路径需重验 | 默认倾向 |
| **PassWall + sing-box** | 单核多协议 | **RAX 实证死路**：`api.lua` 用裸 `df` 预检，sing-box 87MB > overlay ~80M 上限，全新空机永不通过（UBIFS 压缩实占 42MB 但预检不认）。N1 overlay 更大（现役 960MB），但 apk 体系下仍需实测 | ❌ 不建议照搬 |
| **dae**（nantayo 路线） | eBPF 透明代理，少一层 TCP 重定向；包集精简 | 需内核 eBPF 支持，flippy 内核配置需确认；与现役 Reality+Vision 节点迁移路径未验；无本项目经验积累 | ⏸ 观察 |
| **纯 xray 透明代理**（无 LuCI app） | 最极简，无 app 隐性依赖 | 无 Web 管理面，规则/节点全靠手写配置；旁路由场景恢复困难 | ⏸ 备选 |

## 已确认的硬约束（来自 RAX 经验，跨机型有效）

1. **隐性依赖审计**：页面渠道 App Update 的脚本写死命令时，不在显式依赖清单里的工具会卡死流程（RAX 的 `unzip` 案例）。任何代理方案定稿前必须做一遍同类审计。
2. **时间前提**：`allowInsecure=1` 的存在往往是为了绕过证书校验失败。新体系必须有 chrony + iburst 正确对时后，才能改为校验证书。
3. **DNS 链顺序**：现役 `dnsmasq → smartdns → conf-dir(passwall)` 有明确分流语义，不能简单替换为单一 DNS。
4. **旁路由转发**：`ip_forward=1` + firewall LAN→LAN ACCEPT + DHCP 网关指向 N1 自身，是代理生效的前提，先于代理软件部署。
5. **体积余量**：N1 eMMC 空间充裕（`openwrt_size=384/2048`），但 overlay 已用 71% 的教训说明日志/容器数据需单独管理，不随固件迁移。

## 定稿前需验证

- [ ] 在 Layer 0 镜像上实测 App Update 的 `df` 预检阈值（apk 体系 + 2048MiB overlay）
- [ ] flippy 6.12.121 的 eBPF / nft 相关配置（若选 dae）
- [ ] VLESS+Reality+Vision 节点在 xray 版本下的握手与出口 IP 双对比
- [ ] DNS 链重建后的国内外分流闭环
