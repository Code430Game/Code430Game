# Releasing the game

Small, frequent releases are easier to test, describe, and roll back than one release holding
months of work. Releases are published on
[GitHub Releases](https://github.com/Code430Game/Code430Game/releases) as Windows and Linux zips
with the locked packs inside. Map packs have their own versions in their repositories (see
`docs/pack-format/README.md`); this page covers the game only.

## Version numbers

Tags are `vMAJOR.MINOR.PATCH` on a commit on `main`. While the game is in early access (0.x):

- **Minor** (`v0.3.0` → `v0.4.0`): the release has at least one `feat` change, or a pack bump
  that adds or removes map content.
- **Patch** (`v0.3.0` → `v0.3.1`): fixes only, including pack bumps that only fix maps.
- **Major** (`v1.0.0`) is decided by the maintainers, not by a rule.

Save files and settings from an older release must keep loading. If they can't, say so at the top
of the release notes.

## When to release

Cut a release from `main` when **either** of these is true:

- **10 changes** to the game have merged since the last tag. Count `feat`, `fix`, `perf` and
  `packs` commits; `chore`, `test`, `docs`, `ci`, `tools`, `openspec` and `proposal` don't count.
- **2 weeks** have passed since the last tag and at least one such change has merged.

`scripts/release-due.sh` counts both and exits 1 when a release is due. Run it after merging a
PR; if it says a release is due, do one before starting the next piece of work.

Don't release while `main`'s CI is red, or in the middle of a change split over several PRs
that leaves the game half-done. Finish that change first, or release from the last commit
before it started.

## How to release

The zips are built on GitHub's runners by `.github/workflows/release.yml`, from exactly the
tagged commit, so nothing on a maintainer's machine ends up in them. Immutable releases are on
(`docs/github-setup.md`): a published release can't be changed, so everything is checked while
it is a draft.

1. Check that `main`'s latest CI run passed: `gh run list -b main -w ci.yml -L 1`.
2. Check the READMEs against what merged since the last tag
   (`git log --oneline vLAST..origin/main`): `README.md`'s "What's in it" and "Not yet",
   `docs/controls.md`, and any screenshots or trailer link that now look out of date. If they
   need changes, merge a `docs` PR first; if not, move on.
3. Re-record the trailer from `main`: `scripts/trailer-build.sh 0.X.Y` renders every scene in
   `trailer/scenarios/` in each tone and cuts it with the narration, music and end card into
   `build/trailer/0.X.Y/cuts/trailer-0.X.Y.mp4` (about an hour; a rerun skips what is done).
   Watch it: a scene that broke because the game changed (a place moved, a step no longer
   fires) shows in its still in `build/trailer/0.X.Y/stills/`. Fix the scenario, rerun with that
   scene's renders removed, then upload it unlisted for the maintainer to approve.
4. Tag the commit on `main` and push the tag:
   ```sh
   git fetch origin main && git tag v0.X.Y origin/main && git push origin v0.X.Y
   ```
   The release workflow builds `code430-v0.X.Y-linux.zip` and `code430-v0.X.Y-windows.zip`
   (with the packs from `packs.lock.json`) and puts them on a **draft** release for the tag, with
   GitHub's list of merged PRs. A draft is not public. Follow it with
   `gh run watch "$(gh run list -w release.yml -L 1 --json databaseId -q '.[0].databaseId')"`.
5. Smoke-test the Linux zip from the draft on the Steam Deck: it loads, you can drive and walk,
   and Report a problem opens.
6. Write a short summary of what players will notice above GitHub's list, keeping the "Play it"
   and "Found a problem?" sections from the previous release's notes and listing known
   problems, then publish:
   Link the trailer in the notes and make it public once the release is published.
   ```sh
   gh release edit v0.X.Y --title "Code 430 v0.X.Y: <headline>" --notes-file notes.md --draft=false
   ```
   (`notes.md` holds the summary followed by the generated list, which `gh release view` shows.)

If the smoke test finds something that must be fixed first, delete the draft and its tag
(`gh release delete v0.X.Y --cleanup-tag`), merge the fix, and tag again (step 4 fetches `main`
first, so the new tag is on the fix). To rebuild the zips onto
a draft without changing the tag (a failed run), run the workflow by hand:
`gh workflow run release.yml -f tag=v0.X.Y`. It never touches a published release.
