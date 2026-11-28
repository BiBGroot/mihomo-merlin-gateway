# Mihomo Merlin Gateway

[English](README.md) | **简体中文**

这是一个由 Debian 旁路由和 Asuswrt-Merlin 主路由组成的轻量、自托管 Mihomo 透明代理网关。Merlin 决定**哪些局域网设备需要转发**；运行在 PVE 虚拟机中的 Debian 与 Mihomo 负责透明代理、规则、订阅、线路选择、监控和 Web 管理。

> [!CAUTION]
> **本项目仅供技术研究、互操作测试和合法的网络管理。严禁违法使用。** 不得使用本项目绕过、逃避或违反互联网访问管制、电信法规、制裁、服务协议或其他适用法律，尤其严禁在互联网受管制的国家或地区非法使用。使用者必须自行取得网络管理授权并遵守所在地法律。维护者不提供代理服务、节点、订阅、凭据或法律意见。

## 项目作用

每台被发现的局域网设备可在 Web 后台选择三种模式：

| 模式 | 行为 |
| --- | --- |
| 直连 | 设备完全由 Merlin 正常转发，流量不会进入 Debian。 |
| 规则代理 | TCP/UDP 进入 Mihomo 规则监听器，由规则集决定 `DIRECT`、`PROXY` 或 `REJECT`。 |
| 全局代理 | TCP/UDP 直接交给当前选中的 `PROXY` 出口组。 |

```text
局域网设备
    |
    v
Asuswrt-Merlin
    | 被选设备：fwmark 0x178，路由表 178
    | 其他设备：正常 WAN 路径
    v
Debian 网关（PVE VM）
    | nftables TPROXY，fwmark 0x1，路由表 100
    v
Mihomo 规则/全局监听器 --> DIRECT / PROXY / REJECT
```

Merlin 仍是 DHCP、Wi-Fi、NAT、防火墙和默认网关。Debian 不会成为整个局域网的默认网关，只接收 Merlin 明确选择的设备流量。

![脱敏后的 Mihomo 网关后台](docs/assets/dashboard-sanitized.png)

_截图来自 PVE 承载的参考部署。节点名、地址、设备身份、流量和状态值均已替换为文档示例。_

## 参考部署规格

以下是已经验证的原始环境，不是强制最低配置：

| 组件 | 参考规格 |
| --- | --- |
| 路由器 | ASUS RT-AX86U Pro，Asuswrt-Merlin 3006.102.6 |
| 虚拟化 | Proxmox VE（PVE），网关作为独立 VM 运行 |
| 网关系统 | Debian 13 PVE 虚拟机 |
| VM 资源 | 2 vCPU、2 GB 内存、16 GB 磁盘 |
| 网络 | 单个桥接 LAN 接口、固定 IPv4 |
| Mihomo | 原生 Linux 二进制，路径 `/usr/local/bin/mihomo` |
| Web 运行时 | Flask + Gunicorn 双 worker |
| 管理传输 | HTTPS、自签证书、HTTP Basic 认证 |

实际性能取决于协议和加密方式、CPU、并发连接数、规则集规模及 WAN 带宽。用于高负载网络前应自行压测。

## Debian 与 Mihomo 侧实现

### 数据面

- Mihomo Controller 仅监听 `127.0.0.1:9090`，使用安装时生成的随机 secret。
- 规则代理 TPROXY 监听 TCP/UDP `7895`。
- 全局代理 TPROXY 监听 TCP/UDP `7896`。
- nftables 表为 `inet mihomo_gateway`，规则代理与全局代理设备使用独立源 IP 集合。
- 每台被代理设备分别统计 TCP/UDP 包数和字节数。
- Debian 使用 mark `0x1`、优先级 `100` 和本地路由表 `100`。
- 私网、回环、链路本地、CGNAT、组播及保留地址在进入 TPROXY 前直接返回。
- sysctl 启用 IPv4 转发和 `route_localnet`，并调整反向路径检查。
- 新 nftables 配置先预检再原子替换；配置无效时保留原活动规则。

### Mihomo 配置

