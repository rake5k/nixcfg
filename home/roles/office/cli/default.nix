{
  config,
  lib,
  ...
}:

with lib;

let

  cfg = config.custom.roles.office.cli;

in

{
  options = {
    custom.roles.office.cli = {
      enable = mkEnableOption "CLI office";
    };
  };

  config = mkIf cfg.enable {
    custom.programs.evolution-caldav.enable = mkDefault true;
  };
}
