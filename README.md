<h1 align="center"><img src="docs/banner.svg" width="100%" alt="PR List" /></h1>

**PR List** is a native macOS inbox for GitHub pull requests. See what needs your review, follow your teams and check CI from one window. The pixel octopus in your menu bar keeps track of new work even when the window is closed.

[Install](#install) · [Use PR List](#use-pr-list) · [Review with Claude](#review-with-claude) · [Update](#update) · [Compile](#compile) · [Test](#test) · [Share a release](#share-a-release)

## Install

You need **macOS 14 or later** on Apple silicon or Intel, plus [GitHub CLI](https://cli.github.com/). If you use Homebrew, run `brew install gh`.

1. Unzip `PR-List-macOS.zip` from the person who shared it with you.
2. Move **PR List.app** to **Applications** and open it. Keep the entire bundle together.
3. PR List picks up the active GitHub CLI account on github.com. Otherwise, select **Sign in with GitHub**, complete the browser flow from Terminal, and return to PR List.
4. Select repositories, teams and organizations. Choose **View pull requests**.
5. Allow notifications when macOS asks if you want personal alerts.

This build is signed locally and has no Apple notarization. Verify the source before opening a downloaded copy. See [Apple’s guidance for downloaded apps](https://support.apple.com/en-us/102445). You can also [build it locally](#compile).

## Use PR List

| I want to | Where to go |
| --- | --- |
| See personal requests, assignments and @mentions | **For me** |
| See review requests for selected teams | **My teams** |
| Open a recent PR without first opening the window | Click the menu bar octopus, then a PR |
| Manage the GitHub account, avatar or sources | Click **…** by your name or press **⌘,** |
| Check GitHub now | Press **⌘R** |
| Review a change | Click a row for details or open GitHub from the row |
| [Set up Claude reviews](#review-with-claude) | Open **Settings → Claude reviews** |
| Clear a PR from the inbox | Dismiss it locally. Restore it in **Dismissed** or wait for a new commit |

**Settings → Manage sources** combines selected repositories with every visible repository in selected organizations. Teams add review requests across repositories. The personal option includes direct reviews, assignments and [mentions found by GitHub](https://docs.github.com/en/search-github/searching-on-github/searching-issues-and-pull-requests), including comments. Suggested sources include accessible TodayTix repositories named `portal`, `web-monorepo`, `platform`, `venue-ui`, `calendar`, `calendar-ui` or `tt-react-calendar`. You can replace those suggestions. Project filters may need `read:project`. GitHub search limits each source to 1,000 results.

Click a header to sort and click again to reverse the order. Filters and sorting apply across all pages. The footer offers 10, 15, 25, 50 or 100 rows. **All activity** includes up to 100 recent merges and closures observed during the current session.

**Approve** asks you to confirm the account and commit, then checks both again before submitting. If GitHub doesn’t confirm an approval, check the PR before retrying.

### Review with Claude

After connecting GitHub, press **⌘,** or click **…** beside your name, then choose **Claude reviews**. PR List saves these settings separately for each GitHub account.

| Setting | Default | How to customize it |
| --- | --- | --- |
| **Claude folder** | `~/.claude` | Choose a [configuration folder](https://code.claude.com/docs/en/env-vars) from **Detected**, browse with the folder button or type a path such as `~/.claude-work`. Changing folders refreshes the skill list. |
| **Claude executable** | **Automatic** prefers `~/.local/bin/claude` | Check the path shown below the field. To use another installation, choose **Detected**, browse to the `claude` file or type its path, such as `/opt/homebrew/bin/claude`. |
| **Review skill** | **Automatic** prefers `/vistack:review-pr`, then a standalone personal `/review-pr` | Open **Installed skills** and choose **Personal** or a plugin name. You can also type one [skill name](https://code.claude.com/docs/en/skills), such as `/my-plugin:review`. PR List adds the PR URL for you. |

To load a local plugin directly, set **Claude folder** to the directory containing `.claude-plugin/plugin.json`, for example `~/.claude/plugins/marketplaces/vistack`. PR List loads that plugin with your default Claude profile. It leaves your Claude configuration files unchanged.

#### Verify viStack before starting a review

1. Keep **Claude folder** at `~/.claude` and confirm that **Claude executable** shows the installation you use in Terminal.
2. Choose `/vistack:review-pr` from **Installed skills**. If you just installed or enabled the plugin, click **Rescan** first.
3. Click **Check plugin**. Look for `Claude found /vistack:review-pr.` This checks the selected executable without sending a PR or starting a review. Standalone personal skills skip this check.
4. Click **Save**. When you’re ready, open a PR and choose **Review with Claude**. macOS may ask for permission to open Terminal. The selected skill can post comments on GitHub.

**If Claude reports `Unknown skill: vistack:review-pr`**, the `/review-pr` shortcut may be present even when the selected executable can’t load viStack. Confirm that viStack is enabled in the selected profile. If you have both Homebrew and native installations, try `~/.local/bin/claude` and run **Check plugin** again.

To reset all three fields, click **Restore defaults**, then **Save**.

### Notifications and refresh timing

The octopus lists up to four recent PRs per folder. Select the folder name for the complete list. Close the window to keep PR List running in the menu bar. **Quit PR List** stops checks.

The first successful sync and a change of sources establish a quiet baseline. New personal PRs trigger a local macOS notification, grouped per refresh. Click the alert for the PR or the **For me** folder. Private titles and descriptions stay out of notification text. Edits, restored rows and team-only requests stay quiet. If alerts are off, check **PR List → Settings → Notifications** and **System Settings → Notifications → PR List**.

**Automatic** checks 30 seconds after a sync while active, every minute in the background, and on return after at least five seconds. Choose a fixed interval between 15 seconds and 15 minutes in Settings. The green dot pulses during a refresh. Network time, Mac sleep and GitHub indexing can delay alerts. Failed checks back off and flag stale results.

### Accounts and local data

**Add account** starts GitHub login. **Refresh account** reloads the active user. **Switch account** appears when another authenticated account is available and also changes GitHub CLI on this Mac. GitHub CLI manages credentials. PR List uses the local login independently of any ChatGPT connector.

PR List stores source selections, dismissals, alert preferences, personal PR IDs, refresh timing, Claude review settings and an optional avatar thumbnail per login. Page size and the software update source apply across accounts. **Use initials** removes the local photo. PR List stores no GitHub tokens or PR bodies. No localhost server or database is required.

## Update

**Versions before 1.2** need one manual update. Quit PR List and replace the entire app in Applications with the newer bundle. Your account preferences stay on the Mac.

1. Choose **PR List → Check for Updates…**. You can also use Settings or the menu bar octopus.
2. The default folder is `~/Library/Application Support/PR List/Updates`. To use a shared release, choose the folder containing `update.json` and `PR-List-macOS.zip`, or enter its HTTPS address and choose **Check now**. A successful check saves the source.
3. Choose **Install & Relaunch** when a newer compatible build is offered.

There is no public feed configured. A publisher must make the two release files available to other Macs. The updater checks the publisher signature, ZIP checksum, bundle identity, build, minimum macOS version and code signature before replacing the app. If macOS reports a launch failure, the updater restores the previous copy. This check ends when macOS confirms launch. An update needs a writable installation folder.

## Compile

Use Xcode 26 or newer with Swift 6 and the macOS SDK. From the project root, open `PR List.xcodeproj` and run the **PR List** scheme, or use Make.

```sh
make build       # Release app for this Mac in dist/PR List.app
make run         # Build and open the local copy
make package     # Apple silicon and Intel app plus dist/PR-List-macOS.zip
make install     # Quit PR List first, then install in /Applications
```

For a per-user installation, use `make install INSTALL_DIR="$HOME/Applications"`. The executable is inside `PR List.app/Contents/MacOS/PR List`. Distribute the ZIP so the icons and update verification key travel with the executable.

## Test

```sh
make lint
make test
swift test --filter signedUpdateAndLaunchRollback
swift test --filter claude
PR_LIST_LIVE=1 swift test    # Optional read-only queries with the active GitHub account
```

The default tests use fixtures. Claude tests use a temporary profile and a stand-in executable so they never submit a review. The updater test builds and signs disposable app bundles, exercises replacement and a simulated launch failure, then removes the fixtures. It leaves Applications alone. The live check needs network access and an authenticated GitHub CLI account.

## Share a release

For a one-time install, send **`dist/PR-List-macOS.zip`** from `make package`. Each recipient signs into GitHub independently.

For an update to an existing installation, use the original publisher’s Mac.

1. Increase `CURRENT_PROJECT_VERSION` in both Xcode configurations. Set `MARKETING_VERSION` to the user-facing version.
2. Run `make lint`, `make test`, then `make release`. This builds the universal ZIP, signs the manifest and writes both files to `dist/updates/` and the default local updates folder.
3. Share that folder or host its two files at a stable HTTPS location. Upload the ZIP first and the manifest last. The command makes no network publication.

Keep `~/Library/Application Support/PR List/Signing/ed25519.key` private and backed up securely. The app contains only `Sources/UpdateKey.txt`, its public counterpart. A new key cannot update copies that trust the previous key. **Only for an independent fork**, remove the copied public key from the fork and run `make signing-key` in a fresh publisher environment before the first build. Normal builds and tests need no private key.

See [AGENTS.md](AGENTS.md) and [CLAUDE.md](CLAUDE.md) for contributor guidance.
