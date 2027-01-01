---
name: upgrade-packages
description: Upgrade the tool versions pinned in this repo's Dockerfile to the newest stable releases, check release notes for breaking changes, commit the result, and open a pull request.
user-invocable: true
---

# Upgrade packages

Use this skill when asked to update, bump, or upgrade the versions baked into
this image.

Run this skill in a git worktree branched from `origin/main`. If you are already
in one, work there. When the changes are committed, push the branch and open a
pull request into `main`. Never push to `main` or `dev` directly: that builds
and publishes the image.

Only edit files in this repo. This container usually runs the live T3 Code
server from this same image, so never install or update the tools themselves
(no `t3 update`, `claude update`, or `npm install -g`). Docker is not available
here, so do not try to build the image. CI does that after the merge.

## 1. Fetch candidate versions

Run from the repo root:

```bash
node .agents/skills/upgrade-packages/scripts/fetch_versions.js
```

The script compares every `ARG *_VERSION` in the `Dockerfile` with the newest
stable release, and checks that `README.md` states the same versions. It prints
one status per pin:

- `up to date`: nothing to do.
- `update`: a newer stable release exists, with builds for both platforms the
  image supports (linux/amd64 and linux/arm64). Review it in step 2.
- `ahead of latest`: the pin is newer than the latest stable release. Do not
  downgrade it. Report it.
- `error`: the lookup failed. Run the script once more. If it fails again, leave
  that pin alone and report it. `HTTP 404` on a download means the new release
  has no build for one of the two platforms.
- `no source`: the script does not know this tool. Leave the pin alone and
  report that it needs an entry in `SOURCES` in the script.

If no pin has the status `update`, do not commit anything. Report the result and
stop.

`NODE_IMAGE`, the apt packages, and the GitHub Actions versions are not handled
here on purpose, because they are not pinned to exact versions.

## 2. Review every candidate

Read `Dockerfile` and `entrypoint.sh` first to see how the image installs,
configures, and starts each tool.

Then, for each `update`, read the release notes for every version after
`current`, up to and including `latest`. The `notes` column has the URL.

- For a GitHub release page, read it through the API, and repeat for any stable
  versions in between:

  ```bash
  curl -s https://api.github.com/repos/<owner>/<repo>/releases/tags/<tag> | jq -r .body
  ```

- For a `CHANGELOG.md`, the files are around 1 MB, so print only the part you
  need. Ignore an `[Unreleased]` section:

  ```bash
  curl -s <notes-url> | awk -v cur='<current>' '$0 ~ "^## \\[?" cur "\\]?( |$)" {exit} {print}'
  ```

- If the output is still long, read the highlights at the top, then search the
  rest for `breaking`, `removed`, `renamed`, `deprecated`, `migrat`, and
  `security`.

Look for changes to what this image relies on: the install method, npm package
and release file names, `t3 serve` flags, `T3CODE_*` variables, config files
under `~/.pi/agent` and `~/.claude`, how each agent signs in, and the minimum
Node version.

- If a breaking change needs an edit in this repo, make the smallest one that
  works and call it out.
- If you cannot tell whether an update is safe, leave that pin alone and explain
  why in the final response.

## 3. Apply and verify

- Change the `ARG` line in `Dockerfile`, and every place `README.md` states that
  version (the component table and the `--build-arg` example).
- Run the script again. Every pin you changed must now be `up to date`, and the
  script must print no `README.md says ...` lines.
- Check `git diff`. It must contain only the changes you intended.

## 4. Commit

Stage the changed files and create one commit.

- **Subject**: `Upgrade pinned tool versions`. If any update has a breaking
  change or needs a manual step, use
  `Upgrade pinned tool versions (action required)`.
- **Body**, in this order:
  - `action required:` concrete manual steps the user must run, one per line,
    naming the tool and why, or `none`.
  - `breaking changes:` tool, version span, and required action, or `none`.
  - `updates:` tool and old to new version.
  - `points of interest:` security fixes, notable features, or deprecations that
    matter for this image, each with its source URL, or `none`.

Example:

```text
Upgrade pinned tool versions

action required:
- none
breaking changes:
- none
updates:
- Pi 1.11.0 -> 1.12.0
points of interest:
- none
```

## 5. Open a pull request

If you made no commit, skip this step: push nothing and open no pull request.

- Work on a dedicated branch. If HEAD is detached, or on `main` or `dev`, create
  `upgrade-packages-<YYYY-MM-DD>` first.
- Push only that branch to `origin` over SSH. Never push to `main` or `dev`.
- Open a pull request into `main` with the T3 Code `pull_request_create` tool.
  Use the commit subject as the title and the commit body as the description.
- Do not merge it. The user reviews and merges.
- If the push or the pull request fails, leave the commit on the branch and
  report the error.

## 6. Report

In the final response, give:

- The pull request link, the branch name, and each version change.
- Any pin you left alone, and why.
- **User must do manually**: every step that still needs the user, for example
  signing in to an agent again, changing config on the `/home/t3` volume, or
  changing the compose file of a running deployment. Give the command, the
  reason with its source URL, and whether it has to happen before or after
  deploying. If nothing is needed, say so.
