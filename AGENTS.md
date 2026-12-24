# PR List contributor guide

This directory is the root of PR List, a native Swift 6 and SwiftUI macOS app. Prefer project-specific instructions here for this target. Keep the app compatible with macOS 14, Apple silicon and Intel.

## Start with the user’s outcome

- Read the relevant implementation, tests and README before changing behavior. Preserve unrelated work, including changes in the parent repository.
- Keep each change focused on one outcome. When several features are requested, identify what can be verified independently. Flag large changes and explain how to review them.
- Consult the advisor before a large plan, when the same error repeats, and before finishing a long task. The advisor reviews. The main session writes the code and resolves findings with evidence.
- Use the workflow-doc-generator subagent for edits to generated workflow documentation or its visualization.
- Report what you verified, where you verified it and any remaining gaps. Distinguish a local build, an installed app and a published release.

## Where changes belong

| Path | Responsibility |
| --- | --- |
| `Sources/App/` | SwiftUI views, AppKit integration, application lifecycle, account controls, notifications and menu bar |
| `Sources/Core/` | GitHub queries, domain types, sorting, filters, preferences, refresh timing and release verification |
| `Sources/Assets.xcassets/` and `Sources/AppIcon.icon/` | Sidebar, menu bar and Dock artwork |
| `Tests/` | Swift Testing fixtures and integration checks |
| `Tools/Publish.swift` | Local release signing and staging |
| `PR List.xcodeproj` and `Makefile` | App target, platform settings and reproducible build commands |

The Xcode target includes the synchronized `Sources` directory. Swift Package Manager builds the core and tests. Keep private tools and fixtures outside `Sources`. Keep build outputs, local state and secrets out of version control.

## Swift and interface conventions

- Follow nearby Swift code. Use two-space indentation, descriptive names, small functions and focused files, ideally under 200 lines. Prefer value types for data and enums for finite states.
- Keep observable UI state on the main actor. Use structured concurrency, isolate blocking work and handle cancellation. Preserve one app-wide refresh loop and prevent overlapping requests.
- Reuse the palette and controls in `Style.swift`. Keep the light appearance, keyboard commands, accessibility labels, Reduce Motion behavior and clear empty, busy and error states.
- Keep the same definition of personal and team PRs in the inbox, menu and alerts. Sort and filter before pagination. Preserve the existing user’s settings when adding new preferences.
- Surface actionable errors. Use tests for edge cases and keep log output free of private PR content and credentials.

## GitHub and release boundaries

- Use the local GitHub CLI on github.com. Keep credentials out of preferences, logs, process arguments and release archives. Use argument arrays and validated GitHub URLs for external commands.
- Preserve login checks and per-account state. Approvals require explicit confirmation, a fresh read and the selected head commit. Never approve a real PR or run a live Claude review as a test.
- Use fixtures by default. Live tests must be read-only. Keep notification text free of private PR titles and bodies.
- Verify release signatures and archive integrity before extraction. Check the app identity, build, minimum OS, public key and code signature before replacement. Exercise rollback in disposable folders.
- Keep the signing key outside this repository. Never print it or regenerate the existing publisher identity during a normal build. Keep both Xcode build configurations in sync.
- Publish externally only when requested. Install only the verified app and preserve user data.

## Lint, test and deliver

Run commands from the project root with Xcode 26 or newer selected.

```sh
xcrun swift-format format --in-place Sources/App/Example.swift  # Replace with changed files
make lint
make test
make package
```

`make lint` runs strict Swift formatting checks for Sources, Tests and Tools and validates the Xcode project file. Fix new diagnostics at their source. Avoid unrelated reformatting. Use `swift test --filter <testName>` for a focused check. Run `PR_LIST_LIVE=1 swift test` when verifying GitHub reads against an authorized account.

For UI work, launch the built app and verify the changed path. Check reopening after closing the last window for lifecycle changes. For distribution, check the extracted ZIP, code signature and both architectures. Use `make release` only for a new signed build. Update the README when commands or user-facing behavior change.
