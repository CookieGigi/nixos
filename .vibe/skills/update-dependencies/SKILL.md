---
name: update-dependencies
description: Load when the user asks to update, upgrade, or bump dependencies (Nix flake inputs, npm, cargo, pip, go modules). Checks for new versions, fetches and analyzes changelogs for breaking changes, new features, and CVEs, presents a proposal for user validation, and only implements after explicit approval.
---

# Update Dependencies

Workflow: detect ecosystem → inventory locked versions → check upstream for new
versions → fetch changelogs → analyze (breaking changes / features / CVEs) →
**present proposal and STOP for user validation** → implement only after
explicit approval → verify.

## Hard rule

Never run the implementation phase (lock updates, version bumps, rebuilds,
switches) before the user has explicitly validated the proposal. Everything up
to and including the proposal is read-only.

## Phase 1 — Detect ecosystem

Look at the project root and pick the path:

| Marker file | Ecosystem | Version check | Update command |
|---|---|---|---|
| `flake.nix` + `flake.lock` | Nix flake (primary in this repo) | Phase 2 | `nix flake update <input...>` |
| `package.json` | npm | `npm outdated` | edit versions + `npm install` |
| `Cargo.toml` | Rust | `cargo outdated` (if installed) | `cargo update` |
| `pyproject.toml` / `requirements.txt` | Python | `pip list --outdated` | edit constraints + reinstall |
| `go.mod` | Go | `go list -u -m all` | `go get -u` + `go mod tidy` |

If several markers exist, handle the one the user names, or ask. This repo
(`~/nixos`) is a Nix flake — always use the Nix path here. For other ecosystems,
follow the same phase shape: inventory → check upstream → changelogs → analyze →
propose → stop → implement after validation → run the project's tests/build.

## Phase 2 — Inventory (Nix path)

1. Read `flake.nix` inputs and `flake.lock` to list every input with its locked
   rev and tracked ref.
2. **Note pinned inputs**: inputs whose URL pins a tag or rev (in this repo:
   `mistral-vibe/v3.2.9`, `devenv/v2.2.2`, and the `crane` rev under
   `lanzaboote`) do NOT move with `nix flake update` — updating them means
   editing the URL in `flake.nix`. Read comments near pins before touching
   them: some are intentional (the `crane` pin exists so lanzaboote gets its
   own lock node instead of silently bumping the shared one) and must not be
   "fixed".
3. For each non-pinned input, query the remote ref without touching the lock:
   `nix flake metadata --json <url-from-flake.nix>` and compare its revision
   with the locked one. Inputs whose ref moved are candidates.

## Phase 3 — Fetch changelogs and security info

For each candidate, gather what changed between locked rev and latest:

- GitHub inputs: `gh api repos/<owner>/<repo>/releases`, and
  `gh api repos/<owner>/<repo>/compare/<locked>...<latest>` for commit-level
  detail. Read release notes and commit messages.
- nixpkgs (tracks `nixos-unstable`): no per-version changelog. Check NixOS
  release notes (nixos.org) and Discourse announcements, and diff the packages
  this repo actually uses (kernel, desktop, key services) between the two revs.
- GitLab inputs (e.g. `firefox-addons`): fetch tags/commits via web or API.
- Other ecosystems: release notes via the registry (`npm view`, crates.io,
  PyPI) plus the project's CHANGELOG or GitHub releases page.

Security: for each candidate, search for CVEs / GitHub security advisories
affecting the **locked** version (NVD, GitHub advisories, project security
page). A CVE fixed by the update raises its priority.

## Phase 4 — Analyze and propose

Build a table covering every candidate:

| Dependency | Locked → Latest | Breaking changes | New features | CVEs | Risk |
|---|---|---|---|---|---|

- **Breaking changes**: renames, removed options/modules, API changes.
  Cross-check against actual usage in this repo (grep the config for affected
  option/package names) before claiming something breaks.
- **New features**: notable additions worth adopting.
- **CVEs**: security fixes applying to the locked version — flag as
  high priority.
- **Risk**: low (patch/minor, nothing breaking) / medium (deprecations,
  behavior changes) / high (major bump, breaking changes, or core inputs like
  nixpkgs kernel/boot).

Present the table plus a recommended plan (what to update together, what to
hold back and why). Note the blast radius: inputs with
`inputs.nixpkgs.follows = "nixpkgs"` all move when nixpkgs moves.

**Stop and ask the user to validate the plan.** Do not proceed without
explicit approval.

## Phase 5 — Implement (only after validation)

Nix path:

1. Update approved inputs only: `nix flake update <input1> <input2> ...`.
   For tag-pinned inputs, edit the URL in `flake.nix` first, then
   `nix flake lock`. Never run bare `nix flake update` — it moves every input.
2. Verify: `nix flake check` (runs this repo's hooks: alejandra, statix,
   deadnix, flake-checker, ...), then
   `sudo nixos-rebuild build --flake .#<host>` for each host configuration
   (this repo defines `xps` and `server`).
3. Run `nix fmt` if any `.nix` file was edited.
4. Report results. **Ask before `sudo nixos-rebuild switch`** — switching
   changes the running system and needs separate confirmation, even after the
   plan was validated.
5. Suggest a commit message summarizing the updates and their changelog
   highlights.

Other ecosystems: apply the validated bumps with the ecosystem's tooling, run
the project's tests/build, report results.

## Gotchas

- A green `nix flake check` does not catch runtime breakage — say so when
  reporting results.
- `nixos-hardware` tracks `master`: it moves on every `nix flake update` that
  includes it, with no versioned changelog — review its commit log instead.
- When updating nixpkgs on an impermanence setup, pay attention to release
  notes mentioning state directory or module changes.
