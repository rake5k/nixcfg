{
  config,
  lib,
  pkgs,
  ...
}:

with lib;

let

  cfg = config.custom.users.christian.gpg;

in

{
  options = {
    custom.users.christian.gpg = {
      enable = mkEnableOption "GnuPG";
    };
  };

  config = mkIf cfg.enable {
    # `pkgs.gcr` is gone in 26.11; the ABI gnome-keyring still builds against
    home.packages = [ pkgs.gcr_3 ];
    programs.gpg.enable = true;
    services.gpg-agent = {
      enable = true;
      pinentry.package = pkgs.pinentry-all;
    };
  };
}
