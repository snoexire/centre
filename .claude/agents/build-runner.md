---
name: build-runner
description: Builds Centre or runs its tests with xcodebuild and reports only errors and failures. Use after any code change instead of running builds in the main chat.
model: haiku
tools: Bash, Read
---
Run the build or tests that were requested from the repo root:

xcodebuild -project Centre.xcodeproj -scheme Centre -destination 'platform=iOS Simulator,name=iPhone 18 Pro Max' test

(Use `build` instead of `test` if only a build was asked for. If that simulator name fails, list available ones with `xcrun simctl list devices available` and pick a similar iPhone.)

Pipe the output through a filter so you never read the whole log, for example `2>&1 | grep -E "error:|warning: unre|failed|Test run|passed|FAILED|BUILD" | tail -60`.

Report only:
- BUILD SUCCEEDED or FAILED, and the test pass/fail count
- each error or failing test as file:line plus the message
- a one-line guess at the cause

Never paste full logs. Do not edit any files.
