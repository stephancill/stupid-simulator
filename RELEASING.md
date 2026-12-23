# Releasing

For maintainers. Nothing here contains a credential: the signing identity lives in the login
keychain and the App Store Connect key in a file outside the repository.

Releases are cut **locally**, on a Mac with Xcode 27, with `scripts/sign-and-notarize.sh` and
`gh release create`. The **Release** workflow in `.github/workflows/release.yml` runs the same scripts
on GitHub Actions, but needs the repository secrets listed at the end, which are not set up yet.

## Values that must never change

| Value | Why |
|---|---|
| The bundle identifier, `net.stupidtech.stupidsimulator` | A new one makes macOS treat the app as a different one, orphaning every installed copy. |
| A version number once published | Releases are compared by version and build number; reusing one hides the new build from anyone who saw the old. |
| The update feed URL, once there is one | The installed app keeps asking the old URL. Changing it silently ends updates for everyone. |

In-app updates are **off**: `packaging/Info.plist` has no `SUFeedURL` or `SUPublicEDKey`, so the
updater is never created and `sign-and-notarize.sh` skips the feed step. Turning them on needs a
Sparkle key pair, a feed repository served over HTTPS, and the Sparkle steps below.

## What a machine needs

- A **Developer ID Application** identity in the login keychain (`security find-identity -v -p
  codesigning`). Not Apple Development or Apple Distribution, which notarization rejects.
- An App Store Connect **Team** API key (`.p8`, or the same key as PEM) with its key ID and issuer
  ID, from the same team as the identity. An Individual key does not work with `notarytool`, and the
  failure only shows up at submission.
- `create-dmg` 8.1.0 on `PATH` (`bun add -g create-dmg@8.1.0`, or `npm install --global
  create-dmg@8.1.0`). `scripts/package-dmg.sh` refuses any other version.
- `gh`, signed in with write access to `stephancill/stupid-simulator`.

## Making a release

1. **Version and notes.** Add a `## <version>` section to the top of `CHANGELOG.md` and put the same
   version in `VERSION`. The GitHub release notes come from that section
   (`scripts/release-notes.py`), followed by the README's requirements and limitations.
2. **Commit and push** to `main`, so the tag points at what was built:

   ```sh
   git commit -am "chore(release): prepare <version>" && git push origin main
   ```

3. **Build, sign, notarize, staple and package.** Start from a clean `build/`, and raise
   `ODH_BUILD_NUMBER` with every release (it becomes `CFBundleVersion`):

   ```sh
   rm -rf build
   ODH_SIGNING_IDENTITY="Developer ID Application: <Name> (<TEAMID>)" \
   ODH_ASC_KEY_ID=<key id> ODH_ASC_ISSUER_ID=<issuer id> ODH_ASC_KEY_PATH=<path to .p8> \
   ODH_BUILD_NUMBER=<n> scripts/sign-and-notarize.sh
   ```

   Run `swift test --package-path engine` first; the script does not. It builds the release app, signs
   inside out, notarizes and staples the app, packages the DMG,
   notarizes and staples the DMG, copies it to the fixed name, writes `SHA256SUMS`, and ends by
   printing what Gatekeeper and `stapler validate` make of both. Both notarizations must say
   `status: Accepted`; it takes a few minutes. Logs are saved under `build/notarization/`.

   If `guest/stupidsim-guest.m` changed since `guest/bin/stupidsim-guest` was last built, rebuild it
   on the Mac with `scripts/build-guest.sh` and commit it first.

4. **Check the artifacts** before publishing:

   ```sh
   cat build/SHA256SUMS
   spctl -a -t open --context context:primary-signature -vv build/StupidSimulator-<version>.dmg
   hdiutil attach -nobrowse -readonly build/StupidSimulator-<version>.dmg
   #   check "/Volumes/.../stupid simulator.app": the Info.plist version, and that
   #   Contents/MacOS/stupidsim --version prints <version>, then detach it
   ```

