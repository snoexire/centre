# Centre

Read handoff.md first. It has the project setup, layout, build/test command and working rules. Full product docs are in Docs/Centre.md.

## Delegation (keep the main chat small)
- Finding code or understanding structure -> use the **explorer** agent, don't read many files yourself.
- Building or running tests -> use the **build-runner** agent. Never read build logs or test output yourself.
- Ask subagents for short summaries, never raw output.
- Do the hard thinking yourself: architecture, CloudKit/sync design, tricky bugs, decisions.

## Working rules
- Commit and push only when asked (details in handoff.md).
- Xcode can overwrite edits with an older buffer; re-read a file if an edit seems to have vanished.
- Before a session ends, the user runs /wrap, which updates handoff.md.
- Keep this file short; put workflow-specific instructions in skills or handoff.md.

## Working with Codex
Codex (ChatGPT Pro) also works on this repo, from AGENTS.md. Claude plans, Codex builds.
- /plan-task writes the brief to tasks/next.md; the user then tells Codex "do tasks/next.md".
- The **codex-prompt** agent (Sonnet) gives the exact prompt to paste into Codex, with the branch name.
- Codex works on its own git branch. Don't edit the same files at the same time.
- The **task-router** agent (Haiku) says whether a task should go to Codex or Claude.
- Before any code task, run task-router first, tell the user its verdict, and wait for them to choose Claude or Codex before editing.
- The **commit-organizer** agent (Sonnet) splits Codex and Claude changes into separate commits, only when the user asks to commit. It never pushes.
- When Codex is done, read its "Codex report" in tasks/next.md and review the diff (git diff). Treat its output as claims to verify, then run build-runner.
