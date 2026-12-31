{
  config,
  lib,
  pkgs,
  ...
}:

let

  cfg = config.custom.roles.sound;

  inherit (lib) mkEnableOption mkIf;

in

{
  options = {
    custom.roles.sound = {
      enable = mkEnableOption "Sound";
    };
  };

  config = mkIf cfg.enable {
    home = {
      packages = with pkgs; [
        easyeffects
        helvum
      ];
    };

    services.easyeffects.enable = true;
  };
}
