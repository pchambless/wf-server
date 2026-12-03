#!/bin/bash
# infra-probe-report: the read-only inventory probe for the TMG droplet (159.223.104.19, staging-tmg-wf).
#
# Installed on TMG as /usr/local/sbin/infra-probe-report (root:root 0755). It is the FORCED COMMAND of the
# infra-probe key in /root/.ssh/authorized_keys there, so the dev droplet's infra-probe workflow can run
# this and nothing else: whatever command the client sends is ignored. The key line is:
#   restrict,from="142.93.204.168",command="/usr/local/sbin/infra-probe-report" ssh-ed25519 ... infra-probe@wf-v2-dev
# (restrict = no pty, no port/agent/X11 forwarding.) The private key lives only in dev n8n's credential
# "SSH infra-probe (TMG)"; dev keeps a copy at /root/.ssh/infra_probe_tmg for manual tests.
#
# Output lines match the dev/prod probe in the infra-probe workflow (TAG|value), parsed by its
# Build Upsert SQL node. Differences from dev/prod: Postgres here has no n8n-first layout, so it
# connects to the postgres database.
# NODE is the host's /usr/bin/node. TMG's live n8n runs in Docker with its own Node; the host Node
# only serves an old, unused npm n8n at /usr/local/bin/n8n.
echo "OS|$(lsb_release -ds 2>/dev/null)"
echo "PG|$(sudo -u postgres psql -d postgres -tAc 'show server_version' 2>/dev/null | awk '{print $1}')"
sudo -u postgres psql -d postgres -tAc "select 'DB|'||datname from pg_database where not datistemplate and datname<>'postgres'" 2>/dev/null
echo "N8N|$(docker exec n8n n8n --version 2>/dev/null)"
echo "NODE|$(node -v 2>/dev/null)"
echo "CADDY|$(caddy version 2>/dev/null | awk '{print $1}')"
awk '/^[a-zA-Z].*\{/{h=$1} /reverse_proxy/{print "ROUTE|"h"|"$2}' /etc/caddy/Caddyfile 2>/dev/null
exit 0
