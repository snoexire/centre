# Centre (instructions for Codex)

Read handoff.md first. It has the project setup, layout, build/test command and working rules.

## Rules
- Work on the task in tasks/next.md. Do only what it says; if something is unclear, stop and ask.
- Commit and push only when asked.
- Payments database must stay local: ModelConfiguration(cloudKitDatabase: .none).
- Apple system font only, solid backgrounds (no gradients), build on the existing layout.
- Pure data types are nonisolated; import every module you use.
- Xcode may be open on the same files and can overwrite edits with an older buffer. Prefer working on your own git branch.
- Do not edit handoff.md, CLAUDE.md or anything in .claude/. Claude owns those.

## When you finish
Run the build and tests:
xcodebuild -project Centre.xcodeproj -scheme Centre -destination 'platform=iOS Simulator,name=iPhone 18 Pro Max' test
Then write a short report at the bottom of tasks/next.md under "## Codex report": files changed, what you did, test result, anything you were unsure about.
