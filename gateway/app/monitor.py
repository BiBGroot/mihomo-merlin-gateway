#!/usr/bin/python3
import concurrent.futures
import json
import os
import re
import sqlite3
import subprocess
import time
import urllib.parse
import urllib.request

ROOT = "/etc/mihomo-gateway"
DB = "/var/lib/mihomo-gateway/monitor.db"
FORCE = "/run/mihomo-monitor-force"
API = "http://127.0.0.1:9090"


def settings():
    return json.load(open(f"{ROOT}/settings.json", encoding="utf-8"))


def api(path, config, method="GET", timeout=12):
    request = urllib.request.Request(API + path, headers={"Authorization": "Bearer " + config["controller_secret"]}, method=method)
    with urllib.request.urlopen(request, timeout=timeout) as response:
        return json.load(response)


def nodes(config):
    result = []
    for item in config.get("servers", []):
        if item.get("enabled", True):
            result.append({"name": item["name"], "source": "手动服务器", "type": item.get("type", ""), "server": item.get("server", "")})
    try:
        configured = {x["name"] for x in config.get("subscriptions", []) if x.get("enabled", True)}
        group_nodes = set(api("/proxies/PROXY", config).get("all", []))
        providers = api("/providers/proxies", config).get("providers", {})
        for source, provider in providers.items():
            if source not in configured:
                continue
            for proxy in provider.get("proxies", []):
                name = proxy.get("name")
                if name and name in group_nodes and not re.match(r"^(剩余流量|距离下次重置|套餐到期)", name):
                    result.append({"name": name, "source": source, "type": proxy.get("type", ""), "server": ""})
    except Exception:
        pass
    unique = {}
    for item in result:
        unique.setdefault(item["name"], item)
    return list(unique.values())


def connect_db():
    os.makedirs(os.path.dirname(DB), mode=0o700, exist_ok=True)
    db = sqlite3.connect(DB, timeout=20)
    db.execute("PRAGMA journal_mode=WAL")
    db.execute("CREATE TABLE IF NOT EXISTS samples (node TEXT, source TEXT, kind TEXT, ts INTEGER, ok INTEGER, delay INTEGER, error TEXT)")
    db.execute("CREATE INDEX IF NOT EXISTS samples_node_ts ON samples(node, ts)")
    db.execute("CREATE TABLE IF NOT EXISTS dns_samples (profile TEXT, domain TEXT, ts INTEGER, ok INTEGER, delay INTEGER, error TEXT)")
    db.execute("CREATE INDEX IF NOT EXISTS dns_samples_profile_ts ON dns_samples(profile, ts)")
    db.execute("DROP TABLE IF EXISTS return_samples")
    return db


def probe_dns(profile, domain):
    started = time.time()
    try:
        result = subprocess.run(
            ["dig", "@127.0.0.1", "-p", "1053", domain, "A", "+tries=1", "+time=5", "+short"],
            capture_output=True, text=True, timeout=7,
        )
        delay = int((time.time() - started) * 1000)
        answer = result.stdout.strip()
        if result.returncode or not answer:
            raise RuntimeError((result.stderr or "无 DNS 响应").strip())
        return profile, domain, 1, delay, ""
    except Exception as exc:
        return profile, domain, 0, int((time.time() - started) * 1000), str(exc)[:300]


def probe(item, config, timeout):
    started = time.time()
    try:
        url = urllib.parse.quote("https://cp.cloudflare.com/generate_204", safe="")
        path = "/proxies/" + urllib.parse.quote(item["name"], safe="") + f"/delay?url={url}&timeout={timeout}"
        delay = int(api(path, config)["delay"])
        return item, 1, delay, ""
    except Exception as exc:
        return item, 0, int((time.time() - started) * 1000), str(exc)[:300]


def provider_results(items, config):
    output = []
    by_source = {}
    for item in items:
        by_source.setdefault(item["source"], []).append(item)
    for source, source_items in by_source.items():
        health_error = ""
        try:
            api("/providers/proxies/" + urllib.parse.quote(source, safe="") + "/healthcheck", config, timeout=30)
        except Exception as exc:
            health_error = str(exc)[:300]
        try:
            provider = api("/providers/proxies", config).get("providers", {}).get(source, {})
            rows = {x.get("name"): x for x in provider.get("proxies", [])}
            for item in source_items:
                proxy = rows.get(item["name"], {})
                history = proxy.get("history") or []
                latest = history[-1] if history else {}
                delay = int(latest.get("delay") or 0)
                alive = proxy.get("alive", delay > 0)
                output.append((item, int(bool(alive and delay)), delay, "" if alive and delay else health_error or "健康检查失败"))
        except Exception as exc:
            output.extend((item, 0, 0, str(exc)[:300]) for item in source_items)
    return output


def main():
    config = settings()
    monitor = config.get("monitor", {})
    force = os.path.exists(FORCE)
    target = ""
    if force:
        target = open(FORCE, encoding="utf-8").read().strip()
        os.unlink(FORCE)
    current = api("/proxies/PROXY", config).get("now", "")
    if current == "MANUAL-AUTO":
        current = api("/proxies/MANUAL-AUTO", config).get("now", current)
    now = int(time.time())
    timeout = max(1000, min(int(monitor.get("timeout_ms", 5000)), 15000))
    db = connect_db()
    db.execute("DELETE FROM dns_samples WHERE profile NOT IN ('cn_direct', 'proxy_default')")
    for profile, domain in (("cn_direct", "qq.com"), ("proxy_default", "github.com")):
        profile, domain, ok, delay, error = probe_dns(profile, domain)
        db.execute("INSERT INTO dns_samples VALUES (?,?,?,?,?,?)", (profile, domain, now, ok, delay, error))
    selected = []
    all_nodes = nodes(config)
    for item in all_nodes:
        interval = int(monitor.get("current_interval", 1800) if item["name"] == current else monitor.get("other_interval", 7200))
        last = db.execute("SELECT max(ts) FROM samples WHERE node=?", (item["name"],)).fetchone()[0] or 0
        if (target and item["name"] == target) or (not target and (force or now - last >= interval)):
            selected.append(item)
    manual = [x for x in selected if x["source"] == "手动服务器"]
    provider = [x for x in selected if x["source"] != "手动服务器"]
    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
        for item, ok, delay, error in pool.map(lambda value: probe(value, config, timeout), manual):
            db.execute("INSERT INTO samples VALUES (?,?,?,?,?,?,?)", (item["name"], item["source"], item["type"], now, ok, delay, error))
    for item, ok, delay, error in provider_results(provider, config):
        db.execute("INSERT INTO samples VALUES (?,?,?,?,?,?,?)", (item["name"], item["source"], item["type"], now, ok, delay, error))
    cutoff = now - max(1, min(int(monitor.get("retention_days", 30)), 365)) * 86400
    db.execute("DELETE FROM samples WHERE ts < ?", (cutoff,))
    db.execute("DELETE FROM dns_samples WHERE ts < ?", (cutoff,))
    db.execute("DELETE FROM samples WHERE node='PROXY' OR node LIKE '剩余流量%' OR node LIKE '距离下次重置%' OR node LIKE '套餐到期%'")
    db.commit()
    db.close()


if __name__ == "__main__":
    main()
