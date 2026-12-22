<!-- From https://revision.studio/usage.md, version 3b65559b. -->
## Live preview

Keep this section from `https://revision.studio/usage.md` in `AGENTS.md`. Preserve the owner's instructions. On first use or a version warning, follow setup below. Start or reuse the live preview before editing. Share its `<project>---<id>.revision.site` URL and verify the latest save before reporting success.

Keep the existing public root, build and backend. Keep private files and secrets out of public paths and chat. Get permission before pushing, changing access or sending feedback. For new apps use `site/`, no build step and the service worker from the first page. Test in a browser.

Use SQL actions by default, including for new projects. Verso is an opt-in alpha. Hosted projects can't pin a Verso version. Updates can break unchanged apps. Explain this and get explicit consent before enabling it. Check caller permissions in every entry.

## Read these when they're needed

Fetch only relevant guides with `curl -fsSL` before the work.

- https://revision.studio/usage/setup.md for installation or updating these notes.
- https://revision.studio/usage/preview.md for sessions, sign-in, worktrees and verification.
- https://revision.studio/usage/cloud.md for short-lived sessions with `--once`.
- https://revision.studio/usage/config.md for public files and configuration.
- https://revision.studio/usage/deploy.md before publishing.
- https://revision.studio/usage/build.md for TypeScript, JSX, Markdown and versions.
- https://revision.studio/usage/offline.md for apps, service workers and safe updates.
- https://revision.studio/usage/phone.md for touch and installation.
- https://revision.studio/usage/data.md for SQL and sign-in.
- https://revision.studio/usage/verso.md for Verso, including offline writes.
- https://revision.studio/usage/multiplayer.md for rooms and peers.
- https://revision.studio/usage/editor.md for editing drafts.
- https://revision.studio/usage/practices.md for code budgets and feedback.
- https://revision.studio/usage/changes.md for recent changes since your last check.
- https://revision.studio/usage/all.md for the full reference on request.

## Monkey Fist

See README.md for the layout: `web/` (the browser game, plain JavaScript, no
build step), `flutter/` (the native apps) and `encantis/` (the game's generator and
rules of play for the web and the apps, compiled to WebAssembly and C, with its
output tracked in `encantis/dist/` and `encantis/c/`; `encantis/build.sh` builds it).

TODO.md lists the open work and what each old branch holds. Read it first, and
keep it current.

- The whole repository is served, so the game is at `<url>/web/`, and `<url>/`
  shows README.md. The web app's manifest scope is `web/`, so the installed
  app opens straight to the game.
- `web/encantis` is a symlink to `../encantis`, which revision follows.
- Deploys come from GitHub: the revision project is linked to the repository, so
  `git push origin <branch>` deploys it (main is the published game), and a
  branch deleted on GitHub is deleted on revision, preview and all. Don't push
  to `revision`. After a push, `node agent.mjs --server https://revision.studio
  --wait monkey-fist` (or `monkey-fist--<branch>`) waits until it's served.
- Browser tests (web/README.md) take the game's address in `MF_TEST_URL`: the
  session's branch address, `https://monkey-fist---<branch>.revision.site/web/`,
  which stays the same across agent restarts.
- The game is published only on revision (no GitHub Pages). Offline support is
  revision's worker, registered at the end of `web/app.js` with a skip list for
  tests and docs. Asset URLs carry no `?v=` numbers: revision's caching works by
  content, so there is nothing to bump.
- New versions: `web/app.js` handles `appUpdate`. It shows the update button,
  and loads the new version when the next level starts, or at once on a click,
  keeping the level's progress.
- Releases: `tools/release.sh X.Y.Z` sets one version for the web game and the
  native apps (`flutter/pubspec.yaml`), commits, tags `vX.Y.Z` and pushes both
  to GitHub, which deploys them. The web settings show revision's `<meta name="release">` (`v1.0.0`,
  `v1.0.0+3` past it, `dev` otherwise). Build numbers are the commit count, in
  CI and locally. Don't edit the version by hand.
