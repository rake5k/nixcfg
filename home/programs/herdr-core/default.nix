{
  config,
  lib,
  pkgs,
  ...
}:

let

  cfg = config.custom.programs.herdr-core;

  inherit (lib)
    mkEnableOption
    mkIf
    mkOption
    types
    ;

  package = pkgs.unstable.herdr-core;

  toml = pkgs.formats.toml { };

in

{
  options = {
    custom.programs.herdr-core = {
      enable = mkEnableOption "herdr-core (hc), the herd runtime behind the Herdr app";

      settings = mkOption {
        inherit (toml) type;
        default = { };
        description = ''
          herdr-core `config.toml` settings, written to
          `xdg.configHome/herdr-core/config.toml` only when non-empty. See the
          herdr-core docs at <https://github.com/herdrdev/herdr-core>.
        '';
      };

      skill = mkOption {
        type = types.path;
        readOnly = true;
        default = "${package}/share/skills/herdr-core/herdr-core";
        description = ''
          The `herdr-core` agent skill shipped with the package. Linked automatically
          into every enabled coding agent (see `programs` below); exposed here so
          a consumer can reference the store path directly.
        '';
      };
    };
  };

  config = mkIf cfg.enable {
    home.packages = [ package ];

    # Same guarded-link idiom as the herdr TUI module: the runtime's skill teaches
    # agents to drive its own CLI, so every enabled coding agent gets the skill of
    # whichever herd it runs (`custom.roles.dev.agents.herd` selects one).
    programs = {
      claude-code.skills."herdr-core" = mkIf (config.programs.claude-code.enable or false) cfg.skill;
      opencode.skills."herdr-core" = mkIf (config.programs.opencode.enable or false) cfg.skill;
    };

    # Lazy mkIf rather than optionalAttrs on the value: `settings` is this module's
    # own option, so comparing it during module evaluation recurses. Empty
    # settings therefore write no file at all.
    xdg.configFile."herdr-core/config.toml" = mkIf (cfg.settings != { }) {
      source = toml.generate "herdr-core-config.toml" cfg.settings;
    };
  };
}
