{
  config,
  lib,
  pkgs,
  ...
}:

with lib;

let

  cfg = config.custom.programs.evolution-caldav;

  inherit (config.custom.roles.homeage) secretsPath;

  setupScript = pkgs.writeShellScript "evolution-caldav-setup" /* sh */ ''
    set -euo pipefail

    cat="${pkgs.coreutils}/bin/cat"
    cmp="${pkgs.coreutils}/bin/cmp"
    mktemp="${pkgs.coreutils}/bin/mktemp"
    rmf="${pkgs.coreutils}/bin/rm -f"
    secretTool="${pkgs.libsecret}/bin/secret-tool"

    url="$($cat "${secretsPath}/${cfg.urlSecret}")"
    user="$($cat "${secretsPath}/${cfg.usernameSecret}")"
    token="$($cat "${secretsPath}/${cfg.passwordSecret}")"

    host="''${url#*://}"
    host="''${host%%/*}"
    resourcePath="/''${url#*://*/}"
    if [[ "$resourcePath" == *"//"* ]]; then resourcePath=""; else resourcePath="''${resourcePath%/}"; fi
    if [[ "$url" == https://* ]]; then port=443; else port=80; fi

    umask 077
    sourcesDir="${config.xdg.configHome}/evolution/sources"
    mkdir -p "$sourcesDir"
    sourceFile="$sourcesDir/$host.source"

    # ESource key file, format per libedataserver serialization:
    # [Data Source] + CamelCase property keys, one section per extension.
    iniFile="$($mktemp)"
    printf '%s\n' \
      "[Data Source]" \
      "DisplayName=$host" \
      "Enabled=true" \
      "Parent=caldav-stub" \
      "" \
      "[Calendar]" \
      "BackendName=caldav" \
      "" \
      "[WebDAV Backend]" \
      "Uri=$host" \
      "ResourcePath=$resourcePath" \
      "" \
      "[Authentication]" \
      "Host=$host" \
      "User=$user" \
      "Method=basic" \
      "Port=$port" \
      "" \
      "[Security]" \
      "Secure=true" \
      > "$iniFile"

    if ! $cmp -s "$iniFile" "$sourceFile"; then
      $cat "$iniFile" > "$sourceFile"
    fi
    $rmf "$iniFile"

    # libedataserver secret schema: uid of the source plus library origin.
    # gnome-calendar looks the password up by these two attributes.
    stored="$($secretTool lookup e-source-uid "$host" eds-origin evolution-data-server || true)"
    if [ "$stored" != "$token" ]; then
      printf '%s' "$token" | $secretTool store \
        --label="Evolution Data Source \"$host\" (caldav)" \
        e-source-uid "$host" eds-origin evolution-data-server
    fi
  '';

in

{
  options.custom.programs.evolution-caldav = {
    enable = mkEnableOption "Evolution Data Server CalDAV account, consumed by gnome-calendar";

    urlSecret = mkOption {
      type = types.str;
      default = "";
      description = "Homeage secret name holding the CalDAV base URL.";
      example = "vdirsyncer-nextcloud-url";
    };

    usernameSecret = mkOption {
      type = types.str;
      default = "";
      description = "Homeage secret name holding the CalDAV username.";
      example = "vdirsyncer-nextcloud-username";
    };

    passwordSecret = mkOption {
      type = types.str;
      default = "";
      description = "Homeage secret name holding the CalDAV password or app token.";
      example = "vdirsyncer-nextcloud-password";
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.urlSecret != "" && cfg.usernameSecret != "" && cfg.passwordSecret != "";
        message = "custom.programs.evolution-caldav: urlSecret, usernameSecret and passwordSecret must be set when enabled";
      }
    ];

    # The file is written to the directory evolution-source-registry loads
    # at startup (see src/services/evolution-source-registry), so it must
    # exist before gnome-calendar/Evolution apps launch; that is why this
    # runs at login and not lazily. The individual calendars (personal,
    # family, ...) are discovered from the server by the WebDAV backend,
    # they are not declared here. Two-way sync (etag based) happens inside
    # gnome-calendar itself.
    systemd.user.services.evolution-caldav = {
      Unit = {
        Description = "Register CalDAV account with Evolution Data Server (gnome-calendar)";
        Documentation = [ "https://wiki.gnome.org/Apps/Calendar" ];
      };
      Service = {
        Type = "oneshot";
        ExecStart = setupScript;
      };
      Install = {
        WantedBy = [ "default.target" ];
      };
    };
  };
}
