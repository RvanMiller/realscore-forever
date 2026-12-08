# Releasing RealScore

RealScore is published on [CurseForge](https://www.curseforge.com/wow) for the **Forever** flavor (game version 1.60.1). Releases are built and uploaded by the [BigWigsMods packager](https://github.com/BigWigsMods/packager), the standard tool for WoW addons, running in GitHub Actions:

```
git tag v1.2.3  ──push──▶  GitHub Actions (.github/workflows/release.yml)
                              └─ BigWigsMods packager (.pkgmeta)
                                   ├─ builds RealScore-v1.2.3-forever.zip
                                   ├─ uploads it to CurseForge (Forever, 1.60.1)
                                   └─ creates a GitHub release with the same zip
```

Nothing is uploaded by hand, and the version in game always matches the tag.

## How the packager reads the project

| What | Where it comes from |
|---|---|
| Version | The git tag. `## Version: @project-version@` in the TOC is replaced with it, so `/rscore version` and the settings page show `v1.2.3`. A development copy shows `dev`. |
| Game flavor and version | `## Interface: 16001`. The packager treats any `16xxx` interface as WoW Forever and picks the matching CurseForge game version (1.60.1). If CurseForge doesn't list a new game version yet, it uses the closest earlier one and prints a warning. |
| CurseForge project | `## X-Curse-Project-ID:` in the TOC. |
| Release type | The tag: `v1.2.3-alpha.1` uploads as alpha, `v1.2.3-beta.1` as beta, and `v1.2.3` as release. |
| Changelog | The whole of `CHANGELOG.md` (`manual-changelog` in `.pkgmeta`), shown on the CurseForge file page. |
| Zip contents | The repository minus `docs/`, `tools/` and dot-files (`.github`, `.pkgmeta`, `.gitignore`, ...): the Lua files, the TOC, `LICENSE`, `README.md` and `CHANGELOG.md`, inside a `RealScore/` folder. |

## Release channels

CurseForge has three release types. The CurseForge app installs only "release" files unless a user opts into beta or alpha files for the addon, so the types work as channels:

| Channel | Tag | For |
|---|---|---|
| Alpha | `v0.2.0-alpha.1` | Builds for your own testing on another machine. Optional. |
| Beta | `v0.2.0-beta.1` | Guildmates and testers who opt in: new milestones, weight changes, anything that needs checking against more characters. |
| Release | `v0.2.0` | Everyone. |

The plan for the first versions:

1. **`v0.1.0-beta.1`** is the first upload. CurseForge reviews a new project together with its first file, and a beta is the right label while weights and the crit-immunity target are still estimates (see the status note in the README and the open questions in [SCORING.md](SCORING.md)).
2. Further betas as feedback comes in.
3. **`v0.1.0`** once your own and a few other characters score as expected.
4. **`v1.0.0`** once the weights are tuned and the planned milestones are in.

Version numbers follow [semantic versioning](https://semver.org). While the version is 0.x, a minor bump (0.2.0) is for new features or changed scoring, and a patch (0.1.1) is for fixes.

## One-time setup

1. **GitHub repository.** Create a repository named `RealScore` (public or private both work), add it as the remote and push `main`:

   ```
   git remote add origin https://github.com/<you>/RealScore.git
   git push -u origin main
   ```

   In the repository's Settings → Actions → General → Workflow permissions, choose **Read and write permissions**, so the workflow can create GitHub releases.

2. **CurseForge project.** Sign in at [authors.curseforge.com](https://authors.curseforge.com) and create a project:
   - Game: World of Warcraft. Name: RealScore.
   - Summary: one line, e.g. "Rates your gear by the stats that matter for your class and spec, not item level."
   - Description: adapt the README's introduction, Features and Usage sections. CurseForge keeps its own copy; update it when features change.
   - Category: the closest fit, plus any secondary ones the site offers.
   - License: MIT.
   - A logo image. CurseForge asks for one, and it shows in search results and the app.

   Note the **Project ID** shown on the project page.

3. **Project ID in the TOC.** Add it below `## X-License: MIT` in `RealScore.toc`, then commit:

   ```
   ## X-Curse-Project-ID: 123456
   ```

4. **API token.** On CurseForge, open your account's API tokens page, create a token named e.g. "RealScore GitHub", and add it to the GitHub repository as an Actions secret: Settings → Secrets and variables → Actions → New repository secret, named **`CF_API_TOKEN`**.

5. **Trial build.** Run the workflow by hand (Actions → Release → Run workflow) and check that it succeeds and its zip installs. See step 4 of the checklist below.

## Release checklist

1. **Interface number.** In game, `/dump (select(4, GetBuildInfo()))`. If it is no longer `16001`, update `## Interface:` in `RealScore.toc`, and the README's Requirements section.
2. **Changelog.** In `CHANGELOG.md`, rename the "Unreleased" heading to the version and date, e.g. `## 0.1.0 (2026-12-10)`. A beta can go under the same heading, `## 0.1.0-beta.1 (2026-12-10)`, with a sentence on what to test.
3. **Commit and push** `main`.
4. **Test the build.** Run the workflow by hand (Actions → Release → Run workflow). When it finishes, download the `RealScore` artifact from the run's page; it contains the zip. Remove your development link from `Interface\AddOns`, extract the zip there, and log in:
   - RealScore is listed and enabled on the character select screen, not marked "Incompatible";
   - there are no Lua errors (`/console scriptErrors 1`);
   - the character sheet, a player tooltip and an item tooltip show scores.

   Put the development link back afterwards (README → Development → Setup).
5. **Tag and push the tag.** Use an annotated tag:

   ```
   git tag -a v0.1.0 -m "RealScore 0.1.0"
   git push origin v0.1.0
   ```

6. **Check the result.**
   - The Actions run succeeded. Look for `WARNING: No CurseForge game version match` in its log.
   - On CurseForge, the new file shows flavor **Forever**, game version **1.60.1** and the right release type. The first file of a new project waits for moderation.
   - The GitHub release has the same zip.
7. **Start the next version.** Add a new `## Unreleased` heading to `CHANGELOG.md`.

## When something goes wrong

- **The workflow failed before uploading.** Fix the cause, then delete the tag and push it again:

  ```
  git tag -d v0.1.0
  git push origin :refs/tags/v0.1.0
  ```

- **A broken file was uploaded.** Don't move a tag that has already reached CurseForge. On CurseForge, archive the file (or delete it while it is still in moderation), fix the bug and release the next patch version (`v0.1.1`).
- **CurseForge rejected the file.** The moderators' reason is on the file page. Fix it and upload a new version; a project stays live while it has at least one approved file.
- **GitHub Actions is unavailable.** Build with "Run workflow" when it is back. As a last resort, download an earlier run's zip or build locally, and upload on the CurseForge website: choose game version 1.60.1 and paste the changelog entry. In a zip built without the packager, the version shows as `dev`.

## Later: other sites

The same packager can also upload to Wago Addons and WoWInterface in the same run, if their Forever support covers it: add `## X-Wago-ID:` or `## X-WoWI-ID:` to the TOC, and a `WAGO_API_TOKEN` or `WOWI_API_TOKEN` secret, passed in the workflow's `env:`.
