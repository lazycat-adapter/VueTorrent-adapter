#!/usr/bin/with-contenv bash
set -euo pipefail

CONF_DIR="/config/qBittorrent"
CONF_FILE="${CONF_DIR}/qBittorrent.conf"
LEGACY_CONF="/config/qBittorrent.conf"
LEGACY_CONF_MARK="${CONF_DIR}/.migrated-legacy-conf"
LEGACY_DATA_DIR="/legacy-data"
LEGACY_DATA_MARK="${CONF_DIR}/.migrated-legacy-data"

mkdir -p "${CONF_DIR}"

# Migrate legacy 4.6.0-lzc1-1 config (mounted directly at /lzcapp/var/config) before INI patching.
# s6 init-qbittorrent-config runs earlier and copies /defaults/qBittorrent.conf when missing, so
# we must overwrite it once with the legacy config to preserve WebUI\Username & Password_PBKDF2.
# Move /config/qBittorrent.conf aside afterwards so Qt QSettings never falls back to it.
if [ -f "${LEGACY_CONF}" ]; then
  if [ ! -f "${LEGACY_CONF_MARK}" ]; then
    cp -fp "${LEGACY_CONF}" "${CONF_FILE}"
    for legacy_file in categories.json watched_folders.json qBittorrent-data.conf; do
      if [ -f "/config/${legacy_file}" ] && [ ! -f "${CONF_DIR}/${legacy_file}" ]; then
        cp -an "/config/${legacy_file}" "${CONF_DIR}/${legacy_file}" 2>/dev/null || true
      fi
    done
    touch "${LEGACY_CONF_MARK}"
  fi
  mv -f "${LEGACY_CONF}" "${LEGACY_CONF}.legacy.bak"
elif [ ! -f "${CONF_FILE}" ] && [ -f /defaults/qBittorrent.conf ]; then
  cp /defaults/qBittorrent.conf "${CONF_FILE}"
fi

# Migrate legacy 4.6.0-lzc1-1 torrent/state data (/lzcapp/var/data -> /config/qBittorrent).
if [ -d "${LEGACY_DATA_DIR}" ] && [ ! -f "${LEGACY_DATA_MARK}" ]; then
  if [ -n "$(find "${LEGACY_DATA_DIR}" -mindepth 1 -maxdepth 1 2>/dev/null)" ]; then
    cp -rn "${LEGACY_DATA_DIR}/." "${CONF_DIR}/" 2>/dev/null || true
  fi
  touch "${LEGACY_DATA_MARK}"
fi

mkdir -p /downloads/incomplete 2>/dev/null || true

/usr/bin/python3 - "${CONF_FILE}" <<'PY'
import os
import sys

conf_path = sys.argv[1]
if os.path.exists(conf_path):
    with open(conf_path, "r", encoding="utf-8", errors="surrogateescape") as f:
        lines = f.read().splitlines()
else:
    lines = []

# Parse INI lines preserving sections, comments, and exact @Variant escapes.
sections = []
current_name = None
current_lines = []
for line in lines:
    stripped = line.strip()
    if stripped.startswith("[") and stripped.endswith("]") and "=" not in stripped:
        sections.append([current_name, current_lines])
        current_name = stripped[1:-1]
        current_lines = []
    else:
        current_lines.append(line)
sections.append([current_name, current_lines])

section_names = {name for name, _ in sections if name is not None}

def upsert(sec_name: str, kv: dict):
    target = None
    for sec in sections:
        if sec[0] == sec_name:
            target = sec
            break
    if target is None:
        target = [sec_name, []]
        sections.append(target)
    seen = set()
    new_lines = []
    for line in target[1]:
        if "=" in line and not line.strip().startswith("#") and not line.strip().startswith(";"):
            k = line.split("=", 1)[0].strip()
            if k in kv:
                if k not in seen:
                    new_lines.append(f"{k}={kv[k]}")
                    seen.add(k)
                continue
        new_lines.append(line)
    for k, v in kv.items():
        if k not in seen:
            new_lines.append(f"{k}={v}")
    target[1] = new_lines

def get_val(sec_name: str, key: str) -> str:
    for name, sec_lines in sections:
        if name == sec_name:
            for line in sec_lines:
                if "=" in line and not line.strip().startswith("#") and not line.strip().startswith(";"):
                    k, v = line.split("=", 1)
                    if k.strip() == key:
                        return v.strip()
    return ""

proxy_whitelist = "127.0.0.0/8, 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, 100.64.0.0/10, ::1/128, fc00::/7, fe80::/10"
webui_port = os.environ.get("WEBUI_PORT", "8080").strip() or "8080"

if "WebUI" in section_names:
    webui_updates = {
        "Address": "*",
        "AlternativeUIEnabled": "true",
        "AuthSubnetWhitelist": proxy_whitelist,
        "AuthSubnetWhitelistEnabled": "true",
        "HostHeaderValidation": "false",
        "LocalHostAuth": "false",
        "Port": webui_port,
        "RootFolder": "/vuetorrent",
        "ServerDomains": "*",
    }
    upsert("WebUI", webui_updates)

    if "BitTorrent" in section_names:
        bt_updates = {}
        cur_save = get_val("BitTorrent", "Session\\DefaultSavePath")
        cur_temp = get_val("BitTorrent", "Session\\TempPath")
        if not cur_save.startswith("/downloads"):
            bt_updates["Session\\DefaultSavePath"] = "/downloads/"
        if not cur_temp.startswith("/downloads"):
            bt_updates["Session\\TempPath"] = "/downloads/incomplete/"
        if bt_updates:
            upsert("BitTorrent", bt_updates)
else:
    pref_updates = {
        "WebUI\\Address": "*",
        "WebUI\\AlternativeUIEnabled": "true",
        "WebUI\\AuthSubnetWhitelist": proxy_whitelist,
        "WebUI\\AuthSubnetWhitelistEnabled": "true",
        "WebUI\\HostHeaderValidation": "false",
        "WebUI\\LocalHostAuth": "false",
        "WebUI\\Port": webui_port,
        "WebUI\\RootFolder": "/vuetorrent",
        "WebUI\\ServerDomains": "*",
    }
    cur_save = get_val("Preferences", "Downloads\\SavePath")
    cur_temp = get_val("Preferences", "Downloads\\TempPath")
    if not cur_save.startswith("/downloads"):
        pref_updates["Downloads\\SavePath"] = "/downloads/"
    if not cur_temp.startswith("/downloads"):
        pref_updates["Downloads\\TempPath"] = "/downloads/incomplete/"
    upsert("Preferences", pref_updates)

out_lines = []
for idx, (name, sec_lines) in enumerate(sections):
    if name is not None:
        if out_lines and out_lines[-1] != "":
            out_lines.append("")
        out_lines.append(f"[{name}]")
    out_lines.extend(sec_lines)

tmp_path = conf_path + ".tmp"
with open(tmp_path, "w", encoding="utf-8", errors="surrogateescape") as f:
    f.write("\n".join(out_lines).rstrip("\n") + "\n")
os.replace(tmp_path, conf_path)
PY
