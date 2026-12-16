# agents

The config the coding agents share: seeded skills, the `/wiki` command, the wiki index injected at
session start, the codegraph MCP server, and the instructions. `custom.roles.dev.claudecode` and
`custom.roles.dev.opencode` each enable it with `lib.mkDefault true`, and its wiring is guarded on
each agent's Home Manager module being enabled, the same pattern the `custom.programs.herdr*`
modules use, so a host that runs one agent leaves the other's assignments unevaluated instead of
pulling in its files.

## Skills

`custom.roles.dev.agents.skills` is keyed by the skill directory name and linked into
`programs.claude-code.skills` and `programs.opencode.skills`. Adding a skill here reaches every
agent; set the agent options directly only to replace the whole set, which drops the seeds.

| Skill                                     | Source                                        |
| ----------------------------------------- | --------------------------------------------- |
| commit, updating-nixcfg                   | `skills/` in this directory                   |
| security-audit                            | cloudflare/security-audit-skill               |
| honey-compress                            | Green-PT/honey-for-devs, through `honeySkill` |
| ponytail, ponytail-audit, ponytail-review | DietrichGebert/ponytail                       |
| the mattpocock set                        | mattpocock/skills group directories           |

The mattpocock set is `domain-modeling`, `grilling`, `grill-me`, `grill-with-docs`,
`implement-spec`, `to-spec`, `tdd` and `setup-matt-pocock-skills`; the values are that repo's
`engineering/` and `productivity/` group directories.

Those upstream sets are pinned with `fetchFromGitHub` and seeded instead of installed as plugins,
because `enabledPlugins` in claudecode's `settings_common.json` keeps the matching plugins off at
user scope: a seeded skill works in every backend, every config dir (the agent microVMs share one
seeded `~/.claude`) and in opencode without any plugin install, and the plugin would list each skill
a second time. `honeySkill` rewrites the skill's `${CLAUDE_PLUGIN_ROOT}` placeholder and its bare
`node` calls into store paths at build time, so `honey-compress` needs nothing from the plugin. The
ponytail set is cherry-picked rather than the whole `skills/` directory: `ponytail-gain` and
`ponytail-debt` were only ever reached through the plugin's namespaced copies at user scope.

Mirroring into opencode is cheap: it advertises ID, name and description per step and loads a
skill's body only when the model calls the `skill` tool, so a wide set costs a line each.
Frontmatter that only Claude Code reads (`allowed-tools`) does nothing there;
`disable-model-invocation` hides a skill in both (opencode also spells it
`metadata.opencode/autoinvoke: false`), and `skillOverrides` in claudecode's settings hides one per
backend without touching opencode.

## Instructions

`instructions.md` holds what both agents can act on; it is concatenated with that agent's own file
and `../codegraph.md` into `programs.claude-code.context` (→ `CLAUDE.md`) and
`programs.opencode.context` (→ `AGENTS.md`). Per-agent files keep the plan-mode keybinding, the
configuration docs URL, the "these generated files are read-only store symlinks" note, and the
pointer to how that agent injects the wiki index (see Wiki index: a hook in claudecode, a plugin in
opencode). Keep an agent-specific rule out of `instructions.md` rather than qualifying it: the other
agent would follow an instruction it cannot act on.

## /wiki

`custom.programs.llm-wiki` builds the command file and exposes it as
`custom.programs.llm-wiki.command`; this role links it as `programs.claude-code.commands.wiki` and,
for opencode, as `xdg.configFile."opencode/commands/wiki.md"`. That difference is Home Manager's,
not opencode's: `programs.opencode.commands` tells a path from a string with `lib.isPath` and
therefore writes a store path coming from an option as file content, which its option type rejects.
See `home/programs/llm-wiki` for the wiki itself.

## Wiki index

`hooks/wiki-index.sh` prints the routing index of every `/wiki` hub — every page name per hub plus
the full routing lines of the pages matching the current repo, never page bodies.
`custom.roles.dev.agents.wikiIndex` packages it with `writeShellApplication`, so the `find`, `awk`,
`sed` and `git` it shells out to come from its own closure: a container sandbox hides the Home
Manager profile, and both agents invoke it by store path. One script and one budget
(`LLM_WIKI_ROOT`, `LLM_WIKI_INDEX_MAX_CHARS`), two registrations: claudecode adds it as a
`SessionStart` hook, whose stdout Claude Code puts in the session context, and opencode loads
`plugins/wiki-index/server.js`, which execs it once per session and pushes the same text into the
system prompt. That is what the `# Wiki` rule in `instructions.md` means by "injected at session
start". `home/roles/dev/claudecode/README.md` covers the hook output cap that sizes it.

## MCP servers

One declaration for every agent Home Manager integrates: `programs.mcp.servers`, with
`enableMcpIntegration` on in the claudecode and opencode modules. Claude Code gets it in the
generated `hm` plugin's `.mcp.json`, so its tools stay namespaced `mcp__plugin_hm_codegraph__*` (the
allow rule in claudecode's `settings_common.json`); opencode gets it in `settings.mcp`. The command
is a store path, not a bare `codegraph`, so the server still starts where a container sandbox hides
the Home Manager profile. Home Manager also writes `$XDG_CONFIG_HOME/mcp/mcp.json`, and every field
ends up world-readable in the store: keep secrets out of `env`, `args`, `headers` and `url`, or use
a `env.<NAME>.file = ...` reference, which Home Manager wraps so the value is read at startup.

The CLI stays reachable separately — `codegraph.md` tells subagents and non-MCP harnesses to run
`codegraph explore` / `codegraph node` — through `home.packages` in the claudecode role and
`programs.opencode.extraPackages` in the opencode one.

## Herd runtime

`custom.roles.dev.agents.herd` picks which of the two herdr ecosystems the dev roles enable: `core`
(the default) turns on `custom.programs.herdr-core` (`hc`, whose herd the Herdr desktop app and the
mobile apps drive, and what the agent microVMs run), `tui` turns on `custom.programs.herdr` (the
terminal UI and its own server, invisible to those apps). Neither module is enabled by the agent
roles themselves, so a downstream flake that needs the TUI -- nixcfg-work's `herdr-sandbox`
container -- sets `agents.herd = "tui"`. Each program module links its own skill, so the switch also
decides which skill the agents get; claudecode's `README.md` covers both sockets and the `denyRead`
entries that keep them out of the Bash sandbox.

## Verifying

```bash
# Renders both agents' trees; `dev.enable = true` in hosts/non-nixos/home-demo.nix
# (uncommitted) is what pulls the agent roles into a linux-buildable demo.
nix build --dry-run '.#packages.x86_64-linux.non-nixos-demo'

# The generated files, then inspect them: opencode.json's `mcp`, the plugin's `.mcp.json`,
# `<claude configDir>/skills/` against `<xdg>/opencode/skills/`, CLAUDE.md against AGENTS.md.
nix build --no-link --print-out-paths \
  '.#homeConfigurations."demo@non-nixos".config.xdg.configFile."opencode/opencode.json".source'
```

The skills of the two agents should be the same set, herdr's included; a missing entry on one side
means a guard evaluated false or an option was set outside this role.
