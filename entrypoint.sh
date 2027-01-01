#!/usr/bin/env bash
set -euo pipefail

PUID="${PUID:-1000}"
PGID="${PGID:-1000}"
T3_HOST="${T3CODE_HOST:-0.0.0.0}"
T3_PORT="${T3CODE_PORT:-3773}"
T3_WORKSPACE="${T3_WORKSPACE:-/workspace}"
T3_HOME="${T3CODE_HOME:-/home/t3/.t3}"

# Timezone
if [ -n "${TZ:-}" ]; then
    ln -snf "/usr/share/zoneinfo/${TZ}" /etc/localtime 2>/dev/null || true
    echo "${TZ}" > /etc/timezone
fi

serve() {
    exec /usr/local/bin/t3 serve --host "${T3_HOST}" --port "${T3_PORT}" "${T3_WORKSPACE}"
}

# Started as a non-root user (docker run --user): run directly.
if [ "$(id -u)" != "0" ]; then
    serve
fi

# Map the t3 user/group to the requested ids so workspace files are owned by
# the host user.
if getent group t3 >/dev/null 2>&1; then
    groupmod -o -g "${PGID}" t3 >/dev/null 2>&1 || true
else
    groupadd -o -g "${PGID}" t3
fi

if getent passwd t3 >/dev/null 2>&1; then
    usermod -o -u "${PUID}" -g "${PGID}" -d /home/t3 t3 >/dev/null 2>&1 || true
else
    useradd -m -o -u "${PUID}" -g "${PGID}" -d /home/t3 -s /bin/bash t3
fi

mkdir -p "${T3_WORKSPACE}" "${T3_HOME}"

# Point Claude Code at the bundled Agent Skills so it shares Pi's skills dir.
# /home/t3 is a runtime volume, so this must be created here (at start), not at
# build time. Idempotent; replaces any existing symlink.
mkdir -p /home/t3/.claude
ln -sfn /opt/agents/skills /home/t3/.claude/skills

# Point Pi at the bundled Agent Skills at /opt/agents/skills (a non-volume path
# baked into the image, so it survives bind mounts). Merge it into Pi's
# `skills` setting on the volume; idempotent and preserves other settings.
PI_SETTINGS="/home/t3/.pi/agent/settings.json"
mkdir -p "$(dirname "${PI_SETTINGS}")"
[ -f "${PI_SETTINGS}" ] || echo '{}' > "${PI_SETTINGS}"
jq --arg s "/opt/agents/skills" \
   '.skills = ([$s] + ((.skills // []) | map(select(. != $s))))' \
   "${PI_SETTINGS}" > "${PI_SETTINGS}.tmp" \
   && mv "${PI_SETTINGS}.tmp" "${PI_SETTINGS}"

# Share the bundled AGENTS.md (agent instructions) and mcp.json (MCP servers)
# across Pi and Claude Code. /home/t3 is a runtime volume, so these are created
# here at start, not at build time. Idempotent; replaces existing symlinks.
ln -sfn /opt/agents/AGENTS.md /home/t3/.pi/agent/AGENTS.md
ln -sfn /opt/agents/AGENTS.md /home/t3/.claude/CLAUDE.md
ln -sfn /opt/agents/mcp.json /home/t3/.pi/agent/mcp.json

chown -R "${PUID}:${PGID}" /home/t3 "${T3_WORKSPACE}" 2>/dev/null || true

export HOME=/home/t3
exec gosu t3 /usr/local/bin/t3 serve --host "${T3_HOST}" --port "${T3_PORT}" "${T3_WORKSPACE}"