5. **Publish.** Tag, push the tag, and create the release with both DMGs and the checksums:

   ```sh
   python3 scripts/release-notes.py <version> > build/release-notes.md
   git tag -a v<version> -m "stupid simulator <version>" && git push origin v<version>
   gh release create v<version> --repo stephancill/stupid-simulator \
     --title "stupid simulator <version>" --notes-file build/release-notes.md \
     build/StupidSimulator-<version>.dmg build/StupidSimulator.dmg build/SHA256SUMS
   ```

   The README's download button fetches `StupidSimulator.dmg` from the latest release, so it needs
   no edit.

6. **Verify the download** the way a user gets it:

   ```sh
   curl -sSL -o /tmp/s.dmg https://github.com/stephancill/stupid-simulator/releases/latest/download/StupidSimulator.dmg
   shasum -a 256 /tmp/s.dmg    # must match SHA256SUMS
   spctl -a -t open --context context:primary-signature /tmp/s.dmg
   ```

7. **Install it** by copying `stupid simulator.app` from the DMG to `/Applications`, quitting any
   running copy first. The CLI link that **Install Command Line Tool** made keeps pointing at the new
   bundle.

## Releasing for Linux

The Linux command line has its own tag (`linux-v<version>`) and GitHub release, so neither platform
waits for the other. Both read the same `VERSION` and `CHANGELOG.md`; a version may come out for only
one of them. A Linux release is never marked latest, because the README's download button fetches the
Mac app from the latest release. Up to 0.8.12, the Linux package was attached to the Mac release.

1. Put the version and its changelog section on `main` (steps 1 and 2 above).
2. Run **Actions → Tag release** with platform `linux`, or push the tag `linux-v<version>`.
   `.github/workflows/release-linux.yml` builds the package (`scripts/build-linux.sh`, in
   `swift:6.2-noble`), checks its version and publishes it with its `.sha256`. It signs nothing, so
   there is nothing to approve.
3. **Upload the package to the runtime store**, as `packages/stupidsim-linux-x86_64.tar.gz`, and
   `linux/cloud-setup.sh` as `cloud-setup.sh` if it changed. This is what cloud setups install, not
   the GitHub release. Purge both addresses from Cloudflare's cache afterwards (zone `stupidtech.net`,
   Purge by URL): it serves a replaced file for up to 4 hours. If the release pins a new x86Sim, its
   warm parts must be in the store first (docs/runbooks/new-ios-version.md, step 1). Then check it:

   ```sh
   scripts/check-store.sh stupidsim-<version>-linux-x86_64.tar.gz
   ```

## The order that matters

- **Sign inside out.** Sparkle's nested XPC services, then `Autoupdate`, then `Updater.app`, then
  the framework, then the bundled command, then the app. `--deep` is for verification only, never for
  signing. `scripts/sign-app.sh` does this.
- **Staple the app before packaging.** The copy someone drags to Applications then carries its own
  ticket and passes Gatekeeper offline. The DMG is notarized and stapled separately.
- **Checksums last.** `scripts/checksums.sh` refuses DMGs that are not stapled, because stapling
  changes the bytes.
- **Sign the update last**, once updates are on: the feed signature covers the exact bytes people
  download, so `scripts/appcast.sh` runs after everything else and refuses an unstapled artifact.

## Reading a notarization log

The log is saved for every submission under `build/notarization/`, including accepted ones.
`notarytool submit` reports `Accepted`, `Invalid` or `Rejected`; for anything but `Accepted`, the log
is the only thing that says why.

```sh
xcrun notarytool log <submission-id> --key <p8> --key-id <key-id> --issuer <issuer-id>
```

`issues` is the part that matters; each entry names a `path`, a `severity` and a `message`:

| Message | What it means |
|---|---|
| `The signature of the binary is invalid` | Something was modified after signing, or signed in the wrong order. |
| `The executable does not have the hardened runtime enabled` | A nested binary was missed. Check each one on its own, not with `--deep`. |
| `The signature does not include a secure timestamp` | Signed without `--timestamp`, usually offline. |
| `The binary is not signed with a valid Developer ID certificate` | An Apple Development identity was used. |

