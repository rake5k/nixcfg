{
  lib,
  pkgs,
  config,
  ...
}:

let

  cfg = config.custom.roles.syncthing;
  inherit (pkgs.stdenv.hostPlatform) isLinux;

in

{
  options = {
    custom.roles.syncthing = {
      enable = lib.mkEnableOption "Syncthing";
    };
  };

  config = lib.mkIf cfg.enable {
    services.syncthing = {
      enable = true;

      settings = {
        devices = {
          hyperion = {
            addresses = [ "tcp://hyperion.lan.harke.ch:22000" ];
            id = "HBOUOH2-BYJTO4T-BYBYO3W-KLSUIBY-RLOEC57-X7YIZGH-PKHEUFT-PJXMYAK";
          };
        };

        options = {
          globalAnnounceEnabled = false;
          natEnabled = false;
          relaysEnabled = false;
          urAccepted = -1;
        };
      };

      # syncthingtray is only available on Linux platforms
      tray = lib.mkIf isLinux {
        enable = true;
        command = "syncthingtray --wait";
      };
    };

    # Syncthingtray service requires tray.target
    systemd.user.targets.tray = lib.mkIf isLinux {
      Unit = {
        Description = "Home Manager System Tray";
        Requires = [ "graphical-session-pre.target" ];
      };
    };
  };
}
