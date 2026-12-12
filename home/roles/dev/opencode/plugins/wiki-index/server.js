// Injects the `/wiki` hub routing index (page names per hub, plus the routing lines matching
// the repo) into every opencode session: the counterpart of the `SessionStart` hook Claude
// Code runs the same script with. The script itself is shared, see
// `home/roles/dev/agents/hooks/wiki-index.sh`.
import { execFile } from "node:child_process";
import { Plugin } from "@opencode/plugin";

// The script's store path, substituted by `default.nix`. Passed to execFile as an
// absolute path rather than a bare name, so the plugin works where a container sandbox
// hides the Home Manager profile from PATH.
const wikiIndex = "@WIKI_INDEX@";

// Prints the index, or nothing: the script exits 0 without output when no wiki is
// configured, and an empty result means there is nothing to add to the prompt.
const readIndex = (cwd) =>
  new Promise((resolve) => {
    execFile(
      wikiIndex,
      [],
      {
        cwd,
        // CLAUDE_PROJECT_DIR is what keys the repo-specific routing lines;
        // Claude Code exports it, so the session directory goes here itself.
        env: { ...process.env, CLAUDE_PROJECT_DIR: cwd },
      },
      (error, stdout) => resolve(error ? "" : stdout.trim()),
    );
  });

export default Plugin.define({
  id: "wiki-index",
  async setup(ctx) {
    const directory = ctx.location?.directory ?? process.cwd();
    // Read once per session, as Claude Code's hook does at session start: a
    // changing system prompt would defeat prompt caching.
    const textBySession = new Map();
    await ctx.session.hook("context", async (event) => {
      if (!textBySession.has(event.sessionID))
        textBySession.set(event.sessionID, await readIndex(directory));
      const text = textBySession.get(event.sessionID);
      if (text) event.system.push({ type: "text", text });
    });
  },
});
