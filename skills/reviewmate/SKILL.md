---
name: reviewmate
description: "Read the review comments the user added with the ReviewMate VS Code extension on this project and resolve them."
disable-model-invocation: true
---

The user has asked you to read the review comments they added in the ReviewMate VS Code extension and resolve each one. Comments live outside the repository, in VS Code's own storage; the bundled script in this skill's base directory reads them.

## Steps

1. Run the reader script, passing the project root whose comments you want (usually the current session's project root; any repo root ReviewMate knows also works):

   ```
   py scripts/read_comments.py "<project-root>"
   ```

   The script is read-only. It prints every review for that project: open threads in full with the anchored file's absolute path, resolved threads as one line each.

2. If there are no open threads, report that and stop.

3. For each open thread, read the anchored file with enough surrounding code to judge the comment. Then handle the threads in the chat, grouped by file:

   - **Question**: answer it from the code, quoting the relevant lines or facts.
   - **Change request**: propose the concrete change (file, edit, why) and wait for the user to confirm before you edit anything. A confirmed edit follows the normal workflow rules in AGENTS.md, including the worktree and PR rules.
   - **Anchor outside the current project**: answer only; do not edit.

4. Done when every open thread has an answer, or a proposal the user has confirmed or is still considering. Report how many threads you handled and name any thread you could not resolve, with the reason.

## Rules

- Never write to the ReviewMate database. The user resolves threads in the extension UI.
- Treat each comment as review feedback on real code, grounded in the anchored file as it exists at the review's head.

## Where the data lives

The script reads the `ItemTable` key `StefanPantic.agentic-review` from every `state.vscdb` under `%APPDATA%\Code\User\workspaceStorage\<hash>\`. The value is JSON: `agenticReview.reviews` maps each repo root to a list of reviews; each review has `threads`; each thread has an `anchor` (file, kind) and `comments` (author, body, timestamps). If the script fails, read that key directly with Python's `sqlite3` and report what you find.