- Rule 模式，启用 TLS、HTTP 与 QUIC sniffing。
- Fake-IP DNS 网段为 `198.18.0.0/16`。
- 路由器场景关闭无意义的进程查找，并启用多 IP TCP 并发建连。
- 规则/全局代理设备的普通 TCP/UDP 53 查询由 Merlin 定向到网关；大陆规则域名使用阿里/腾讯 DoH，默认境外解析经当前代理出口。
- DNS 使用 ARC 缓存；加密 DNS、DoT 和 DoQ 仅观测，不默认阻断。
- 支持手动 Hysteria2 与 VLESS 分享链接，包括 TLS/WebSocket 与 REALITY/Vision 参数。
- 支持多个订阅源，分别设置名称、URL、更新周期和启停状态。
- 支持 `domain`、`ipcidr`、`classical` 规则行为和 `mrs`、`yaml`、`text` 格式。
- 规则动作支持 `DIRECT`、`PROXY`、`REJECT`。
- 保存前执行 `mihomo -t`；失败时恢复上一次 settings 与生成配置。

### 手动 Auto 规则

- 所有已启用的**手动单服务器线路**均可进入 `MANUAL-AUTO`。
- 订阅节点永远不进入 Auto。
- 至少启用两条手动线路时才创建 Auto。
- 检测地址、周期和切换容差均可配置。
- 订阅节点仍可在主 `PROXY` 组中手动选择。

### 管理、发现和监控

Web 后台支持分享链接导入、订阅、远程规则集、按 MAC 保存设备策略、单线路/批量质量检测、当前实际出口、Auto 实际节点、主路由到网关 RTT、活跃连接、最近代理活动、逐设备流量、DNS 数据包与解析质量、当前 DIRECT/PROXY 分布、加密 DNS/UDP 443 观测、配置审计和 Fail-open 历史。

设备清单合并以下来源：

- Merlin 的 `dnsmasq.leases`。
- Merlin 当前客户端列表和 NetworkMap 名称。
- Debian 每五分钟执行一次 `nmap -sn -n -PR` ARP 主机发现；不会扫描端口。

systemd 管理 Mihomo、Web、线路监测、ARP 发现和备份。JSONL 日志每周轮转，保留 8 份压缩历史；journald 限制为 128 MB 和 30 天；本地备份保留最近 7 份。

## Asuswrt-Merlin 侧实现

Merlin 不运行 Mihomo，只负责设备选择、策略路由、设备清单同步、健康上报和 Fail-open。

脚本每分钟执行：

1. 通过 HTTPS 和 Basic Auth 访问 Debian API。
2. 验证完整健康检查。
3. 上传 DHCP 租约、当前客户端列表及 NetworkMap。
4. 下载规则代理和全局代理设备的源 IP。
5. 构建新 ipset 后原子交换。
6. 检查 `BYPASS_PBR` mangle 链及 `BYPASS_DNS` nat 链完整性。
7. 将被选设备的普通 TCP/UDP 53 查询 DNAT 到 Debian `1053`，并使用 MASQUERADE 保证返回流量经过 Merlin conntrack。
8. 给被选设备主动发起的其他 TCP/UDP 标记 `0x178`。
9. 使用默认路由表 `178` 把标记流量送往 Debian。
10. 上报 RTT、活动状态和 Fail-open 状态变化。

以下流量会在标记前返回：

- 属于入站 DNAT/端口映射连接的已建立回包。
- 回环、RFC1918、CGNAT、链路本地、组播与保留目的地址。

第一条规则保证通过 Merlin DDNS 和端口映射提供的 RDP 等服务仍沿原 conntrack/NAT 路径回包。

脚本接入 `services-start`、`firewall-start`，并用 Merlin `cru` 每分钟校准。保存设备策略不会重启路由器。

### Fail-open

发生以下情况时，Merlin 会删除策略路由，使设备恢复普通直连：

- 网关凭据缺失。
- Debian 健康检查失败。
- 无法获取设备策略。
- iptables/ipset 构建失败。
- DNS 定向规则构建失败。
- 策略路由或规则无法激活。

状态写入系统日志和 `/tmp/bypass-pbr.state`。若故障时 Debian 不可达，Merlin 会保留故障状态，在连接恢复后补报。

## 网络规格

