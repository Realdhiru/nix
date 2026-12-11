How releases work for this repo. Written 2026-12-11 so it can be redone later.

## Terms
- Tag: a permanent name for one commit, for example `v2.0.0`. It never moves.
- GitHub Release: a page on GitHub for a tag, with notes. Shown under "Releases" on the repo.
- Version: whole numbers, `vN.0.0`. v1.0.0 is the state before the light theme (commit 5377f27, 2026-12-05). v2.0.0 is everything after.

## Make the next release (v3.0.0 as the example)
1. Commit everything first. Check `git status` shows nothing.
2. In `CHANGELOG.md`, rename the `## Unreleased` heading content: add `## v3.0.0 - YYYY-MM-DD` under a fresh empty `## Unreleased`.
3. Commit: `git commit -am "Changelog: v3.0.0"`.
4. Push the code: `git push origin main`.
5. Tag the commit: `git tag -a v3.0.0 -m "v3.0.0"`.
6. Push the tag: `git push origin v3.0.0`.
7. Write short notes in a file, then create the release:
   `nix shell nixpkgs#gh -c gh release create v3.0.0 -R Realdhiru/nix --title v3.0.0 --notes-file notes.md --latest`

## Fix a mistake
- Wrong tag, not pushed: `git tag -d v3.0.0`.
- Wrong tag, pushed: `git push origin :refs/tags/v3.0.0`, then delete the release page with `gh release delete v3.0.0`, then redo from step 5.
- Tag an older commit: `git tag -a v1.0.0 <commit-hash>`.

## Notes
- `gh` is not installed system-wide. Use `nix shell nixpkgs#gh -c gh ...`. It is already logged in as Realdhiru.
- Older checkpoint tags (`desktop-v1` to `desktop-v5`, `motion-v1`, `known-good`, `checkpoint-*`) are from Oct and Nov and are not releases.
- Commits in this repo normally go through `rebuild "message"`.
