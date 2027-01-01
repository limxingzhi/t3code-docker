# syntax=docker/dockerfile:1

# T3 Code headless server + the Pi and Claude Code coding agents, in one image.
#
# Build:  docker build -t t3code .
#
# The image bakes three things onto a Debian base:
#   - the T3 Code server (`t3` CLI, self-contained binary from the official
#     installer, pinned to a release)
#   - Pi (`@earendil-works/pi-coding-agent` on npm)
#   - Claude Code (`@anthropic-ai/claude-code` on npm)
#
# Agents are looked up by name on PATH, which is how T3 Code discovers them.

ARG NODE_IMAGE=node:26-bookworm

# ---------------------------------------------------------------------------
# Download stages, one per tool. BuildKit runs them in parallel, and each
# declares only its own version ARG, so bumping one tool rebuilds (and makes
# hosts re-pull) only that tool's layer. Temp files stay behind here.
# ---------------------------------------------------------------------------
# T3 Code server. The installer pins via T3CODE_VERSION and installs a launcher
# at /usr/local/bin/t3 that execs the self-contained runtime under /opt/t3.
# The installer stages the unpacked version in a `mktemp -d` dir (mode 0700,
# root-owned), so the runtime dir is unreadable to the non-root `t3` user the
# entrypoint drops to. Open /opt/t3 up so that user can traverse and exec it.
FROM ${NODE_IMAGE} AS t3
ARG T3_VERSION=0.1.18
RUN curl -fsSL https://t3.codes/install.sh \
        | T3CODE_HOME=/opt/t3 T3CODE_INSTALL_BIN_DIR=/usr/local/bin \
          T3CODE_VERSION="${T3_VERSION}" sh \
    && /usr/local/bin/t3 --version \
    && chmod -R a+rX /opt/t3

# The npm agents install under /out, which is copied onto /usr/local below.
# npm's download cache sits on a cache mount, so it is never part of a layer.

# Pi. No lifecycle scripts are required for a normal install.
FROM ${NODE_IMAGE} AS pi
ARG PI_VERSION=1.12.0
RUN --mount=type=cache,target=/root/.npm \
    mkdir /out && npm install -g --prefix /out --ignore-scripts --no-audit --no-fund \
        "@earendil-works/pi-coding-agent@${PI_VERSION}" \
    && /out/bin/pi --version

# Claude Code. Its postinstall links the matching platform binary into place,
# so allow it to run (npm 11 blocks install scripts unless allowed).
FROM ${NODE_IMAGE} AS claude
ARG CLAUDE_VERSION=2.1.358
RUN --mount=type=cache,target=/root/.npm \
    mkdir /out && npm install -g --prefix /out --no-audit --no-fund \
        --allow-scripts="@anthropic-ai/claude-code" \
        "@anthropic-ai/claude-code@${CLAUDE_VERSION}" \
    && /out/bin/claude --version

# Bun. The official installer drops a self-contained binary into BUN_INSTALL.
# The PATH symlink goes in a directory because COPY follows a symlink that is
# named directly, which would bake in a second copy of the binary.
FROM ${NODE_IMAGE} AS bun
ARG BUN_VERSION=1.5.0
ENV BUN_INSTALL=/opt/bun
RUN curl -fsSL https://bun.sh/install | bash -s "bun-v${BUN_VERSION}" \
    && mkdir -p /out/bin \
    && ln -s /opt/bun/bin/bun /out/bin/bun \
    && /out/bin/bun --version

# Lazygit. Fetch the x86_64 binary from GitHub releases.
FROM ${NODE_IMAGE} AS lazygit
ARG LAZYGIT_VERSION=0.69.0
RUN curl -fsSL -o /tmp/lazygit.tar.gz "https://github.com/jesseduffield/lazygit/releases/download/v${LAZYGIT_VERSION}/lazygit_${LAZYGIT_VERSION}_Linux_x86_64.tar.gz" \
    && tar -xzf /tmp/lazygit.tar.gz -C /usr/local/bin lazygit \
    && lazygit --version

# ---------------------------------------------------------------------------
# Final image.
# ---------------------------------------------------------------------------
FROM ${NODE_IMAGE}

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
# /opt/agents/skills must be writable by t3: ~/.claude/skills links to it and
# Claude Code writes synced skills there.
ENV T3CODE_HOME=/home/t3/.t3 \
    T3CODE_HOST=0.0.0.0 \
    T3CODE_PORT=3773 \
    T3_WORKSPACE=/workspace

RUN mkdir -p /workspace "${T3CODE_HOME}" /opt/agents/skills \
    && chown -R t3:t3 /workspace /home/t3 /opt/agents

# Tools from the download stages. --link keeps each layer independent of the
# ones before it, so a change above or beside it does not invalidate it. Avoid
# adding RUN steps below this point: they would force the builder to unpack
# every tool layer.
ENV BUN_INSTALL=/opt/bun
COPY --link --from=t3 /opt/t3/ /opt/t3/
COPY --link --from=t3 /usr/local/bin/t3 /usr/local/bin/t3
COPY --link --from=claude /out/ /usr/local/
COPY --link --from=pi /out/ /usr/local/
COPY --link --from=bun /opt/bun/ /opt/bun/
COPY --link --from=bun /out/ /usr/local/
COPY --link --from=lazygit /usr/local/bin/lazygit /usr/local/bin/lazygit

# Agent Skills, baked at /opt/agents/skills — a non-volume path so they are
# present regardless of how /home/t3 is mounted (named volume or bind mount).
# The entrypoint points Pi at this directory via its `skills` setting at start.
COPY --chown=t3:t3 skills/ /opt/agents/skills/

# Shared agent instructions (AGENTS.md) and MCP server config (mcp.json), baked
# alongside the skills at /opt/agents so they survive a bind-mounted /home/t3.
# The entrypoint symlinks these into Pi's and Claude Code's home dirs at start.
COPY --chown=t3:t3 AGENTS.md mcp.json /opt/agents/

COPY --chmod=755 entrypoint.sh /usr/local/bin/entrypoint.sh

VOLUME ["/home/t3", "/workspace"]
WORKDIR /workspace
EXPOSE 3773

ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/entrypoint.sh"]
