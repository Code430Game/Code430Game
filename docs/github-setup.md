# GitHub setup

How the `Code430Game/Code430Game` repository is configured on GitHub, and why. These settings
live on GitHub, not in the repository, so nothing in a PR shows them changing. **Agents: check
here before changing a repository setting, a workflow's permissions or the release flow, and
update this page in the same PR when you do.** Each setting has a command to check it.

## Who can change what

- **The repository is public** under the MIT licence (the art and maps have their own licences,
  `LICENSE-ASSETS`). Anyone can fork it and open a pull request; `CONTRIBUTING.md` explains how.
- **Only the maintainer has write access** (`rjksn`, the only member of the Code430Game
  organisation), so only the maintainer, or an agent working through the maintainer's account,
  can merge.
  `gh api orgs/Code430Game/members -q '.[].login'`

## `main` is protected (ruleset "main")

- Changes reach `main` only through a pull request, merged by **squash** (one commit per PR).
- No force pushes and no deleting `main`.
- No approving review is required (0), so the maintainer's own PRs can merge. Merge only once
  every check reads pass or skipping and review comments are answered (`AGENTS.md`).
- `gh api repos/Code430Game/Code430Game/rulesets` (then `.../rulesets/<id>` for the rules)

The repository-level merge buttons still allow merge commits and rebases; the ruleset is what
limits `main` to squash.

## GitHub Actions

- **Outside contributors' workflow runs need approval.** GitHub does not run Actions on a PR
  from someone outside the organisation until the maintainer approves that run, so an untrusted
  change cannot use the secrets or the minutes.
  `gh api repos/Code430Game/Code430Game/actions/permissions/fork-pr-contributor-approval`
  (expected `all_external_contributors`)
- Workflows get a read-only token unless a job asks for more; only the release workflow's
  `draft` job has `contents: write`.
- **Secrets** (names only; values are set by the maintainer with `gh secret set` and are never
  pasted into a chat, a file or a PR): `GEMINI_API_KEY` and `OPENROUTER_API_KEY`, used by the
  issue summary (`.github/workflows/issue-summary.yml`). The report relay's own secrets live in
  Cloudflare, not here (`tools/report_relay`). `gh secret list`

## Releases

- **Built by GitHub from the tag** (`.github/workflows/release.yml`): pushing `vX.Y.Z` on `main`
  builds the Linux and Windows zips and puts them on a **draft** release. The steps are in
  `docs/releasing.md`.
- **Immutable releases are on** (since 2026-12-11): once a release is published, its files and
  its tag cannot be changed or deleted, by anyone or any workflow. Drafts stay editable. A bad
  published release is fixed by publishing a new patch version, never by replacing its zips or
  moving its tag.
  `gh api repos/Code430Game/Code430Game/immutable-releases` (expected `"enabled":true`)

## CodeRabbit (AI review)

- Runs on the free open-source plan, which has a review quota, so reviews are **opt-in**: it
  reviews only PRs labelled `review`, which only people with triage access or more can add, and
  it answers comments only from Code430Game members (`.coderabbit.yaml`). Label code PRs
  `review` when opening them (`gh pr create --label review`); leave it off proposal, task-tick
  and archive PRs. An outside PR gets the label only once it is worth a review.

## Related repositories

- `Code430Packs/Location-OttawaOnCa`: the Ottawa map packs, released and pinned in
  `packs.lock.json`.
- `Code430Packs/Art-Sources`: source art kept out of this repository's history, released and
  pinned in `art-sources.lock.json` (`scripts/fetch-art.sh`).
