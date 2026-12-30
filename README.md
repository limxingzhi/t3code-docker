# t3code-docker

T3 Code headless server plus the OpenCode and Pi coding agents, baked into a
single Debian-based image.

## What's inside

| Component | Source | Version |
| --- | --- | --- |
| T3 Code server | `t3.codes/install.sh` (self-contained `t3` binary) | `T3_VERSION` (0.1.18) |
| OpenCode | `npm:@opencode/cli` | `OPENCODE_VERSION` (2.7.0) |
| Pi | `npm:@earendil-works/pi-coding-agent` | `PI_VERSION` (1.12.0) |
| Bun | `bun.sh/install` (self-contained `bun` binary) | `BUN_VERSION` (1.5.0) |
| Lazygit | `github.com/jesseduffield/lazygit` (platform binary) | `LAZYGIT_VERSION` (0.69.0) |

T3 Code discovers agents by name on `PATH`, so `opencode` and `pi` are
installed globally and are picked up automatically.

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
  --shm-size 1g --stop-timeout 45 \
  t3code
```

`PUID`/`PGID` should match the owner of the mounted `workspace`. The server
listens on `T3CODE_PORT` (default `3773`).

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
    shm_size: 1gb
    stop_grace_period: 45s

volumes:
  t3-home:
```

## Storage

Only two volumes are used. Everything the server and agents need is on
`/home/t3`:

| Path (on the `t3-home` volume) | What |
| --- | --- |
| `/home/t3/.t3` | T3 Code state — projects, threads, settings, paired devices (`T3CODE_HOME`) |
| `/home/t3/.config/opencode` | OpenCode config + sign-in |
| `/home/t3/.local/share/opencode` | OpenCode auth/session data |
| `/home/t3/.pi/agent/auth.json` | Pi credentials (API keys or `/login` subscription) |

`/workspace` holds your repositories. Sign in with `opencode auth login` and
`pi`'s `/login` (or an API key env var).

### Agent Skills

The bundled Agent Skills live in `skills/` in this repo and are baked into the
image at `/opt/agents/skills/` — a non-volume path, so they are present no
matter how `/home/t3` is mounted (named volume or bind mount).

At startup the entrypoint points Pi at this directory by merging it into Pi's
`skills` setting in `~/.pi/agent/settings.json` (idempotent, so your other
settings are preserved). Other Agent Skills implementations can consume the
same directory directly.

There is no `/var/lib/t3code/services` volume here — that was the `dizys`
image's storage for its optional SSH/Tailscale/Cloudflare-Tunnel "services"
feature, which this image does not implement.

## Notes

- No Tailscale is installed. Publish the server with your own tunnel/proxy or
  bind it to a reachable address.
- `T3_SINGLE_PORT`/`T3_PUBLIC_URL` from the `dizys` image are not implemented;
  set `T3CODE_PORT` and expose it directly instead.
