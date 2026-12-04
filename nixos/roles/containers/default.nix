{ config, lib, ... }:

let

  cfg = config.custom.roles.containers;
  baseCfg = config.custom.base;

  inherit (lib) genAttrs mkEnableOption mkIf;

in

{
  options = {
    custom.roles.containers = {
      enable = mkEnableOption "Container runtime";
    };
  };

  config = mkIf cfg.enable {
    virtualisation.docker = {
      enable = true;
      enableOnBoot = false;
    };

    users.users = genAttrs baseCfg.users (_: {
      extraGroups = [ "docker" ];
    });
  };
}
