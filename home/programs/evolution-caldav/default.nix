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

  # homeage writes the secret files this script reads through its own
  # oneshot units, named after the secret; both sets of units are wanted
  # by default.target, so they only need ordering (and a hard dependency
  # in systemd install mode, where the units exist at all).
  homeageUnits = map (secret: "${secret}-secret.service") [
    cfg.urlSecret
    cfg.usernameSecret
    cfg.passwordSecret
  ];

  # Shell words for the collection loop.
  calendarWords = concatMapStringsSep " " (name: "\"${name}\"") cfg.calendars;

  setupScript = pkgs.writeShellScript "evolution-caldav-setup" /* sh */ ''
    set -euo pipefail

    url="$(${pkgs.coreutils}/bin/cat "${secretsPath}/${cfg.urlSecret}")"
    user="$(${pkgs.coreutils}/bin/cat "${secretsPath}/${cfg.usernameSecret}")"
    token="$(${pkgs.coreutils}/bin/cat "${secretsPath}/${cfg.passwordSecret}")"

    # Split the URL once: libedataserver keeps host, port and path apart
    # and reassembles the request URI from them.
    scheme="''${url%%://*}"
    noScheme="''${url#*://}"
    authority="''${noScheme%%/*}"
    host="''${authority%%:*}"
    port="''${authority##*:}"
    resourceBase="''${noScheme#"$authority"}"
    resourceBase="''${resourceBase%/}"
    if [ "$scheme" = https ]; then secure=true; else secure=false; fi
    if [ "$host" = "$authority" ]; then
      if [ "$secure" = true ]; then port=443; else port=80; fi
    fi

    umask 077
    sourcesDir="${config.xdg.configHome}/evolution/sources"
    mkdir -p "$sourcesDir"

    # One source per CalDAV collection: libedataserver reads a single WebDAV
    # resource per source, and gnome-calendar writes one source per calendar
    # when you add a URL through its own calendar dialog. Keys are libedataserver's
    # CamelCase property names, one section per extension; the WebDAV Uri is
    # not a stored key, it is rebuilt from Host/Port/Secure/ResourcePath.
    for calendar in ${calendarWords}; do
      uid="$host-$calendar"
      content="$(printf '%s\n' \
        "[Data Source]" \
        "DisplayName=$calendar" \
        "Enabled=true" \
        "Parent=caldav-stub" \
        "" \
        "[Calendar]" \
        "BackendName=caldav" \
        "" \
        "[Authentication]" \
        "Host=$host" \
        "User=$user" \
        "Method=basic" \
        "Port=$port" \
        "" \
        "[WebDAV Backend]" \
        "ResourcePath=$resourceBase/$calendar" \
        "" \
        "[Security]" \
        "Secure=$secure")"
      sourceFile="$sourcesDir/$uid.source"
      if [ "$(${pkgs.coreutils}/bin/cat "$sourceFile" 2>/dev/null)" != "$content" ]; then
        printf '%s\n' "$content" > "$sourceFile"
      fi

      # libedataserver looks the password up by the source uid, which is the
      # file name without the .source suffix (see e-secret-store.c, e-server-side-source.c).
      stored="$(${pkgs.libsecret}/bin/secret-tool lookup e-source-uid "$uid" eds-origin evolution-data-server || true)"
      if [ "$stored" != "$token" ]; then
        printf '%s' "$token" | ${pkgs.libsecret}/bin/secret-tool store \
          --label="Evolution Data Source \"$uid\" (caldav)" \
          e-source-uid "$uid" eds-origin evolution-data-server
      fi
    done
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

    calendars = mkOption {
      type = with types; listOf str;
      default = [ ];
      description = ''
        CalDAV collection names below the URL path. libedataserver reads
        exactly one collection per source and keys the credential by the
        source uid, so each entry becomes one <host>-<collection>.source
        and one keyring entry.
      '';
      example = literalExpression ''[ "personal" "family" "contact_birthdays" ]'';
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.urlSecret != "" && cfg.usernameSecret != "" && cfg.passwordSecret != "";
        message = "custom.programs.evolution-caldav: urlSecret, usernameSecret and passwordSecret must be set when enabled";
      }
      {
        assertion = cfg.calendars != [ ];
        message = "custom.programs.evolution-caldav: calendars must list at least one collection when enabled";
      }
    ];

    # Written to the directory evolution-source-registry loads at startup (see
    # src/services/evolution-source-registry), so it must exist before gnome-calendar
    # or any other Evolution app launches; that is why this runs at login and not
    # lazily. Two-way sync (etag based) happens inside gnome-calendar itself.
    systemd.user.services.evolution-caldav = {
      Unit = {
        Description = "Register CalDAV collections with Evolution Data Server (gnome-calendar)";
        Documentation = [ "https://wiki.gnome.org/Apps/Calendar" ];
        After = homeageUnits;
        # homeage only creates these units in systemd install mode; in activation
        # mode a missing unit in Requires= would fail the unit at start.
        Requires = if config.homeage.installationType == "systemd" then homeageUnits else [ ];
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
