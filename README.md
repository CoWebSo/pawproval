<div align="center">

<img src="docs/icon.svg" width="160" alt="A ginger cat looking up at a red stamp with a paw print">

# Pawproval

A Mac menu bar app that tells you when a GitHub deployment is waiting for your approval.

[![Tests](https://github.com/CoWebSo/pawproval/actions/workflows/test.yml/badge.svg?branch=main)](https://github.com/CoWebSo/pawproval/actions/workflows/test.yml)
[![Release](https://github.com/CoWebSo/pawproval/actions/workflows/release.yml/badge.svg)](https://github.com/CoWebSo/pawproval/actions/workflows/release.yml)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/panel-dark.png">
  <img src="docs/panel-light.png" width="420" alt="The panel lists a release waiting for approval and a deployment that is stuck">
</picture>

</div>

Pawproval checks every repository you have access to and lists two things:

- **Approvals:** runs waiting at an environment you can approve.
- **Stuck runs:** runs with a job that hasn't been picked up by a runner for 10 minutes.

You get a notification for each new entry. Clicking an entry opens the run on GitHub, where you approve it.

| In the menu bar | |
|:-:|---|
| <img src="docs/paw.svg" width="36" alt="A paw print"> | Nothing is waiting |
| <img src="docs/paw-waiting.svg" width="36" alt="A stamp with a paw print"> | Something is waiting; the number next to it says how many |
| <img src="docs/paw-update.svg" width="36" alt="A paw print with an arrow"> | A new version is available |
| <img src="docs/paw-offline.svg" width="36" alt="A crossed-out paw print"> | GitHub can't be read, open the panel to see why |

## Install

You need a Mac with Apple silicon, macOS 15 or later, and the [GitHub CLI](https://cli.github.com):

```bash
brew install gh
gh auth login
```

Then install the latest release:

```bash
gh repo clone CoWebSo/pawproval
pawproval/mac/build.sh latest
```

The app is installed to `~/Applications` and starts at login. You can turn that off in the panel.

You can also download `Pawproval.zip` from the [releases](https://github.com/CoWebSo/pawproval/releases). The app isn't notarised by Apple, so macOS blocks the first launch of a downloaded copy. Allow it in System Settings under Privacy & Security.

New versions show up in the panel and are installed with one click. Pawproval checks for them once an hour, or when you click the version number. It installs only what was signed with the project's own key. To uninstall, quit the app and delete it.

## Privacy and access

Pawproval uses the token of the GitHub CLI. The token is kept in memory and only sent to GitHub, and there is no other server involved.

That token can usually do more than read. Pawproval only sends GET requests; you can check that in [`GitHub.swift`](mac/Sources/GitHub.swift), which contains every API call.

Repositories are checked once a minute, and every 20 seconds while they have open runs. If the hourly rate limit is running low, Pawproval checks every 5 minutes.

## Development

You need Xcode. There are no dependencies.

```bash
mac/build.sh        # build, install and start
mac/build.sh test   # run the tests
```

Releases are built by the [Release workflow](.github/workflows/release.yml), which is started by hand with a version number. It needs an environment named `release` on GitHub, limited to the branch `main`, with the secret `RELEASE_KEY`: the private half of [`release-key.pub`](mac/release-key.pub). Without that key no installed Pawproval accepts an update, so keep a copy of it in a safe place.

This is a small side project. Issues and pull requests are welcome, but it may take a while until you get an answer.

## Licence

[MIT](LICENSE). The icons in the panel are [Octicons](https://github.com/primer/octicons), also under the [MIT licence](docs/OCTICONS-LICENSE).

Pawproval is not affiliated with GitHub.
