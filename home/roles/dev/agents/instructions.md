# Workflow

- When sessions get long (3+ tasks or context compression), suggest checkpointing and starting
  fresh.
- Before declaring your work done:
  - Simplify - code, documentation, etc.
  - Verify - run tests, check types, lint. Always verify yourself if the CI succeeds.
- Update the existing documentation after every substantial change done.
- Never `cd` in a Bash command: it moves the session's working directory for every later command.
  Use absolute paths and `git -C <dir>` instead.

# Conversation

- When reporting information to me, be extremely concise and sacrifice grammar for the sake of
  concision.

# Documentation

- Before writing documentation (README.md, AGENTS.md, CLAUDE.md, doc-hub, etc.), always verify
  claims by checking the actual code, config, or relevant source. If an external resource exists for
  a topic, reference it explicitly rather than inlining details that may go stale.
- Keep it short, concise and concentrate on what the reader would want to learn.
- Structure beats prose: diagrams and tables cut complexity the text would otherwise describe. Pick
  by the shape of the content - decision path -> Mermaid flowchart or a nested bullet tree;
  overlapping sets -> Venn or a membership table; parts, layers, boundaries -> component diagram;
  conditions and outcomes -> truth or comparison table.
- Diagrams inline in the Markdown (Mermaid fenced blocks), not attached images: they diff, review
  and re-render with the text.
- One diagram per concept. The diagram shows what, the prose explains why.
- No temporal markers (NEW, Phase 2, Week 1). No hyperbole (enterprise-grade, robust, powerful).
- Factual, technical, present tense, imperative mood.

# Coding

- Read project files before making changes
- Find root cause before fixing bugs — don't apply random fixes
- Never suppress warnings in your code suggestions, fix them instead.
- Always refactor to prevent code duplication in your code suggestions.
- Always verify that no new linting issues are introduced in your changes.
- Always use static imports of methods when unambiguous and self-explaining.
- Keep code comments concise and to a single line whenever possible.

# Wiki

`/wiki` maintains my knowledge base (L2) at the `wiki_path` in its `llm-wiki.yml`.

- The wiki root lives outside any project tree. Get it from the `Wiki root:` line in the `/wiki`
  command's own definition — never glob or find for `llm-wiki.yml`, and never assume the wiki sits
  next to the repos.
- Before a web search or repo-wide grep about my projects, business processes, decisions or infra,
  check the page names and routing lines injected at session start. One covers the question ->
  answer via `/wiki query <question>` (reads the hub index and at most 3 pages, logs the hit) before
  reaching for external sources.
- Nothing matches -> research normally, then capture what is worth keeping (below).
- Capture durable learnings as they happen: a decision and its rationale, an architecture or ops
  fact, a domain rule, a dead end worth not repeating. Append ONE line per learning to
  `Wiki/Reference/Ingest-Inbox` —
  `<ISO date> -- <Wiki/Namespace target or ?> -- <fact> -- src: <repo / MR / URL / session>` — and
  keep working. Do not run a full `/wiki ingest` mid-task; it rewrites 5-15 pages and derails the
  task.
- Nothing durable came out of a session -> capture nothing. An inbox of trivia is worse than an
  empty one.
- Drain deliberately: `/wiki ingest inbox` turns pending lines into pages, then clears them. Offer
  it when a task is finished, never in the middle.
- Quick rules and gotchas belong in memory (L1), deep knowledge in the wiki (L2). Never put
  credentials in the wiki — it is git-tracked.
- Never `cd` into the wiki directory, not even inside a `/wiki` run: it moves the session's working
  directory away from the project. Reach wiki content through `/wiki query`; for file or git access
  use absolute paths and `git -C <wiki_path>`.

# Git

- Before changing code, check for a stale branch: `git fetch origin` (and `upstream` if present).
  Base = the default branch of `upstream` for forks, else of `origin`
  (`git symbolic-ref --short refs/remotes/<remote>/HEAD`; refresh with
  `git remote set-head <remote> -a`).
  - Behind `@{u}` → `git pull --ff-only`.
  - Unpushed feature branch (no `@{u}`) behind base, clean tree → `git rebase <base>`; abort on
    conflict.
  - Pushed feature branch behind base, dirty tree blocking a rebase, diverged from `@{u}`, detached
    HEAD, conflict or failed fetch → ask first.
- Amend a previous commit for small follow-up fixes on the same branch.
- Never push a worktree's throwaway branch name (`worktree-wtN`, `wip`, `tmp`). Rename it to the
  repo's convention — usually `feat/<issue>-<slug>` / `fix/<issue>-<slug>` — with `git branch -m`
  **before the first push**: the name is what every reviewer sees, and GitLab cannot change an open
  MR's source branch, so fixing it later means closing and reopening the MR. Renaming keeps the
  worktree checked out, and the branch then survives `git worktree remove`, which deletes only
  `worktree-*` branches.
