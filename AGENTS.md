# Agent instructions

Shared instructions for every coding agent working in this repository (Pi,
Claude Code, T3 Code, and others). This file is the single source of truth and
is committed to the repo; `CLAUDE.md` is a symlink to it so Claude Code reads
the same content.

# Git and GitHub access

- Clone, fetch, and push over SSH using `/home/t3/.ssh/id_ed25519` (configured in `~/.gitconfig` via `core.sshCommand` and a global `url."git@github.com:".insteadOf` rewrite for `https://github.com/` and `https://www.github.com/`). Prefer `git@github.com:owner/repo.git` remotes; an HTTPS GitHub URL passed to `git` is rewritten to SSH automatically.
- Do not use HTTPS git credentials or ask for a PAT to push/clone. If a push fails, fix SSH (check `git remote -v` and `ssh -T git@github.com`), do not switch the remote to HTTPS.
- Use the GitHub PAT only for the GitHub API: opening/inspecting pull requests and reading/rerunning GitHub Actions. Prefer T3 Code's MCP GitHub tools (`pull_request_*`, `ci_logs`, `ci_rerun`, etc.), which use the PAT stored in T3 Code settings, instead of `gh` (not installed) or `curl`.
- Never print, log, or ask the user to paste the PAT or the SSH private key.

# Worktree and branch cleanup

- Worktrees live under `/home/t3/.t3/worktrees/<repo>/` (grouped repos nest one level deeper). A worktree whose branch is merged into the default branch is stale.
- After a PR is merged, or you confirm a branch is merged into the default branch, clean up in this order: remove the worktree (`git -C <repo> worktree remove <path>`), delete the local branch (`git -C <repo> branch -D <branch>`), then delete the remote branch if GitHub didn't auto-delete it (`git -C <repo> push origin --delete <branch>`).
- Confirm merged state before deleting: `git merge-base --is-ancestor <branch> main` (use the repo's default branch), and cross-check the PR via the GitHub API (`/repos/OWNER/REPO/pulls?head=OWNER:BRANCH&state=all`). A locally-merged branch does not always equal a merged PR.
- Never remove a worktree whose branch is unmerged or whose PR is still open.
