{
  config,
  lib,
  ...
}:

with lib;

let

  cfg = config.custom.users.christian.office.cli;

  # Secret names are kept from the retired vdirsyncer setup to avoid
  # re-encrypting them in the secrets repo.
  secretUrl = "vdirsyncer-nextcloud-url";
  secretUsername = "vdirsyncer-nextcloud-username";
  secretPassword = "vdirsyncer-nextcloud-password";

in

{
  options = {
    custom.users.christian.office.cli = {
      enable = mkEnableOption "CLI office config";
    };
  };

  config = mkIf cfg.enable {
    custom.roles = {
      homeage.secrets = [
        secretUrl
        secretUsername
        secretPassword
      ];
    };

    custom.programs.evolution-caldav = {
      enable = true;
      urlSecret = secretUrl;
      usernameSecret = secretUsername;
      passwordSecret = secretPassword;
    };
  };
}
