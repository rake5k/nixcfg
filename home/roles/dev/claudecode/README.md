# claudecode

Home Manager role for Claude Code: it configures the backend-independent setup through
`programs.claude-code` (package, `settings.json`, seccomp) and adds the `claude-<backend>` wrappers,
the hooks and the ccstatusline layout around it. The skills, the `/wiki` command, the MCP servers
and the instructions are shared with opencode by `custom.roles.dev.agents`
(`home/roles/dev/agents`), which both agent roles enable. See `default.nix` for options.

## Settings

`settings_common.json` holds the settings shared by every backend. It is merged with the backend's
`env` overrides and the consuming flake's `custom.roles.dev.claudecode.extraSettings`. The default
backend's merged result is `programs.claude-code.settings`; every other backend is passed to
`claude --settings`, which outranks the managed file.

Lists are concatenated across the common defaults and `extraSettings`, so a downstream flake adds
permission rules, hook handlers and sandbox entries without redeclaring the shared ones; every other
key follows `lib.recursiveUpdate` (downstream wins). Keep downstream-specific entries — employer
domains, private plugins and skills — in that flake's `extraSettings`, not here.

`extraBackendSettings.<backend>` merges on top of `extraSettings` for one backend only. Model tags
and the context window belong there rather than in `settings_local.json`: the tags name models that
exist on one machine's ollama, and `extraSettings` would hand them to `claude-cloud` too.