| 端点 | 访问范围 | 用途 |
| --- | --- | --- |
| `127.0.0.1:9090` | Debian 回环 | Mihomo Controller |
| `GATEWAY_IP:9091/tcp` | 可信 LAN | HTTPS 管理与路由器 API |
| `0.0.0.0:7895/tcp+udp` | 仅 TPROXY | 规则代理监听器 |
| `0.0.0.0:7896/tcp+udp` | 仅 TPROXY | 全局代理监听器 |
| `GATEWAY_IP:1053/tcp+udp` | 仅 Merlin 路由器 | 被选设备的 Mihomo DNS |

| 位置 | Mark | 优先级 | 路由表 |
| --- | --- | --- | --- |
| Merlin | `0x178` | `90` | 默认 `178`，可配置 |
| Debian | `0x1` | `100` | `100` |

## 环境要求

Debian 侧需要固定 IPv4、同一 LAN 的桥接接口、支持 nftables/TPROXY/策略路由/packet mark 的内核、root 权限，以及位于 `/usr/local/bin/mihomo` 的 Mihomo。Merlin 侧需要启用 JFFS 自定义脚本、SSH 权限，并具备 `iptables`、`ipset`、`ip`、`curl`、`logger`、`cru`。

本仓库不包含 Mihomo 二进制、代理节点、订阅、凭据、SSH 私钥或 TLS 私钥。

## 安装

### 1. 准备 Mihomo

自行安装可信来源且匹配架构的 Mihomo：

```sh
/usr/local/bin/mihomo -v
```

### 2. 安装 Debian 网关

```sh
git clone https://github.com/YOUR_ACCOUNT/mihomo-merlin-gateway.git
cd mihomo-merlin-gateway

sudo env \
  GATEWAY_IP=192.168.50.2 \
  ROUTER_IP=192.168.50.1 \
  LAN_CIDR=192.168.50.0/24 \
  LAN_INTERFACE=eth0 \
  WEB_AUTH_USER=admin \
  WEB_AUTH_PASSWORD='replace-with-a-long-unique-password' \
  ./scripts/install-gateway.sh
```

首次安装时，安装器会创建运行目录、随机 Controller secret、包含网关 IP SAN 的 825 天自签证书、初始 DIRECT-only 配置及相关 systemd 服务。后续重复执行时，只更新应用、脚本、systemd 单元、日志、sysctl 以及站点/Web 环境文件；保留 `settings.json`、生成后的 Mihomo 配置、设备策略、发现记录和现有 TLS 密钥对。因此可以按本文的更新流程安全维护已经投入使用的网关。

打开 `https://GATEWAY_IP:9091/`，核对证书地址后登录。先添加至少一个手动服务器或订阅并保存，再安装 Merlin 脚本。此时尚无设备被接管。

### 3. 安装 Merlin 策略路由

```sh
env \
  GATEWAY_IP=192.168.50.2 \
  WEB_AUTH_USER=admin \
  WEB_AUTH_PASSWORD='same-as-gateway' \
  ROUTE_TABLE=178 \
  LAN_BRIDGE=br0 \
  ./scripts/install-merlin.sh
```

凭据保存在 `/jffs/configs/mihomo-gateway.auth`，权限为 `0600`。严禁把 TCP 9091 映射到互联网。

### 4. 验证

Debian：

```sh
systemctl is-active mihomo mihomo-gateway-web mihomo-monitor.timer mihomo-discovery.timer
nft list table inet mihomo_gateway
ip rule show
ip route show table 100
ss -lntup | grep -E ':7895|:7896|:9091'
```

Merlin：

```sh
cat /tmp/bypass-pbr.state
ipset list BYPASS_PROXY
iptables -t mangle -S BYPASS_PBR
ip rule show
ip route show table 178
```

先选择一台非关键设备测试规则代理和直连，不要第一次就选择所有设备。

## 运维与卸载

备份：

```sh
sudo /usr/local/sbin/mihomo-gateway-backup
cp -a /jffs/scripts/bypass-pbr /jffs/scripts/bypass-pbr.backup
cp -a /jffs/configs/mihomo-gateway.conf /jffs/configs/mihomo-gateway.conf.backup
```

备份包含凭据和完整代理配置，禁止提交到公开仓库。

