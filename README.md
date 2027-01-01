# t3code-docker

T3 Code headless server plus the OpenCode, Pi, and Claude Code coding agents,
baked into a single Debian-based image.

## What's inside

| Component | Source | Version |
| --- | --- | --- |
| T3 Code server | `t3.codes/install.sh` (self-contained `t3` binary) | `T3_VERSION` (0.1.18) |
| OpenCode | `npm:@opencode/cli` | `OPENCODE_VERSION` (2.7.0) |
| Pi | `npm:@earendil-works/pi-coding-agent` | `PI_VERSION` (1.12.0) |
| Claude Code | `npm:@anthropic-ai/claude-code` | `CLAUDE_VERSION` (2.1.358) |
| Bun | `bun.sh/install` (self-contained `bun` binary) | `BUN_VERSION` (1.5.0) |
| Lazygit | `github.com/jesseduffield/lazygit` (platform binary) | `LAZYGIT_VERSION` (0.69.0) |

T3 Code discovers agents by name on `PATH`, so `opencode`, `pi`, and `claude`
are installed globally and are picked up automatically.

## Build

```bash
docker build -t t3code .
```

Override a version at build time:

```bash
docker build --build-arg T3_VERSION=0.1.18 --build-arg BUN_VERSION=1.5.0 \
  --build-arg LAZYGIT_VERSION=0.69.0 -t t3code .
```

## Run

```bash
docker run -d --name t3code --restart unless-stopped \
  -p 127.0.0.1:3773:3773 \
  -v t3-home:/home/t3 \
  -v "$PWD/workspace:/workspace" \
  -e PUID="$(id -u)" -e PGID="$(id -g)" \
  -e DEEPSEEK_API_KEY="$DEEPSEEK_API_KEY" \
  --shm-size 1g --stop-timeout 45 \
  t3code
```

