{
  config,
  lib,
  pkgs,
  ...
}:

let

  cfg = config.custom.roles.multimedia.music;

  inherit (lib) mkEnableOption mkIf;

in

{
  options = {
    custom.roles.multimedia.music = {
      enable = mkEnableOption "Music";
    };
  };

  config = mkIf cfg.enable {
    home = {
      packages = with pkgs; [
        spotifywm
      ];
    };
  };
}
