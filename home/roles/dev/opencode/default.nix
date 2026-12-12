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

in

{
  options = {
    custom.roles.dev.opencode = {
      enable = mkEnableOption "opencode";
    };
  };

  config = mkIf cfg.enable {
    custom.programs = {
      herdr.enable = true;
      llm-wiki.enable = true;
    };

    # Skills, the `/wiki` command, the codegraph MCP server and the instructions
    # shared with claude-code come from `custom.roles.dev.agents`
    # (see `home/roles/dev/agents`).
    custom.roles.dev.agents.enable = lib.mkDefault true;

    # Opts out of telemetry, incl. the codegraph MCP server.
    home.sessionVariables.DO_NOT_TRACK = "1";

    xdg.configFile = {
      # Claude Code's per-project memory (L1), loaded into every session; Home Manager has no plugin option.
      "opencode/plugins/claude-memory".source = ./plugins/claude-memory;
    };

    programs.opencode = {
      enable = true;
      package = pkgs.unstable.opencode;

      # With the target on, override what stylix wrote: OpenCode 2 reads cli.json
      # only, and the theme name below selects the palette stylix defines.
      cli = mkIf stylixOpencode {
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
