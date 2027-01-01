#!/usr/bin/env node
"use strict";

// Compares the tool versions pinned in the Dockerfile with the newest stable
// releases, and checks that README.md states the same versions. Read-only.

const fs = require("node:fs");
const path = require("node:path");

const ROOT = path.resolve(__dirname, "../../../..");

// Where each `ARG <NAME>_VERSION` comes from. The last argument lists what the
// image build downloads for linux/amd64 and linux/arm64; both must exist.
const SOURCES = {
  T3_VERSION: github("pingdotgg/t3code", "v", (v) => [
    `t3-${v}-linux-x64.tar.gz`,
    `t3-${v}-linux-arm64.tar.gz`,
  ]),
  OPENCODE_VERSION: npm(
    "@opencode/cli",
    (v) => `https://github.com/anomalyco/opencode/releases/tag/v${v}`,
    ["@opencode/cli-linux-x64", "@opencode/cli-linux-arm64"],
  ),
  // Pure JavaScript, so there are no per-platform builds to check.
  PI_VERSION: npm(
    "@earendil-works/pi-coding-agent",
    () => "https://raw.githubusercontent.com/earendil-works/pi/main/packages/coding-agent/CHANGELOG.md",
    [],
  ),
  CLAUDE_VERSION: npm(
    "@anthropic-ai/claude-code",
    () => "https://raw.githubusercontent.com/anthropics/claude-code/main/CHANGELOG.md",
    ["@anthropic-ai/claude-code-linux-x64", "@anthropic-ai/claude-code-linux-arm64"],
  ),
  BUN_VERSION: github("oven-sh/bun", "bun-v", () => [
    "bun-linux-x64.zip",
    "bun-linux-aarch64.zip",
  ]),
  LAZYGIT_VERSION: github("jesseduffield/lazygit", "v", (v) => [
    `lazygit_${v}_Linux_x86_64.tar.gz`,
    `lazygit_${v}_Linux_arm64.tar.gz`,
  ]),
};

function github(repo, tagPrefix, assets) {
  const releases = `https://github.com/${repo}/releases`;
  return {
    // This page redirects to the newest stable tag and uses no API quota.
    async latest() {
      const { headers } = await request("HEAD", `${releases}/latest`);
      return headers.get("location")?.split(`/tag/${tagPrefix}`)[1];
    },
    notes: (v) => `${releases}/tag/${tagPrefix}${v}`,
    builds: (v) => assets(v).map((file) => `${releases}/download/${tagPrefix}${v}/${file}`),
  };
}

function npm(name, notes, platformPackages) {
  const registry = "https://registry.npmjs.org";
  return {
    async latest() {
      const response = await request("GET", `${registry}/${name}/latest`);
      return (await response.json()).version;
    },
    notes,
    builds: (v) => platformPackages.map((dep) => `${registry}/${dep}/${v}`),
  };
}

async function request(method, url) {
  const response = await fetch(url, {
    method,
    redirect: "manual",
    signal: AbortSignal.timeout(30_000),
  });
  if (response.status >= 400) throw new Error(`HTTP ${response.status} from ${url}`);
  return response;
}

async function check(name, current) {
  const source = SOURCES[name];
  if (!source) return { current, status: "no source" };

  let latest;
  try {
    latest = await source.latest();
    if (!/^\d+\.\d+\.\d+$/.test(latest)) throw new Error("latest is not a plain X.Y.Z release");

    // Numeric collation orders dotted versions correctly: 0.1.9 < 0.1.18.
    const order = latest.localeCompare(current, "en", { numeric: true });
    if (order === 0) return { current, latest, status: "up to date" };
    if (order < 0) return { current, latest, status: "ahead of latest" };

    for (const url of source.builds(latest)) await request("HEAD", url);
    return { current, latest, status: "update", notes: source.notes(latest) };
  } catch (error) {
    const reason = error.cause?.code ?? error.message;
    return { current, latest, status: "error", notes: reason };
  }
}

async function main() {
  const read = (file) => fs.readFileSync(path.join(ROOT, file), "utf8");
  const pins = new Map(
    [...read("Dockerfile").matchAll(/^ARG (\w+_VERSION)=(\S+)/gm)].map(([, name, version]) => [name, version]),
  );

  const rows = await Promise.all([...pins].map(async ([name, current]) => [name, await check(name, current)]));
  console.table(Object.fromEntries(rows));

  // Matches both README forms: "`T3_VERSION` (0.1.18)" and "T3_VERSION=0.1.18".
  const stale = [...read("README.md").matchAll(/(\w+_VERSION)(?:` \(|=)([\w.-]+)/g)].filter(
    ([, name, version]) => pins.get(name) !== version,
  );
  for (const [, name, version] of stale) {
    console.log(`README.md says ${name} is ${version}, but the Dockerfile has ${pins.get(name)}`);
  }

  const failed = rows.some(([, { status }]) => status === "error" || status === "no source");
  process.exitCode = failed || stale.length > 0 ? 1 : 0;
}

main();
