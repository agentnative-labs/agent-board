# Releasing AgentBoard

Releases are built by `.github/workflows/release.yml` in [`agentnative-labs/agent-board`](https://github.com/agentnative-labs/agent-board). It runs `scripts/release.sh`, creates the GitHub Release `v<version>` with `AgentBoard-<version>.zip`, and publishes the Sparkle feed to the `gh-pages` branch. A stable run then updates the [Homebrew cask](#homebrew-cask).

Once GitHub Pages is enabled for `gh-pages` (see One-time setup), the feed is served at `https://agentnative-labs.github.io/agent-board/appcast.xml` (the `SUFeedURL` in `project.yml`).

Releases are arm64 only (`ARCHS: arm64` in `project.yml`) to match the bundled Node runtime; `scripts/fetch-node.sh` already detects x86_64, but supporting Intel would need a separate universal packaging step.

Runner requirements: Xcode 27 plus the Metal Toolchain component, because SwiftTerm ships a Metal shader (see [Temporary: self-hosted runner](#temporary-self-hosted-runner) for running on the maintainer's Mac). The workflow installs it with `xcodebuild -downloadComponent MetalToolchain` (about 840 MB) and skips the download when `xcrun -f metal` already resolves.

## Runbook: beta release

The routine path, start to finish in about 5 minutes of work plus 3 to 5 minutes of CI. Everything else in this file is background.

For a coding agent asked to cut a version: run steps 1 to 5, report the run URL from `gh run list -R agentnative-labs/agent-board -w release.yml -L 1 --json url -q '.[0].url'`, and stop. Never wait for, poll or watch the run; step 6 is the user's. If `gh release list` is not permitted, read the latest version from the live feed instead: `curl -s https://agentnative-labs.github.io/agent-board/appcast.xml | rg -o '<title>[0-9.]+</title>' | head -1`. Local tags lag behind the ones the workflow creates, so run `git fetch --tags origin` before step 3 when `v<last version>` is missing locally.

1. Check that `main` is pushed and was tested locally. The workflow skips tests, so `make test` and `make ui-test` must have passed on the pushed commit.

   ```sh
   git status -sb   # expect "## main...origin/main" with no ahead/behind and no changes
   ```

2. Find the last release and pick the next version. Betas bump the patch number (0.6.13 after 0.6.12).

   ```sh
   gh release list -R agentnative-labs/agent-board -L 1
   ```

3. List what changed since then.

   ```sh
   git log --oneline v<last version>..origin/main
   ```

4. Write the release notes as Markdown in a temporary file, for example `$TMPDIR/agentboard-notes.md`. They become the GitHub Release body and the Sparkle update window text (`sparkle:format="markdown"`), so write for users, in English, in the template below. Drop empty sections; refactors and test-only changes stay out.

   ```markdown
   ### New
   - **Task Details sheet.** Double-click a card without a live session to edit it in a sheet.

   ### Changed
   - The side inspector is gone; the toolbar button opens Task Details for the selected card.

   ### Fixed
   - Wheel scrolling keeps working when Select Text Without Shift is on.
   ```

5. Start the workflow.

   ```sh
   gh workflow run release.yml -R agentnative-labs/agent-board \
     -f version=<version> -f channel=beta -f ref=main \
     -f notes="$(cat "$TMPDIR/agentboard-notes.md")"
   ```

6. Optional, by hand: follow it, then check the result.

   ```sh
   gh run list -R agentnative-labs/agent-board -w release.yml -L 1    # run id
   gh run watch <run id> -R agentnative-labs/agent-board
   gh release view v<version> -R agentnative-labs/agent-board         # prerelease, zip and .delta assets
   curl -s https://agentnative-labs.github.io/agent-board/appcast.xml | rg -A4 "<title><version></title>"
   ```

If the run fails before "Create GitHub Release", fix the cause and start it again with the same version. If the GitHub Release `v<version>` already exists, use the next version instead. A stable release is the same flow with `channel=stable`; it also needs the `TAP_GITHUB_TOKEN` secret and a three-part version, see [Homebrew cask](#homebrew-cask).

## One-time setup

1. Create the GitHub repo `agentnative-labs/agent-board` and push `main`. Push the branch only, not the tags: tags from before the move (`v0.1.0` to `v0.8.4`) belong to the old repository, and the first version released here must be higher than them, because a GitHub Release for a tag that already exists attaches to that tag's old commit. The Site workflow fails on pushes that touch `site/` until the first Release run has created `gh-pages`; that is expected.
2. Sparkle EdDSA key pair. One already exists: the public key is in `project.yml` and the private key is in the maintainer's login Keychain. Repository secrets are not copied to a new repository, so export it with `generate_keys -x` (step 4) and add it as the `SPARKLE_PRIVATE_KEY` secret before the first release. Both commands need `make build` first, so the Sparkle artifact exists. Generate a new pair only when rotating keys:

   ```sh
   build/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys
   ```

   The private key is stored in your login Keychain; the command prints the public key.
3. After rotating, put the new public key into `project.yml` (`SUPublicEDKey`) and commit it. Installed apps only accept updates signed with the key they were built with, so rotation breaks the update path for existing installs.
4. For a new repository or after rotating, export the private key and store it as the repository secret `SPARKLE_PRIVATE_KEY`:

   ```sh
   build/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys -x sparkle_private_key.txt
   ```

   Paste the file contents into the secret, then delete the file. Back up the key: losing it means existing installs can never verify another update.
5. Run the workflow once (step "Cutting a release"). It creates the `gh-pages` branch.
6. In repo Settings > Pages, set the source to "Deploy from a branch", branch `gh-pages`, folder `/ (root)`.
7. For stable releases, create a fine-grained personal access token with resource owner `agentnative-labs`, access to the `agentnative-labs/homebrew-tap` repository only, and the repository permission Contents: Read and write. Store it as the repository secret `TAP_GITHUB_TOKEN` in `agent-board`, and renew it before it expires.

### Optional: Developer ID signing and notarization

Requires a paid Apple Developer account. When `DEVELOPER_ID_CERT_P12_BASE64` is set, the workflow signs with Developer ID; notarization and stapling run when the three API key secrets are also set.

| Secret | Value |
| --- | --- |
| `DEVELOPER_ID_CERT_P12_BASE64` | `base64 -i DeveloperID.p12` of the exported "Developer ID Application" certificate and key |
| `DEVELOPER_ID_CERT_PASSWORD` | Password of that `.p12` |
| `APPLE_TEAM_ID` | Your 10 character Team ID |
| `APPLE_API_KEY_ID` | App Store Connect API key ID |
| `APPLE_API_ISSUER_ID` | App Store Connect API issuer ID |
| `APPLE_API_KEY_P8` | Contents of the `AuthKey_<id>.p8` file |

## Cutting a release

1. Actions > Release > Run workflow.
2. Fill in `version` (for example `0.2.0`), `channel` (`beta` marks the GitHub Release as a prerelease and the appcast item as Sparkle channel `beta`), `ref`, and optional `notes` (Markdown, embedded in the appcast; template in the runbook above).
3. Signing or notarization failures stop the job before the release and appcast are published. The workflow sets `SKIP_TESTS=1`: tests are run locally (`make test`, `make ui-test`) before every push, and the pty tests are timing-sensitive on the shared runner.

`CFBundleVersion` is `BUILD_NUMBER_BASE` (100) plus the workflow run number, so it always increases.

## Feed layout

Both channels share one feed, `appcast.xml`. Moving the feed to Cloudflare Pages or R2 is a possible future alternative to GitHub Pages; only `SUFeedURL` and the publish step would change. Beta items carry `<sparkle:channel>beta</sparkle:channel>`. Sparkle ignores them unless the app's channel picker is set to Beta. `release.sh` downloads the published feed first, and `generate_appcast` keeps its existing items, so no `releases/` folder is needed on `gh-pages`. Sparkle keeps the newest 3 items per branch by default.

`release.sh` also downloads the previous two release archives from GitHub Releases, and `generate_appcast` builds `.delta` files against them. The deltas are uploaded to the new GitHub Release next to the zip, and Sparkle falls back to the full zip when no delta matches the installed build. The first release after enabling this still downloads the full zip, because no delta exists yet for the installed build. `generate_appcast` rewrites every rescanned archive's URL under the new `--download-url-prefix`, so `release.sh` rebuilds each previous zip URL from its file name (`v<version>/AgentBoard-<version>.zip`) instead of trusting the feed, and after generation rewrites the zip enclosures back to their own version folders. Deltas stay under the new version, where they are uploaded.

## Homebrew cask

Users install with `brew install --cask agentnative-labs/tap/agent-board`. The `cask` job in `release.yml` runs on stable releases only, after the GitHub Release and the appcast are published; a beta run never touches the tap. It runs on `macos-latest`, or on the maintainer's Mac with `runner=self-hosted` (see [Temporary: self-hosted runner](#temporary-self-hosted-runner)). It downloads the published zip, and `scripts/publish-cask.sh` computes its sha256, renders `scripts/cask.rb.tmpl` and pushes `Casks/agent-board.rb` to `agentnative-labs/homebrew-tap`. Edit the template, never the file in the tap.

Stable versions must be three numeric parts, `x.y.z`, because the cask requires it. A stable run with any other version stops before anything is built or published. Beta versions are not restricted.

While releases are not notarized, the cask contains a step that removes the quarantine flag. The script checks the app in the zip and leaves that step out once the build is notarized and stapled.

When something goes wrong:

- **`TAP_GITHUB_TOKEN` is missing:** a stable run fails in its first step, before anything is built or published. Add the secret and start the run again.
- **The token is expired or cannot write to the tap:** only the `cask` job fails, and by then the GitHub Release and the appcast are already published. Fix the secret, then use "Re-run failed jobs" on that run: only `cask` runs again. Do not use "Re-run all jobs", which would build and publish the release again. A re-run uses the workflow and scripts of the original commit, so a bug in the scripts needs a fix on `main` and the next patch version.
- **The website changelog is stale:** the Site workflow deploys only after a Release run that succeeded, so a failed `cask` job holds it back. It follows when the re-run succeeds; to refresh it sooner, run Site by hand.
- **The version is lower than the one in the tap:** the script refuses it. For a deliberate downgrade, run `scripts/publish-cask.sh` locally; the workflow has no input for it. The run needs `VERSION`, `ZIP_PATH` (the zip downloaded from that release), `ALLOW_DOWNGRADE=1` and `TAP_GITHUB_TOKEN` exported in your shell from your own copy of the token. GitHub does not show a stored secret again, so without a copy you need a new token (see One-time setup, step 7).

  ```sh
  gh release download v<version> -R agentnative-labs/agent-board --pattern "AgentBoard-<version>.zip" --dir <download dir>
  read -rs TAP_GITHUB_TOKEN && export TAP_GITHUB_TOKEN    # paste the token, then press Return
  ALLOW_DOWNGRADE=1 VERSION=<version> ZIP_PATH=<download dir>/AgentBoard-<version>.zip scripts/publish-cask.sh
  ```

  The same commands without `ALLOW_DOWNGRADE=1` publish a normal version whose `cask` job could not run.

To see what would be published without a token or a push:

```sh
DRY_RUN=1 VERSION=<version> ZIP_PATH=<path to AgentBoard-<version>.zip> scripts/publish-cask.sh
```

## Website

The website shares the `gh-pages` branch with `appcast.xml`. `.github/workflows/site.yml` builds it with `scripts/build-site.sh` and deploys it after every successful Release run (to refresh the changelog from GitHub Releases), on pushes to `main` that change the site, and by hand. The deploy never deletes files from the branch and refuses to touch `appcast.xml` or `.nojekyll`: they are excluded from the copy and checked again before the push. As a consequence, a site file that is renamed or removed stays published until someone deletes it from `gh-pages` by hand. A site push that lands in the same seconds as a release's appcast publish can make one of the two pushes fail; the site retries from a fresh clone up to three times, and if a push still fails, re-run the failed workflow.

## Free Apple account: what users see

Without Developer ID the app is ad-hoc signed and not notarized:

- First launch: on first open, macOS shows "AgentBoard Not Opened" because it cannot verify the app. Open System Settings > Privacy & Security, click Open Anyway next to the AgentBoard message, and confirm. This happens because releases are ad-hoc signed without a paid Apple Developer account. It is needed once per install.
- Updates still work: Sparkle verifies every download against the EdDSA public key embedded in the app, independent of Apple signing.

### Ad-hoc builds and hardened runtime

`release.sh` turns off the hardened runtime (`ENABLE_HARDENED_RUNTIME=NO`) for ad-hoc builds. The hardened runtime enables library validation, which only loads libraries signed with the app's Team ID or by Apple. An ad-hoc signature has no Team ID, so dyld refuses to load `Sparkle.framework` and the app aborts at launch. Debug builds hide this because the `get-task-allow` entitlement relaxes the check. The hardened runtime is only required for notarization, which ad-hoc builds cannot get anyway. Developer ID builds keep it on: there the app and the embedded frameworks share the Developer ID Team ID.

As a guard, the script fails an ad-hoc build whose signature still carries the `runtime` flag, and launches the built app for 3 seconds before packaging; if it dies, the release fails and the latest crash report's termination reason is printed. Set `SKIP_LAUNCH_CHECK=1` to skip the launch test in an emergency.

## Temporary: self-hosted runner

The `xcode-27` pool sometimes has no free machine. The `runner` input of the Release workflow can send the `release` and `cask` jobs to the maintainer's Mac instead; the default is `github-hosted`. Remove the input and its steps once the hosted pool is reliable again.

To use it:

1. Start the runner on the Mac and keep the Mac awake until the run finishes. A run that stops between creating the GitHub Release and publishing the appcast leaves that version without a feed entry.
2. Start the workflow as in the runbook, with `runner=self-hosted` added.

   ```sh
   gh workflow run release.yml -R agentnative-labs/agent-board \
     -f version=<version> -f channel=beta -f ref=main \
     -f runner=self-hosted \
     -f notes="$(cat "$TMPDIR/agentboard-notes.md")"
   ```

Differences from the hosted run:

- It builds with the Xcode installed at `/Applications/Xcode.app`, which must be 27.x. The hosted image is pinned to 27.0, so the two can differ in minor version.
- It sets `SKIP_LAUNCH_CHECK=1`, so the launch smoke test does not run.
- The `cask` job runs on the Mac too. It needs `gh` on the runner's `PATH` to download the published zip.

Caveats:

- There is no automatic fallback. A run started with `runner=self-hosted` waits until that runner picks it up. To switch runners, cancel and dispatch again only if the `release` job has not published yet.
- If the `cask` job is waiting or has failed, the release is already published, so never dispatch the same version again. Bring the Mac's runner back online (a waiting job then starts; for a failed one use "Re-run failed jobs", which runs only `cask`), or publish the cask locally with `scripts/publish-cask.sh` (see [Homebrew cask](#homebrew-cask)). A re-run uses the workflow file of the original commit, so it runs where that commit's workflow says.
- "Re-run failed jobs" keeps the runner chosen at dispatch.
- Each job's secrets are present on the Mac while it runs, and the same runner also executes CI for the organization's public repositories. Keep "Require approval for all external contributors" enabled there.

## Local dry run

```sh
make release-dry-run
```

This builds an ad-hoc signed `0.0.0` (build 1) beta into `build/release/AgentBoard-0.0.0.zip`. Unit tests run first (`AgentBoardTests` only; the monkey UI test is not part of a release); `SKIP_TESTS=1` skips them. With `SPARKLE_PRIVATE_KEY` unset, the appcast step is skipped and the run still succeeds. Run `scripts/release.sh --help` for all options.