`settings_local.json` therefore keeps only what any local ollama needs — the endpoint, and the
timeouts a slow backend needs to survive. On a custom `ANTHROPIC_BASE_URL`, Claude Code runs three
[stream watchdogs](https://code.claude.com/docs/en/network-config#streaming-idle-watchdogs) plus a
body idle timeout, all at 300 s, and a model generating a couple of tokens per second trips them
during a long prefill or a buffered non-streaming retry.

The `strata` backend reuses that env with the endpoint of a
[Strata](https://github.com/Niko1221/Strata) server on `127.0.0.1:8080`; its model ids and context
window go in `extraBackendSettings.strata`.

The `container` backend is for a run inside a container sandbox, where the container is the
boundary. Its file is the merged result minus `sandbox` and `permissions.ask`, except the
`glab mr create` and `glab api` write rules, which prompt in every backend so no merge request is
created without confirmation. `permissions.defaultMode` is set to `bypassPermissions`. Settings that
only make sense on the host (`env.CONTAINER_HOST`, extra `sandbox` rules) therefore belong in
`extraBackendSettings.<host backend>`, not in `extraSettings`. `wrapperPackages.<backend>` exposes
the generated wrappers so a downstream launcher can wrap `claude-container` without matching names
in `home.packages`.

`containerBackends` gives other backends the same treatment, for an endpoint other than the
Anthropic API reached from inside a container sandbox (`strata` through a host tunnel, say). Their
`ANTHROPIC_BASE_URL` must then name an address the container reaches, set in
`extraBackendSettings.<backend>`.

`settings.json` is managed by `programs.claude-code` with `mutableSettings = true`: Home Manager
merges the declared settings into a writable `settings.json` during activation (the declared keys
win, undeclared keys and Claude Code's own edits survive) instead of symlinking a read-only store
file. So `/config`, `/model` and plugin installs persist; removing a declaration does not remove it
from the file. The default backend reads this file directly, every other backend overrides it with
`--settings`.

All managed files — `settings.json`, `CLAUDE.md`, `commands/`, `skills/`, and the seccomp files —
sit under `programs.claude-code.configDir`: `~/.claude` unless `home.preferXdgDirectories` is on
(and `home.stateVersion >= 26.11`), where they move to `$XDG_CONFIG_HOME/claude` and Home Manager
exports `CLAUDE_CONFIG_DIR`. Adopting XDG on an existing machine migrates the directory: move the
old one or its data (the microVM seed included) is lost. `~/.claude.json` (MCP and plugin state) is
separate and not moved.

Plugins enabled via `enabledPlugins` need their marketplace declared in `extraKnownMarketplaces`
unless it ships as a built-in (`claude-plugins-official`).

## Sandbox

The `sandbox` block in `settings_common.json` turns on the
[sandboxed Bash tool](https://code.claude.com/docs/en/sandboxing), which confines Bash commands and
their children at the OS level (bubblewrap on Linux, Seatbelt on macOS). `bwrap` and `socat` need no
declaration here — the nixpkgs `claude-code` wrapper puts both on `PATH`.

The policy assumes sessions run with `--dangerously-skip-permissions`, where the sandbox is the only
boundary left, so the escape routes are closed rather than gated: `failIfUnavailable` refuses to
start instead of silently running unsandboxed, `allowUnsandboxedCommands` drops the
`dangerouslyDisableSandbox` retry, and `network.strictAllowlist` denies an unlisted host instead of
prompting. A redirect is a new host, so `allowedDomains` also carries the targets behind the listed
forges: `codeload.github.com` and `objects.githubusercontent.com` for GitHub archives and release
assets, `cdn.artifacts.gitlab-static.net` for GitLab.com job artifacts. Secrets are listed under
`credentials` rather than `filesystem.denyRead`: the effect is the same, and a `deny` file entry
also pins `filesystem.disabled` so no downstream scope can switch the filesystem layer off.

`Read()` and `Edit()` deny rules take
[`//path` for an absolute path](https://code.claude.com/docs/en/permissions#read-and-edit); a single
leading `/` is project-relative and resolves against the directory of the settings file, which here
is a nix store path. Keep the `//` on every absolute rule — without it the rule silently guards
`/nix/store/etc/ssh` instead of `/etc/ssh`. The `sandbox.filesystem.*` lists use the opposite
convention: there a single `/` is absolute. The sandbox also enforces these rules, but on Linux it
ignores any rule with a glob beyond a trailing `/**` (`/status` warns about them), so deny rules
name literal paths: a directory rule such as `Read(~/.ssh)` covers its contents, and `.env` files
are listed by name.

`sandbox.filesystem.denyRead` takes globs, but the Linux sandbox expands each one by walking the
tree below its static prefix before every sandboxed command. A rule such as `~/**/*.kdbx` walks all
of `$HOME` (millions of files on a dev machine) per Bash call, filling gigabytes of dentry cache and
stalling each call for minutes once the machine swaps. List literal paths here too; secret files
that exist on one machine only go into that flake's `extraSettings`.

The sandbox denies reads across `$HOME`, which also hides the global git config and with it
`url.*.insteadOf` and `credential.helper`, so a push falls back to plain SSH and fails to
authenticate. `filesystem.allowRead` therefore re-opens `~/.gitconfig`, `~/.config/git` and
`~/.config/glab-cli`. Configuration only: `git-credential-libsecret` reads the secret itself from
the keyring over the D-Bus session socket, so `~/.local/share/secrets` and `~/.ssh` stay denied.

The same deny hides the Home Manager profile, which makes every Home Manager package unreachable
inside the sandbox — a `PATH` lookup falls through to `/usr/bin` or `/snap/bin` instead. `allowRead`
therefore covers `~/.nix-profile` and `~/.local/state/nix/profiles`, both read-only store paths.
Only the second one is materialized, so the wrapper in `default.nix` also prepends
`~/.local/state/nix/profiles/profile/bin` to `PATH`: `home.profileDirectory`, and with it the entry
Home Manager puts on `PATH`, is `~/.nix-profile`, which stays invisible inside the sandbox.

`claude-seccomp` blocks every AF_UNIX socket inside the sandbox, which also blocks the nix daemon
socket and with it every `nix` command. `network.allowAllUnixSockets` lifts that, but the Linux
sandbox has no per-path socket allowlist, so it also exposes `/run/docker.sock`, which is equivalent
to root on the host. Both docker socket paths are therefore in `filesystem.denyRead`, which replaces
them with `/dev/null` inside the sandbox. Use `denyRead`, not `denyWrite`: a `denyWrite` entry
leaves the socket connectable and `docker` keeps working.

Commands that cannot work under these rules fail with no retry, by design. Run them yourself with
the [`!` prompt](https://code.claude.com/docs/en/interactive-mode#shell-mode-with-prefix), which
stays unsandboxed in interactive sessions:

- `docker` or `podman` against a local engine. The rootful socket stays closed by the `denyRead`
  entries above, and rootless podman cannot start its own containers here at all: `newuidmap` cannot
  write `uid_map` in bubblewrap's user namespace. Neither is in `excludedCommands`, which would
  reopen the socket path those entries close.
- `hm-switch`, `nixos-rebuild` and anything else needing `sudo` or writes across `$HOME`.
- `git checkout` or `git merge` across a branch that changes a
  [protected path](https://code.claude.com/docs/en/sandboxing#protected-paths) such as
  `.claude/skills`, which fails with `unable to unlink old`.
- every flake-based `nix` command in the session's primary working directory. The sandbox
  bind-mounts `/dev/null` over the write-protected paths there, so `.gitmodules`,
  `.git/config.lock`, `.bashrc` and `.bash_profile` stat as character devices; libgit2 then aborts
  with `parsing .gitmodules file ... is locked` and a `path:` reference with
  `has an unsupported type`. Run `treefmt` from the dev shell instead of `nix fmt`. Directories
  added with `/add-dir` carry no such masks, so downstream flakes still build in-session.

A mask is a `nodev` bind of `/dev/null`, so it stats fine but opens with `EACCES`. Started in
`$HOME`, the cwd-only `.gitconfig` mask lands on `~/.gitconfig`, which git probes as a global config
and aborts on with `unable to access '~/.gitconfig': Permission denied`. The wrapper in
`default.nix` sets `GIT_CONFIG_GLOBAL` to the XDG config file Home Manager writes, which git reads
in place of the two default locations, so it never probes the mask. Nothing but the cwd-only masks
differs between the two locations: `~/.gitconfig` does not exist on a Home Manager machine, so the
`allowRead` entry for it has no file to open.

The `container` wrapper, like those of `containerBackends`, leaves `GIT_CONFIG_GLOBAL` unset. A
container backend drops the `sandbox` block, so no mask exists to dodge, the XDG file is absent
inside the container, and pinning git at a missing path hides the container's own `~/.gitconfig`
with its git identity and `url.insteadOf` rewrites.

The same masks stat as untracked files, so `treefmt` walks them and a git hook that formats the
working tree fails on them: prettier cannot open a mask either. Six of them reach prettier:
`.mcp.json`, `.claude/launch.json`, `.claude/loop.md`, `.claude/scheduled_tasks.json`,
`.claude/settings.json` and `.claude/settings.local.json`. The global gitignore in
`home/users/christian/git/default.nix` drops those from the walk, anchored to the repo root; the
sandbox offers no way to exempt a
[protected path](https://code.claude.com/docs/en/sandboxing#protected-paths). The other masks stay
visible — the `.claude` directories match no formatter, and `.gitmodules` sits in treefmt's own
excludes — so a project that tracks its own `.claude/agents` or `.claude/commands` still sees them
in `git status`. A mask only appears where the path is missing, so a path the repo does track is
never masked, but a newly created `.claude/settings.json` needs `git add -f` once.

A rootless podman _service_ on the host is reachable, though, and that is how `nixcfg-work` runs
containers from inside the sandbox. `CONTAINER_HOST` pointed at
`$XDG_RUNTIME_DIR/podman/podman.sock` implies `--remote`, so the client — `podman` and the `docker`
shim alike, wrapper scripts included — only talks to the socket while the service outside the
sandbox runs the containers. It needs `$XDG_RUNTIME_DIR/libpod` and `.../containers` in
`allowWrite`, because the client sets a sticky bit on its runtime directory before it connects. Both
the variable and the paths carry the uid, so they live in that flake rather than here. The
containers run outside the boundary, which cuts both ways: a bind mount reaches every path their
user can read, and an image pull goes to the registry without passing the domain allowlist at all.

Pulling an image and starting a container therefore both work from inside a session. Reaching the
container is what does not. The sandbox gets its own network namespace holding nothing but `lo`, so
a port published on the host loopback is unreachable: a direct connection gets `ECONNREFUSED`, and
the sandbox proxy, which does reach the host, answers `403` because the address is not in
`allowedDomains`. Listing it there would only help a client that speaks the proxy, which a database
driver does not. A test suite that talks to a container it starts has to run outside the sandbox
instead, which is why `nixcfg-work` puts `gradlew` and `cargo` in `excludedCommands`. An entry
matches the command itself, so the same run wrapped in `nix develop -c` is sandboxed again.

Snap-packaged commands cannot run inside the sandbox either: the launcher asks systemd for a
transient scope over D-Bus and the PID namespace turns that into
`cannot create transient scope: ... Process N is a kernel thread, refusing`. Install the tool from
nixpkgs instead, which is what `nixcfg-work` does for `glab`.

Downstream flakes append to the `sandbox` lists through `extraSettings` the same way they append
permissions; `nixcfg-work` adds its Artifactory and Gradle hosts there.

## Plugins

`enabledPlugins` in `settings_common.json` only enables plugins; it does not install them.
Installation state lives in `~/.claude/plugins` and is not managed here, so each entry needs a
one-time install:

```bash
claude plugin install <name>@<marketplace>
```

See the [plugin docs](https://code.claude.com/docs/en/discover-plugins).

Anything absent from `enabledPlugins` falls back to the plugin's own default, so a plugin is
disabled by writing `false` here rather than by a `/plugin` toggle: that state lives in
`~/.claude.json` and is lost when a config dir is recreated (the agent microVMs share one seeded by
`hosts/altair/microvm` on the host). `mattpocock-skills@claude-plugins-official` is `false`: the
skills are seeded by `custom.roles.dev.agents`, so they work in every backend and config dir without
a plugin install, and the plugin would list each one a second time. A plugin installed at
`"scope":"project"` stays out of this file: a `false` entry here outranks the project's own settings
and switches off an install that project made on purpose — `frontend-design`, `typescript-lsp` and
`supabase` are project-scoped in `teamzmittag`. `honey@greenpt` is off on purpose: only
`/honey-compress` stays, seeded from the store pin in `home/roles/dev/agents/default.nix` with its
`bin/check.js` and node paths baked in, and the marketplace copy is a release behind that pin.
Honey's hooks go with it, including the `PostToolUse` `logcompress-hook.js` that rewrites Bash
output; restoring it is one `PostToolUse` entry with matcher `Bash` on
`${honey}/hooks/logcompress-hook.js`.

`skillOverrides` in the same file hides a skill without deleting its seed (`"off"`, and `"on"`,
`"name-only"`, `"user-invocable-only"` are the other values). It takes effect per settings file, so
it is per backend; plugin-shipped skills are not affected by it. Set it for one backend through
`extraBackendSettings.<backend>.skillOverrides`.

## Skills

`custom.roles.dev.agents.skills` seeds the skill set into every enabled coding agent, so neither
agent role lists a skill of its own; `home/roles/dev/agents/README.md` covers the set and where its
pins come from. Add a host- or employer-specific skill from a downstream flake with
`custom.roles.dev.agents.skills.<name> = ...` rather than by setting `programs.claude-code.skills`,
which would drop the seeded set. `custom.programs.herdr` and `custom.programs.herdr-core` link their
own skills, and `skillOverrides` (see Plugins) hides one per backend without removing the seed.

## MCP servers

The servers both coding agents use are declared once in `custom.roles.dev.agents`
(`home/roles/dev/agents`) as `programs.mcp.servers`, with `enableMcpIntegration` switched on for
this module and for opencode. Home Manager then writes them into a `.mcp.json` inside a generated
personal plugin rather than the module passing `--mcp-config`. They still merge with the servers
already configured in `~/.claude.json`. They are also written to `$XDG_CONFIG_HOME/mcp/mcp.json`,
and every server field lands in the world-readable nix store, so keep secrets out of `env`, `args`,
`headers` and `url`.

[codegraph](https://github.com/colbymchenry/codegraph) is wired up this way,
`pkgs.unstable.codegraph` pinned in `home/roles/dev/agents/default.nix` for the MCP server and in
`default.nix` for the `codegraph prompt-hook` hook and the `codegraph` command on `PATH`. Indexing
per project stays manual:

```bash
cd <project> && codegraph init
```

Because the server is served from that generated plugin (manifest name `hm`), its tool namespace is
`mcp__plugin_hm_codegraph__<tool>`, so the allow rule in `settings_common.json` is
`mcp__plugin_hm_codegraph__*`, not `mcp__codegraph__*`. The rest of what `codegraph install` would
write is declared instead of installed: that allow rule, the `codegraph prompt-hook`
`UserPromptSubmit` hook by store path in `commonSettings` (`default.nix`), and the agent guidance in
`../codegraph.md`, which `custom.roles.dev.agents` appends to `CLAUDE.md` and to opencode's
`AGENTS.md`. Do not run `codegraph install` — it replaces the managed `CLAUDE.md` symlink with a
plain file, which then blocks Home Manager activation.

## Slash commands

`~/.claude/commands/wiki.md` implements `/wiki`, a Logseq/Obsidian knowledge base with an L1/L2
cache model. `custom.programs.llm-wiki` (`home/programs/llm-wiki`) builds it from the root
`SKILL.md` of [llm-wiki](https://github.com/rake5k/llm-wiki), pinned by `fetchFromGitHub`, the way
llm-wiki's README copies the skill: the `${user_config.wiki_path}` and `${CLAUDE_PLUGIN_ROOT}`
plugin placeholders become the wiki root and the source store path (so `/wiki setup` finds
`templates/`), and `/llm-wiki` becomes `/wiki`. `substitute --replace-fail` breaks the build when an
update drops a placeholder. The module also owns the Syncthing folder of the wiki and exposes the
file as `custom.programs.llm-wiki.command`, which `custom.roles.dev.agents` links into both agents:
as `programs.claude-code.commands.wiki`, and for opencode as an `xdg.configFile` entry because
`programs.opencode.commands` only treats a _literal_ path as a file source and writes a store path
coming from an option as file content, which Home Manager rejects.

`home/programs/llm-wiki/wiki.patch` carries the local changes on top: Syncthing conflict copies are
excluded from every scan, and `memory_path` / `extra_memory_paths` are env-expanded so one synced
`llm-wiki.yml` resolves inside sandboxes that redirect `CLAUDE_CONFIG_DIR`. To update, bump `rev`
and `hash`, then regenerate the patch against the new `SKILL.md` with `git diff --no-ext-diff`.

The wiki lives outside every project, so `default.nix` adds it to
[`permissions.additionalDirectories`](https://code.claude.com/docs/en/permissions#working-directories),
making it a working directory of every session. Without it the file tools refuse the path once
`permissions.blockReadsOutsideWorkingDirectories` is on, and each session needs `/add-dir`. The key
takes plain directory paths, so `default.nix` interpolates `home.homeDirectory` rather than writing
a `~` entry into `settings_common.json`.

Access inside that directory is still rule-scoped: `settings_common.json` allows
`Read(~/Documents/notes/claude/**)` and `Edit(~/Documents/notes/claude/pages/**)` — writes are
scoped to `pages/`, keeping `journals/`, `logseq/` and `llm-wiki.yml` prompt-gated. Path rules are
only consulted for `Read` and `Edit`; an `Edit` rule covers `Write` and `NotebookEdit` too, and a
`Write(...)` or `Glob(...)` path rule is
[ignored with a startup warning](https://code.claude.com/docs/en/permissions#read-and-edit).

The Bash sandbox needs the whole repo, not just `pages/`: committing writes `.git/index.lock`, so
`~/Documents/notes/claude` is in `sandbox.filesystem.allowWrite`. Without it `/wiki ingest` writes
its pages and then fails to commit them with `Read-only file system`. The `Edit` rule still keeps
the tools themselves out of everything but `pages/`.

## herdr

Two runtimes, one switch: `custom.roles.dev.agents.herd` selects which the dev roles enable --
`core` (default) for `custom.programs.herdr-core` (`hc`, the herd the Herdr desktop app and the
mobile apps speak), `tui` for `custom.programs.herdr` (the terminal UI's own server, which those
apps cannot see). Each module links its own bundled `SKILL.md` into every enabled coding agent
(`programs.claude-code.skills.<name>` / `programs.opencode.skills.<name>`, each guarded on that
agent being enabled), so neither role wires it itself. The TUI skill acts only inside a pane
(`HERDR_ENV=1`) and drives that session through the `herdr` CLI on the socket in `HERDR_SOCKET_PATH`
(default `~/.config/herdr/herdr.sock`); the herdr-core skill addresses the core a `hc` command
reaches by session (`HC_SESSION`, default), whose sockets sit in `$XDG_RUNTIME_DIR/herdr-core` and
state in `~/.local/state/herdr-core`.

Both sockets are a sandbox bypass. `herdr pane run` / `herdr agent prompt`, and `hc run` / `hc send`
/ `hc keys`, execute in other panes, outside the Bash sandbox, so any process that can connect to
the socket gets unsandboxed command execution as the user. The Bash sandbox reads `$HOME` and allows
every Unix socket (`network.allowAllUnixSockets`), so `sandbox.filesystem.denyRead` hides
`~/.config/herdr`, `~/.config/herdr-core`, `~/.local/state/herdr-core` and `/run/user/*/herdr-core`
to cut those connections: herd commands from the Bash tool fail, and the skills work only in
unsandboxed sessions or through the `!` prompt. A container sandbox that bind-mounts either
directory hands its agent the same bypass. Guest agents run unsandboxed by design (the VM is the
boundary), so the denies protect host-side agents.

## Hooks

Hook commands are registered by store path in `commonSettings` (`default.nix`), not linked into
`~/.claude/hooks/`: a container sandbox can hide `~/.claude` while still mounting the host's nix
store, so store paths resolve in both places. See the
[hooks docs](https://code.claude.com/docs/en/hooks). Only `simplify-nudge.sh` sits under `hooks/`
here; the wiki index below belongs to `custom.roles.dev.agents`, which opencode consumes too.

`wiki-index.sh` (`SessionStart`, run as the packaged `custom.roles.dev.agents.wikiIndex`) prints a
view of the `### Index` routing lines of every `/wiki` hub page, which Claude Code appends to the
session context — the wiki's index without its page bodies, so routing to a page needs no explicit
`/wiki query`. It locates the wiki via `LLM_WIKI_ROOT` (default `~/Documents/notes/claude`), reads
`pages_dir` from `llm-wiki.yml`, and exits silently when neither is present. `writeShellApplication`
supplies its `PATH`, so `find`, `awk` and `git` resolve inside a sandbox that hides the Home Manager
profile; opencode's `wiki-index` plugin execs the same store path.

Claude Code caps hook output at 10,000 characters and passes only a preview of anything longer (see
the [hooks docs](https://code.claude.com/docs/en/hooks)), so the full index does not fit. The hook
prints every page name per hub instead, merging `-Architecture`/`-Operations`/`-Testing` variants,
plus the full routing lines of pages matching the repo name (the main checkout's, also from a
worktree). `LLM_WIKI_INDEX_MAX_CHARS` (default 9500) is the budget: names collapse to per-hub page
counts when they overflow it, and matching routing lines fill what it leaves, with the omitted count
reported. `/wiki query` reads the full routing lines from the hub page. opencode imposes no hook
output cap, so the plugin gets the same text only because the script keeps its own budget.

It also counts the dated lines pending in `Wiki/Reference/Ingest-Inbox` — the capture queue sessions
append durable learnings to — and reports them, so `/wiki ingest inbox` gets offered instead of
forgotten. Capture is automatic and cheap (one line, no commit); draining into pages stays manual.

`simplify-nudge.sh` runs the built-in `simplify` skill periodically during implementation work. Its
`record` mode (`PostToolUse` on `Edit|Write|MultiEdit|NotebookEdit`) logs every edited file under
the session's `cwd`; its `stop` mode (`Stop`) blocks the stop once the log holds
`SIMPLIFY_NUDGE_EDITS` edits (default 10) and asks Claude to run `simplify` on the listed files. The
following stop passes and clears the log, so the pass's own edits do not trigger another one. State
lives in `$XDG_RUNTIME_DIR/claude-simplify-nudge/<session_id>/`. It is packaged with
`writeShellApplication` to put `jq` on its `PATH`.

## ccstatusline

The statusline command is `ccstatusline`, packaged in `pkgs/ccstatusline` from its npm tarball so
rendering needs no route to `registry.npmjs.org`. Downstream flakes reuse it via
`pkgs.callPackage "${inputs.nixcfg}/pkgs/ccstatusline" { }`.

`ccstatusline.json` holds the statusline widget layout, linked to
`~/.config/ccstatusline/settings.json` (see `default.nix`). A consumer without Home Manager passes
it with `--config` instead. Hand-editing the raw JSON is error-prone; edit it through the
configuration utility instead:

```bash
ccstatusline --config ccstatusline.json
```

The utility provides an interactive editor for widgets, separators, colors, and powerline settings,
and writes changes back to the given file. Commit the result.

The version is pinned in `pkgs/ccstatusline`. The linked `~/.config/ccstatusline/settings.json` is a
read-only store path, so a version whose config schema is newer than `ccstatusline.json` cannot
persist its migration and renders `⚠ invalid config` instead of the statusline. To upgrade, bump the
package, re-run the utility to migrate the layout file, and commit it together with the bump.
