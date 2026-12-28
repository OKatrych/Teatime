---
name: release
description: Release a new version of Teatime - write the changelog, raise the version, publish on GitHub and Homebrew, and make sure that it worked.
argument-hint: "[version] [your own notes]"
disable-model-invocation: true
---

# Release Teatime

Arguments: $ARGUMENTS

They can hold a version such as `1.1.0` and the user's own notes. Both are optional.

Run all commands from the root of the repository.

The Release workflow (`.github/workflows/release.yml`) runs `release.sh`. It tests, signs and notarizes the app, publishes the
GitHub release with the notes from `CHANGELOG.md`, and updates the Homebrew cask. Your part is the changelog, the version, the
pull request and following the workflow.

A published release can't be changed, except for its text, and its version number can't be used again. So find mistakes before
step 5.

## 1. Find the changes

If the branch isn't `main` or there are uncommitted changes, stop and tell the user. Then run `git pull --ff-only --tags`.

The last release is `git describe --tags --match 'v*' --abbrev=0`. Read `git log --no-merges <last release>..HEAD`, and look at
the diff where a commit message doesn't tell what changed for users.

If `main` already has a version in `Resources/Info.plist` that is newer than the last release, an earlier attempt stopped after
step 5. Tell the user and keep that version. If nothing changed since then, continue with step 6. Otherwise add the new changes to
its section in step 3.

If users can't notice any of the changes, say so and ask whether to release at all.

## 2. Work out the version

Use the version from the arguments if there is one. Otherwise raise the last release:

- The middle number, and set the last one to 0, if there is something new: `1.0.3` becomes `1.1.0`.
- The last number, if there are only fixes: `1.0.3` becomes `1.0.4`.
- Never the first number on your own. Ask the user.

## 3. Write the changelog

Create the branch `release-<version>`. Add a section at the top of `CHANGELOG.md`, above the last release:

```
## <version> - <today as YYYY-MM-DD>

- The "…" button reacts to clicks in its whole circle.
```

`release.sh` finds the section by its heading and publishes the text below it, so keep this form.

If the user gave notes, use them and only correct mistakes. Otherwise write them:

- Only what users can notice. Leave out CI, tests, refactoring and documentation.
- One line for each change, the most important first. Write what the user can do or see now, not what changed in the code.
- Easy words with one meaning, and complete sentences. Use the names from the UI, never Light, Strong, Brew or Steep.
- If users must do something after the update, say it first.

In `Resources/Info.plist`, set `CFBundleShortVersionString` to the version and raise `CFBundleVersion` by one.

## 4. Ask before anything leaves this computer

Run `swift test` and `./build.sh`. If one of them fails, stop.

Show the version and the full text for the changelog. Say that `build/Teatime.app` is ready to try, and that a yes merges the pull
request and publishes the release without another question. Continue only after a clear yes. If the text or the code changes,
show it and ask again.

## 5. Merge the release commit

`main` takes changes only through a pull request with a passing `test` job. Commit `CHANGELOG.md` and `Resources/Info.plist` as
`Release <version>`, push the branch and create a pull request with the same title. Then:

```bash
gh run list --workflow ci.yml --commit <sha> --json databaseId,url   # empty for a few seconds at first
gh run watch <id> --exit-status                                      # in the background
gh pr merge <number> --rebase --delete-branch --match-head-commit <sha>
```

If a test fails, don't merge. Explain the cause. A fix is a change to the code, so go back to step 4.

## 6. Publish

Make sure that `main` on GitHub has the release commit and no newer one. Then run `gh workflow run release.yml --ref main`, give
the user the link that it prints, and follow the run in the background with `gh run watch <id> --exit-status`.

## 7. Make sure that it worked

These two checksums must be the same:

```bash
gh release view v<version> --json assets --jq '.assets[0].digest'
gh api repos/OKatrych/homebrew-tap/contents/Casks/teatime.rb -H 'Accept: application/vnd.github.raw' | grep -E 'version|sha256'
```

Give the user the link to the release. `brew upgrade --cask teatime` installs it.

## If a run fails

- **The job has no steps** (`gh run view <id> --json jobs`): GitHub had no free macOS machine for 15 minutes. This happens often
  and nothing is wrong. Run `gh run rerun <id>` and watch it again, up to eight times.
- **The Release workflow failed in a step**: read `gh run view <id> --log-failed`, then look at `gh release view v<version>`.
  - No release: nothing is public. Explain the cause and fix it with the user. A fix needs its own pull request. The same
    version can be used again.
  - The release is a draft: the upload stopped halfway. Ask the user before you delete the draft, then run the workflow again.
  - The release is public, but the cask is old: never run the workflow again, because it refuses a published version. Clone
    `OKatrych/homebrew-tap`, set `version` and `sha256` in `Casks/teatime.rb` to the values from step 7, and show the diff.
    Push it after a yes, with the message `Update teatime to <version>`.