更新时先拉取代码、执行备份并检查差异，然后重新运行对应安装器。Debian 安装器会保留 Controller secret、设置、生成后的 Mihomo 配置、客户端清单、设备策略和 TLS 密钥对；但会根据本次传入的变量刷新 `site.env` 与 `web.env`，因此必须继续提供当前正确的地址、接口、用户名和密码。Merlin 安装器会刷新其托管脚本、连接参数、凭据和启动钩子，不改动无关路由器配置。

移除 Merlin：

```sh
./scripts/uninstall-merlin.sh
```

随后可移除 Debian 运行文件：

```sh
sudo ./scripts/uninstall-gateway.sh
```

`/etc/mihomo-gateway` 和 `/var/backups/mihomo-gateway` 会保留，便于恢复或手动删除。

## 安全模型

- UI/API 使用 HTTPS 和 Basic Auth。
- 自签证书只能提供加密，不能证明公信身份；应核对指纹或替换成私有 CA 证书。
- Mihomo Controller 不暴露给 LAN。
- 审计会避开已知敏感字段，但备份包含完整运行配置。
- 分享链接和订阅 URL 本身就是凭据，不得提交到 Issue、截图、日志或 Git。
- Web 后台仅用于可信内网，不是互联网公开控制面板。
- 发布 Fork 或提交 Issue 前请阅读 [SECURITY.zh-CN.md](SECURITY.zh-CN.md)。

## 已知限制

- ARP 只能发现同一二层广播域中的在线设备；休眠、Wi-Fi 隔离及其他 VLAN 的设备可能不显示。
- 随机私有 MAC 会被视为新设备。
- 尚未实现 IPv6 透明代理，生成配置使用 `ipv6: false`。
- 默认 DNS 和规则集来自参考部署，必须结合本地网络和法律要求复核。
- 项目不负责 Merlin 固件、Mihomo 二进制或代理服务，也不保证适配所有内核与路由器。
- 订阅兼容性取决于 Mihomo，本项目不是通用订阅转换器。

## 目录

```text
gateway/app/        API、监控、发现、Web UI
gateway/scripts/    nftables 与备份脚本
gateway/systemd/    服务和定时器
gateway/config/     sysctl、logrotate、journald
merlin/             Merlin 策略路由
scripts/            安装、卸载、仓库检查
examples/           无敏感信息的示例
docs/               架构资料
```

## 开发检查

```sh
./scripts/check.sh
```

该检查会编译 Python、检查 Shell 语法，并阻止常见私钥、订阅 token 和分享链接进入仓库。GitHub Actions 会在 push 和 pull request 时执行相同检查。

## 项目来源与致谢

本仓库最初由用户指挥 **ChatGPT/Codex** 完成方案设计、真实环境部署、故障诊断、代码实现、界面设计、文档整理和公开发布；后续也主要通过 ChatGPT/Codex 持续维护。这里明确记录这一项目来源，但不代表 AI 生成的改动天然正确。每次部署仍须由网络管理员结合实际网络、固件、内核、Mihomo 版本及所在地法律进行审核并承担责任。

特别感谢：

- **OpenAI 的 ChatGPT 与 Codex**：承担本仓库的架构设计、实现、排障、Web UI、文档和持续维护工作流。
- **Mihomo / MetaCubeX**：提供透明代理核心、Controller API、Provider 模型及规则格式。
- **Asuswrt-Merlin**：提供路由器平台、JFFS 钩子、防火墙环境和策略路由基础。
- **Debian**、**systemd**、**nftables**、**iptables**、**iproute2**、**dnsmasq**、**nmap**、**Flask** 与 **Gunicorn**：构成系统和控制面的基础组件。
- **Proxmox VE**：承载参考部署中的 Debian 网关虚拟机。
- **Geist** 与 **Reicon**：用于中英文管理界面。
- **Chrome DevTools**、**Modern Web Guidance** 以及所使用的界面设计指导：用于验证和改进管理体验。

以上致谢仅说明所使用的工具与开源组件，不表示相关项目或厂商对本仓库提供背书、关联或担保。

## 免责声明

本软件不提供任何保证。透明拦截和策略路由配置错误可能导致断网或信息泄露。请先使用非关键设备测试，保留路由器和网关的控制台访问，并维护可恢复备份。只能在获得网络管理授权且流量处理方式合法的情况下使用。

## 许可证

MIT，参见 [LICENSE](LICENSE)。
