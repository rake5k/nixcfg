{
  config,
  lib,
  pkgs,
  ...
}:

let

  cfg = config.custom.roles.dev.js;

  inherit (lib) mkEnableOption mkIf;

in

{
  options = {
    custom.roles.dev.js = {
      enable = mkEnableOption "Javascript";
    };
  };

  config = mkIf cfg.enable {
    custom = {
      programs.firefox = {
        extensions = with pkgs.nur.repos.rycee.firefox-addons; [
          react-devtools
          vue-js-devtools
        ];
      };
    };
  };
}
