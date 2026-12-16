{
  config,
  lib,
  pkgs,
  ...
}:

let

  cfg = config.custom.roles.dev.opencode;

  inherit (lib) mkEnableOption mkIf;

  # stylix's opencode target writes `programs.opencode.tui.theme`, which
  # OpenCode 2 ignores; the tui layer is dropped and the theme is picked via
  # cli.json instead (stylix still defines the palette as `themes.stylix`).
  stylixOpencode = config.stylix.targets.opencode.enable or false;

  # The wiki routing index injected at session start, shared with claudecode's
  # `SessionStart` hook through `custom.roles.dev.agents` (see
  # `home/roles/dev/agents`). The plugin's source is generated rather than linked
  # because it needs that script's store path baked in; `--replace-fail` breaks the
  # build when the placeholder goes missing.
  wikiIndexPlugin = pkgs.runCommand "wiki-index-plugin" { } ''
    substitute ${./plugins/wiki-index/server.js} $out --replace-fail "@WIKI_INDEX@" ${lib.getExe config.custom.roles.dev.agents.wikiIndex}
  '';

in

{
  options = {
    custom.roles.dev.opencode = {
      enable = mkEnableOption "opencode";
    };
  };

  config = mkIf cfg.enable {
    # The herd runtime comes from `custom.roles.dev.agents.herd`.
    custom.programs.llm-wiki.enable = true;

    # Skills, the `/wiki` command, the codegraph MCP server and the instructions
    # shared with claude-code come from `custom.roles.dev.agents`
    # (see `home/roles/dev/agents`).
    custom.roles.dev.agents.enable = lib.mkDefault true;

    # Opts out of telemetry, incl. the codegraph MCP server.
    home.sessionVariables.DO_NOT_TRACK = "1";

    # Home Manager has no plugin option for opencode, so both plugins go in by
    # hand: Claude Code's per-project memory (L1), loaded into every session, and the
    # wiki index, which runs the script claudecode registers as a `SessionStart` hook.
    xdg.configFile = {
      "opencode/plugins/claude-memory".source = ./plugins/claude-memory;
      "opencode/plugins/wiki-index/server.js".source = wikiIndexPlugin;
    };

    programs.opencode = {
      enable = true;
      package = pkgs.unstable.opencode;

      # cli.json carries the experiments: `terminal-results` makes opencode report
      # idle/working/done through OSC 7501 (the Program Status Protocol), which is
      # how herdr-core terminals land in the Herdr app and the mobile Inbox at all —
      # hc never recognizes programs, the program has to speak. With the stylix
      # target on, add the theme name too: OpenCode 2 reads cli.json only, and
      # the theme name below selects the palette stylix defines.
      cli = {
        experimental."terminal-results" = true;
      }
      // lib.optionalAttrs stylixOpencode {
        theme.name = "stylix";
      };
      tui = mkIf stylixOpencode (lib.mkForce { });

      # Puts the `codegraph` CLI on opencode's PATH: `../codegraph.md` tells
      # subagents and non-MCP harnesses to run `codegraph explore` / `codegraph node`,
      # which the MCP server alone would not cover.
      extraPackages = [ pkgs.unstable.codegraph ];

      settings = {
        # `providers` with `package`/`settings` is the form OpenCode 2 reads; the
        # `provider` key with `npm`/`options` is deprecated in its config schema.
        providers = {
          hyperion = {
            name = "Ollama (hyperion)";
            package = "@opencode/ai/providers/openai-compatible";
            settings.baseURL = "https://ollama.local.harke.ch/v1";
            models = {
              "qwen2.5-coder:3b-8k".name = "Qwen 2.5 Coder 3b 8k";
              "qwen2.5-coder:3b-16k".name = "Qwen 2.5 Coder 3b 16k";
              "qwen2.5-coder:3b-32k".name = "Qwen 2.5 Coder 3b 32k";
              "qwen2.5-coder:7b-8k".name = "Qwen 2.5 Coder 7b 8k";
              "qwen2.5-coder:7b-16k".name = "Qwen 2.5 Coder 7b 16k";
              "qwen2.5-coder:7b-32k".name = "Qwen 2.5 Coder 7b 32k";
            };
          };
        };
      };
    };
  };
}
