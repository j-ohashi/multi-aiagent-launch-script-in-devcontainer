#!/usr/bin/env bash
set -euo pipefail

echo "=== Setting up firewall ==="

# Reset rules
iptables -F
iptables -X
iptables -Z

# Default policy
iptables -P INPUT DROP
iptables -P OUTPUT DROP
iptables -P FORWARD DROP

# --------------------------------------------------
# Basic allow rules
# --------------------------------------------------

# Loopback
iptables -A INPUT  -i lo -j ACCEPT
iptables -A OUTPUT -o lo -j ACCEPT

# Established / related
iptables -A INPUT  -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
iptables -A OUTPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT

# --------------------------------------------------
# Outbound rules
# --------------------------------------------------

# DNS
iptables -A OUTPUT -p udp --dport 53 -j ACCEPT
iptables -A OUTPUT -p tcp --dport 53 -j ACCEPT

# HTTP / HTTPS
# - apt
# - npm
# - GitHub
# - OpenAI / ChatGPT / auth.openai.com
# - general package / auth flows
iptables -A OUTPUT -p tcp --dport 80  -j ACCEPT
iptables -A OUTPUT -p tcp --dport 443 -j ACCEPT

# SSH (optional: git@github.com などを使う場合)
iptables -A OUTPUT -p tcp --dport 22 -j ACCEPT

# NTP (optional: 時刻同期が必要なら)
iptables -A OUTPUT -p udp --dport 123 -j ACCEPT

# --------------------------------------------------
# Inbound rules
# --------------------------------------------------

# 必要ならローカル開発用ポートをここで開ける
# 例:
# iptables -A INPUT -p tcp --dport 3000 -j ACCEPT
# iptables -A INPUT -p tcp --dport 8000 -j ACCEPT
# iptables -A INPUT -p tcp --dport 8080 -j ACCEPT

# localhost callback を使うツール向けに必要なら有効化
# 今回 Codex は device auth を使う前提なので通常不要
# iptables -A INPUT -p tcp --dport 1455 -j ACCEPT

# --------------------------------------------------
# Logging (optional)
# --------------------------------------------------
# Drop される通信を見たいときだけ有効化
# iptables -A INPUT  -j LOG --log-prefix "iptables-input-drop: "  --log-level 4
# iptables -A OUTPUT -j LOG --log-prefix "iptables-output-drop: " --log-level 4

echo "=== Firewall setup complete ==="
iptables -S