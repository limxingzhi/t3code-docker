# syntax=docker/dockerfile:1

# T3 Code headless server + the OpenCode and Pi coding agents, in one image.
#
# Build:  docker build -t t3code .
#
# The image bakes three things onto a Debian base:
#   - the T3 Code server (`t3` CLI, self-contained binary from the official
#     installer, pinned to a release)
#   - OpenCode (`@opencode/cli` on npm, platform binary fetched by its
#     postinstall)
#   - Pi (`@earendil-works/pi-coding-agent` on npm)
#
# Agents are looked up by name on PATH, which is how T3 Code discovers them.

ARG NODE_IMAGE=node:26-bookworm
FROM ${NODE_IMAGE}

ARG T3_VERSION=0.1.18
ARG OPENCODE_VERSION=2.7.0
ARG PI_VERSION=1.12.0
ARG CLAUDE_VERSION=2.1.358
ARG BUN_VERSION=1.5.0
ARG LAZYGIT_VERSION=0.69.0

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    TZ=UTC

# Base tooling plus the shell/CLI utilities the agents expect.
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    wget \
    git \
    gosu \
    tini \
    tar \
    xz-utils \
    procps \
    tzdata \
    zsh \
    tmux \
    unzip \
    ripgrep \
    jq \
    fzf \
    fd-find \
    build-essential \
    cron \
    vim \
    && ln -sf "$(command -v fdfind)" /usr/local/bin/fd \
    && rm -rf /var/lib/apt/lists/*

# Browser runtime libraries + fonts for T3 Code's preview browser. The
# bundled chrome-headless-shell under /home/t3/.t3/tools/ links against these
# (NSS, NSPR, GTK/ATK, GBM, ALSA, X11, etc.). The list mirrors
# chrome-headless-shell's `deb.deps`. apt's dpkg triggers run `ldconfig`, so
# /etc/ld.so.cache is correct on every fresh build, which also avoids the
# false "missing libraries" report from a stale ldconfig cache. Note:
# libnssutil3.so ships inside `libnss3` on bookworm, so it is not listed.
RUN apt-get update && apt-get install -y --no-install-recommends \
    fonts-liberation \
    libasound2 \
    libatk-bridge2.0-0 \
    libatk1.0-0 \
    libatspi2.0-0 \
    libcairo2 \
    libcups2 \
    libdbus-1-3 \
    libexpat1 \
    libgbm1 \
    libglib2.0-0 \
    libgtk-3-0 \
    libnspr4 \
    libnss3 \
    libpango-1.0-0 \
    libudev1 \
    libvulkan1 \
    libx11-6 \
    libxcb1 \
    libxcomposite1 \
    libxdamage1 \
    libxext6 \
    libxfixes3 \
    libxkbcommon0 \
    libxrandr2 \
    xdg-utils \
    && rm -rf /var/lib/apt/lists/*

# T3 Code server. The installer pins via T3CODE_VERSION and installs a launcher
# at /usr/local/bin/t3 that execs the self-contained runtime under /opt/t3.
# The installer stages the unpacked version in a `mktemp -d` dir (mode 0700,
# root-owned), so the runtime dir is unreadable to the non-root `t3` user the
# entrypoint drops to. Open /opt/t3 up so that user can traverse and exec it.
RUN curl -fsSL https://t3.codes/install.sh \
        | T3CODE_HOME=/opt/t3 T3CODE_INSTALL_BIN_DIR=/usr/local/bin \
          T3CODE_VERSION="${T3_VERSION}" sh \
    && /usr/local/bin/t3 --version \
    && chmod -R a+rX /opt/t3

# OpenCode. Its postinstall sets up the matching platform binary, so allow it
# to run (npm 11 blocks install scripts unless allowed).
RUN npm install -g --no-audit --no-fund --allow-scripts="@opencode/cli" \
        "@opencode/cli@${OPENCODE_VERSION}" \
    && opencode --version

# Pi. No lifecycle scripts are required for a normal install.
RUN npm install -g --ignore-scripts --no-audit --no-fund \
        "@earendil-works/pi-coding-agent@${PI_VERSION}" \
    && pi --version

# Claude Code. Its postinstall fetches the matching platform binary, so allow
# it to run (npm 11 blocks install scripts unless allowed).
RUN npm install -g --no-audit --no-fund --allow-scripts="@anthropic-ai/claude-code" \
        "@anthropic-ai/claude-code@${CLAUDE_VERSION}" \
    && claude --version

# Bun. The official installer drops a self-contained binary into BUN_INSTALL;
# symlink it onto PATH so agents and scripts can find `bun`.
ENV BUN_INSTALL=/opt/bun
RUN curl -fsSL https://bun.sh/install | bash -s "bun-v${BUN_VERSION}" \
    && ln -s "${BUN_INSTALL}/bin/bun" /usr/local/bin/bun \
    && bun --version

# Lazygit. Fetch the matching platform binary from GitHub releases.
RUN set -eux; \
    case "$(uname -m)" in \
      x86_64) arch=x86_64 ;; \
      aarch64|arm64) arch=arm64 ;; \
      *) echo "unsupported arch" >&2; exit 1 ;; \
    esac; \
    curl -fsSL "https://github.com/jesseduffield/lazygit/releases/download/v${LAZYGIT_VERSION}/lazygit_${LAZYGIT_VERSION}_Linux_${arch}.tar.gz" \
      | tar -xz -C /usr/local/bin lazygit \
    && lazygit --version

# Unprivileged user; remapped to PUID/PGID by the entrypoint at start.
# node:26-bookworm already ships a `node` user/group at uid/gid 1000, so
# reclaim those ids for `t3`. The entrypoint refuses PUID/PGID=0, so the
# server (and every agent it spawns, including Claude Code) always runs as a
# non-root uid/gid.
RUN userdel -r node 2>/dev/null || true \
    && groupdel node 2>/dev/null || true \
    && groupadd -g 1000 t3 \
    && useradd -m -u 1000 -g 1000 -d /home/t3 -s /bin/bash t3

# T3 Code state lives on the home volume; /workspace holds the projects.
ENV T3CODE_HOME=/home/t3/.t3 \
    T3CODE_HOST=0.0.0.0 \
    T3CODE_PORT=3773 \
    T3_WORKSPACE=/workspace

RUN mkdir -p /workspace "${T3CODE_HOME}" \
    && chown -R t3:t3 /workspace /home/t3

# Agent Skills, baked at /opt/agents/skills — a non-volume path so they are
# present regardless of how /home/t3 is mounted (named volume or bind mount).
# The entrypoint points Pi at this directory via its `skills` setting at start.
COPY skills/ /opt/agents/skills/

# Shared agent instructions (AGENTS.md) and MCP server config (mcp.json), baked
# alongside the skills at /opt/agents so they survive a bind-mounted /home/t3.
# The entrypoint symlinks these into Pi's and Claude Code's home dirs at start.
COPY AGENTS.md mcp.json /opt/agents/
RUN chown -R t3:t3 /opt/agents

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

VOLUME ["/home/t3", "/workspace"]
WORKDIR /workspace
EXPOSE 3773

ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/entrypoint.sh"]
