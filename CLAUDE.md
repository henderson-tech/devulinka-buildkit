# CLAUDE.md

README.md is the consumers' contract: read it before changing an input, an output, a class or a lane.

## Constraints that are not visible in the code

- **This repo is PUBLIC and consumed cross-owner.** Never add a secret, an
  internal hostname, a WireGuard/mesh address, or an SSH endpoint — not even in
  a comment or an example. Credentials belong in the consuming repo's Actions
  secrets.
- **A merge is not a release.** Consumers pin `@v1` (builds, tests, the build
  lock, image-login), so nothing you merge reaches them until the tag moves:
  `git tag -f v1 && git push -f origin v1`. That force-push is sanctioned for
  a major tag only, never for branches, and for `v1` only from a green `main`.
  `@v2` is the deploy lane's own line (`deploy.yml`, `deploy-step`; branch
  `release/v2`), behind `main` on purpose: never delete it or move it to
  `main`, its consumers pin it and `v1` to `v2` is a downgrade of the build
  classes. Say so when you finish a change; do not move a tag without being
  asked.
- **Capacity lives in `classes.conf` only.** Editing slot counts anywhere else
  is a bug. `scripts/bk-lock.sh` also carries a `BUILTIN_CLASSES` fallback for
  an unreadable config — keep it in sync when you change capacity.
- Every consuming job runs on a self-hosted host with DooD (host docker.sock)
  and a shared `/var/lock`. Treat anything that lands in a `run:` block as
  running as host root: pass workflow inputs through `env:` and quote them,
  rather than interpolating `${{ }}` into shell.
- Locks are only ever released by the process exiting — never add stale-lock
  cleanup, and never let a wrapper outlive the work it guards.
- `main` is ruleset-protected: PR + owner review, no direct push, no force-push.
  Branch as `work/<slug>`, Conventional Commits scoped to the component
  (`feat(bk-lock):`, `feat(classes):`).

## Verifying a change

There is no dependency install and no lint here. Local checks: `bash -n` /
`shellcheck` on the shell scripts, then `scripts/test-deployctl.sh` (the
deploy lane), `scripts/test-image-login.sh` and `scripts/test-bk-lock.sh` (the
pressure gate; Linux only), all of which `.github/workflows/ci.yml` also runs.
Anything deeper requires an actual consumer job on a Devulinka runner. Do not
invent a `bun`/`npm` command for this repo — it has no package manifest.