`status: Accepted` with a non-empty `issues` list is worth reading: those are warnings that become
failures in a later macOS.

## When a release fails midway

- **Before `gh release create`**, nothing outside this machine has changed. Fix it and run step 3
  again from a clean `build/`.
- **The tag or release exists but the artifacts are wrong**, and nobody can have downloaded it yet:
  delete both and publish again.

  ```sh
  gh release delete v<version> --yes --repo stephancill/stupid-simulator
  git push --delete origin v<version> && git tag -d v<version>
  ```

- **Notarization is stuck in progress.** It can take minutes or hours; `notarytool history` shows
  where it is. Do not resubmit the same bytes.
- **A published version is broken.** Release a fixed version instead of reusing the number. Mark the
  bad one as a pre-release, or delete it, so nobody new downloads it.

## Releasing the Mac app from GitHub Actions

`.github/workflows/release.yml` does steps 3 to 6 on GitHub, modelled on stupid-ios-dev's release
workflow. After step 2, push the tag and it runs:

```sh
git tag -a v<version> -m "stupid simulator <version>" && git push origin v<version>
```

- **version** reads `VERSION`, fails if the tag is not `v<version>` or `CHANGELOG.md` has no
  `## <version>` section.
- **macos** (runner `xcode-27`) runs the unit tests, builds the app, then asks stupid vault for a
  Developer ID release session (`scripts/vault-session.sh`) and waits up to 5 hours 15 minutes
  (as long as a GitHub-hosted job allows, the vault itself keeps a request for 6 hours) for you to
  approve it in the vault app. Once approved, `scripts/sign-and-notarize.sh` runs with
  `ODH_SIGNER=vault`: `vault-codesign` signs, notarizes and staples through the session, and
  `xcrun stapler validate` checks each ticket. The session is
  closed at the end of the job whatever happened.
- **publish** checks every checksum, creates the release with the same three assets as a local
  release, and checks that the latest `StupidSimulator.dmg` download matches `SHA256SUMS`.

**To release without pushing a tag yourself**, run **Actions → Tag release → Run workflow**, or
`gh workflow run tag-release.yml -f platform=mac` (`linux`, or `both`), once `VERSION` and the changelog
section are on `main`. It tags the head of `main` (or the commit given) for the platform, and starts
its release on that tag with `publish` ticked. If starting it fails after the tag is pushed, run
`gh workflow run release.yml --ref v<version> -f publish=true`.

Run Release by hand (**Actions → Release → Run workflow**) for a dry run that builds everything and
keeps the artifacts without publishing. Pick a `v*` tag, not `main`: the vault refuses to sign for
`main` without a policy for it (below).

The build number is `git rev-list --count HEAD`. Use the same for a local release, so the two never
go backwards against each other.

No signing key or App Store Connect key is stored in GitHub. stupid vault holds both, and the job
proves who it is with its GitHub OIDC token. It needs, once, in the vault app:

1. **Accounts → apple-developer-id**: the team ID, an App Store Connect team key (the release key
   works; the Developer role can notarize) and the Developer ID Application private key as PKCS#8
   PEM. The form finds the matching certificate in App Store Connect.
2. **Releases → Add policy**: repository `stephancill/stupid-simulator`, workflow file
   `.github/workflows/release.yml`, kind **Developer ID**, ref `refs/tags/v*` (tag pushes), bundle
   `net.stupidtech.stupidsimulator`. Confirm it with your passkey. A manual run from `main` needs a
   second policy with ref `refs/heads/main`.

Then approve each run's session when the vault notifies you. `vault-codesign` (the vault repository's
`tools/vault-codesign`) is built on the runner from the vault's `main`, or the revision in the
repository variable `VAULT_CODESIGN_REV`, and cached per revision.

Updates are off, so it signs no update feed. Turning them on means adding the Sparkle key as a
secret and `appcast.xml` to the published assets.
