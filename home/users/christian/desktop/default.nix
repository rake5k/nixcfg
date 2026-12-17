{
  config,
  lib,
  pkgs,
  ...
}:

let

  cfg = config.custom.users.christian.desktop;

  inherit (lib)
    genAttrs
    mkEnableOption
    mkIf
    optionals
    ;
  inherit (pkgs.stdenv.hostPlatform) isLinux;
  inherit (config.custom.roles.homeage) secretsSourcePath;

  # Secret and collection names are kept from the retired vdirsyncer setup
  # to avoid re-encrypting them in the secrets repo.
  caldavSecretUrl = "vdirsyncer-nextcloud-url";
  caldavSecretUsername = "vdirsyncer-nextcloud-username";
  caldavSecretPassword = "vdirsyncer-nextcloud-password";
  caldavSecrets = [
    caldavSecretUrl
    caldavSecretUsername
    caldavSecretPassword
  ];

  # Only users holding the encrypted files get the account: a homeage entry
  # without its .age file fails activation.
  hasCaldavSecrets =
    builtins.pathExists "${secretsSourcePath}/${caldavSecretUrl}.age"
    && builtins.pathExists "${secretsSourcePath}/${caldavSecretUsername}.age"
    && builtins.pathExists "${secretsSourcePath}/${caldavSecretPassword}.age";

  # vdirsyncer's "collections" list, one CalDAV collection each.
  caldavCalendars = [
    "personal"
    "family"
    "contact_birthdays"
  ];

  caldavAccount =
    if hasCaldavSecrets then
      {
        enable = true;
        calendars = caldavCalendars;
        urlSecret = caldavSecretUrl;
        usernameSecret = caldavSecretUsername;
        passwordSecret = caldavSecretPassword;
      }
    else
      { };

in

{
  options = {
    custom.users.christian.desktop = {
      enable = mkEnableOption "Desktop";
    };
  };

  config = mkIf cfg.enable {
    custom = {
      programs.evolution-caldav = caldavAccount;

      roles = {
        homeage.secrets = if hasCaldavSecrets then caldavSecrets else [ ];

        desktop = {
          gtk.enable = isLinux;
          passwordManager.enable = isLinux;
          terminal.enable = true;
          wiki.enable = true;
        };
        multimedia.video.mpv.enable = true;
      };
    };

    home.packages =
      with pkgs;
      optionals isLinux [
        gnome-characters
        gnome-pomodoro
        imv
        mupdf
        nemo-with-extensions
        quickemu
      ];

    # Nemo's "Open in Terminal" reads Cinnamon's default terminal
    dconf.settings = mkIf isLinux {
      "org/cinnamon/desktop/default-applications/terminal" = {
        exec = config.custom.roles.desktop.terminal.spawnCmd;
        exec-arg = "";
      };
    };

    xdg.mimeApps.defaultApplications = {
      "inode/directory" = "nemo.desktop";
    }
    // genAttrs [
      "application/epub+zip"
      "application/oxps"
      "application/pdf"
      "application/vnd.comicbook+zip"
      "application/vnd.ms-xpsdocument"
    ] (_: "mupdf.desktop")
    # Canonical shared-mime-info types plus the libmagic variants `xdg-open` detects
    // genAttrs [
      "image/avif"
      "image/bmp"
      "image/gif"
      "image/heic"
      "image/heif"
      "image/jpeg"
      "image/jxl"
      "image/png"
      "image/qoi"
      "image/svg+xml"
      "image/tiff"
      "image/webp"
      "image/x-farbfeld"
      "image/x-qoi"
    ] (_: "imv.desktop");
  };
}