`PUID`/`PGID` should match the owner of the mounted `workspace`. The server
listens on `T3CODE_PORT` (default `3773`). `DEEPSEEK_API_KEY` is optional; pass
it to authenticate Pi with a key instead of signing in. Claude Code is
authenticated by signing in with a subscription instead (see
[Authentication](#authentication)).

### Compose

```yaml
services:
  t3code:
    image: t3code
    container_name: t3code
    restart: unless-stopped
    ports:
      - "127.0.0.1:3773:3773"
    volumes:
      - t3-home:/home/t3
      - ./workspace:/workspace
    environment:
      PUID: 1000
      PGID: 1000
      TZ: Asia/Singapore
      DEEPSEEK_API_KEY: ${DEEPSEEK_API_KEY}
    shm_size: 1gb
    stop_grace_period: 45s

volumes:
  t3-home:
```

## Browser (preview)

T3 Code's preview browser bundles a `chrome-headless-shell` under
`/home/t3/.t3/tools/`, and its system libraries and fonts are installed by the
image's apt step (`fonts-liberation`, `libnspr4`, `libnss3`, GTK/ATK, GBM,
ALSA, X11, etc.). Because apt's dpkg triggers regenerate `/etc/ld.so.cache`
at build time, a fresh image has a correct library cache.

- `libnssutil3.so` is provided by the `libnss3` package on bookworm, so it is
  not listed separately.
- The "missing libraries" warning can be a false negative: T3's check consults
  the `ldconfig` cache, so on a host where the `.so` files landed without a
  cache refresh (or where a stale cache is baked into a custom image) it may
  report libraries that are actually present and linkable. The durable fix is
  to install the packages at build time (done here), not to run `ldconfig` by
  hand in a running container.
- `t3 browser setup --base-dir /home/t3/.t3` additionally allows Chrome's
  sandbox and installs fonts. It is intentionally *not* a build step because
  `/home/t3` is a runtime volume, so anything it writes there (the browser
  binary and the setuid sandbox helper) would be masked by a fresh mount. Run
  it inside the container if you need the sandbox allow: `t3 browser setup
  --base-dir /home/t3/.t3`.

## Storage

Only two volumes are used. Everything the server and agents need is on
`/home/t3`:

| Path (on the `t3-home` volume) | What |
| --- | --- |
| `/home/t3/.t3` | T3 Code state — projects, threads, settings, paired devices (`T3CODE_HOME`) |
| `/home/t3/.config/opencode` | OpenCode config + sign-in |
| `/home/t3/.local/share/opencode` | OpenCode auth/session data |
| `/home/t3/.pi/agent/auth.json` | Pi credentials (API keys or `/login` subscription) |

`/workspace` holds your repositories.

### Authentication

Each agent authenticates by signing in interactively or by passing an API key
as an environment variable:

| Agent | Env var (key) | Interactive sign-in |
| --- | --- | --- |
| Pi | `DEEPSEEK_API_KEY` (or the provider's own var) | `pi`'s `/login` |
| Claude Code | none — never set `ANTHROPIC_API_KEY` | `claude auth login` (Claude Pro/Max subscription OAuth) |
| OpenCode | provider vars via its login | `opencode auth login` |

For Pi, a key is read from the environment only when no credential is stored
for that provider. To switch Pi to an env-var key, clear the stored one first:
`pi auth logout <provider>`.

**Claude Code is meant to run on a Claude Pro/Max subscription, never on API
pay-as-you-go.** For Claude Code the env-key rule is reversed: if
`ANTHROPIC_API_KEY` is set it overrides the stored subscription login and
bills API usage to the Console account that owns the key (in non-interactive
mode, `-p`, the key is always used). This image therefore does not set
`ANTHROPIC_API_KEY` and it must never be added to the container environment.
Sign in once with `claude auth login` using your Claude Pro/Max account; the
login is stored on the `t3-home` volume and survives container rebuilds and
image upgrades.

### Agent Skills

The bundled Agent Skills live in `skills/` in this repo and are baked into the
image at `/opt/agents/skills/` — a non-volume path, so they are present no
matter how `/home/t3` is mounted (named volume or bind mount).

At startup the entrypoint points Pi at this directory by merging it into Pi's
`skills` setting in `~/.pi/agent/settings.json` (idempotent, so your other
settings are preserved), and symlinks `~/.claude/skills` to the same directory
so Claude Code consumes the identical skills. To change skills, edit `skills/`
in this repo and rebuild the image.

### Agent instructions and MCP config

Shared agent instructions and MCP server configuration also live in this repo,
single-sourced and baked into the image the same way as the skills:

| Repo file | Baked to | Symlinked to at startup |
| --- | --- | --- |
| `AGENTS.md` | `/opt/agents/AGENTS.md` | `~/.pi/agent/AGENTS.md`, `~/.claude/CLAUDE.md` |
| `mcp.json` | `/opt/agents/mcp.json` | `~/.pi/agent/mcp.json` |

`AGENTS.md` is the single source of truth for agent instructions; `CLAUDE.md`
in this repo is a symlink to it so Claude Code reads the same content. Edit
`AGENTS.md` here and rebuild to change instructions for both Pi and Claude Code.

`mcp.json` uses the standard `mcpServers` format that Pi and Claude Code share.
Pi reads it directly via the symlink. Claude Code has no standalone user-scope
MCP file, so add servers to Claude Code either per-project with a `.mcp.json`
in the repository, or via `claude mcp add --scope user`.

There is no `/var/lib/t3code/services` volume here — that was the `dizys`
image's storage for its optional SSH/Tailscale/Cloudflare-Tunnel "services"
feature, which this image does not implement.

## Notes

- No Tailscale is installed. Publish the server with your own tunnel/proxy or
  bind it to a reachable address.
- `T3_SINGLE_PORT`/`T3_PUBLIC_URL` from the `dizys` image are not implemented;
  set `T3CODE_PORT` and expose it directly instead.
