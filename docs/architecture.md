# Architecture

## 数据面

1. Merlin 的 `BYPASS_PBR` 链只标记后台选中的源设备。
2. `ip rule` 把标记流量交给独立路由表，下一跳为 Debian 网关。
3. Debian nftables 根据规则/全局设备集合转入 Mihomo 的 7895/7896 TPROXY 监听器。
4. 私网、组播、链路本地地址在两端都提前返回，不进入代理。
5. 已建立的入站 DNAT 回包在 Merlin 端优先 RETURN，继续使用原始 NAT/conntrack 路径。
6. 被选设备的普通 TCP/UDP 53 查询由 Merlin 的 `BYPASS_DNS` 链 DNAT 至 Debian `1053`；MASQUERADE 保证 DNS 响应返回 Merlin 完成反向 NAT。

## 控制面

- Flask/Gunicorn 管理端只通过本机 Mihomo Controller 管理配置。
- 配置先经过 Mihomo `-t` 校验，再原子替换；失败恢复上一次配置。
- Merlin 使用 Basic Auth 读取设备策略并上报健康状态。
- nmap 使用 ARP discovery，不进行端口扫描。
- 线路和 DNS 质量历史存储在 SQLite；逐设备流量、DNS 包、当前出口分布、加密 DNS 与 UDP 443 由 nftables 和 Controller 实时汇总；审计与 Fail-open 使用 JSONL。

## Fail-open

Merlin 在以下情况删除策略路由，使设备恢复主路由直连：

- 凭据缺失
- 网关健康检查失败
- 策略获取失败
- iptables/ipset 更新失败
- DNS 定向规则更新失败
- 策略路由安装失败

若网关在故障发生时不可达，故障原因保存在路由器状态文件中，连接恢复后补报。
