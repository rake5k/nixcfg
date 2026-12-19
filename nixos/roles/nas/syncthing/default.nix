{ config, lib, ... }:

let

  inherit (lib)
    mkEnableOption
    mkIf
    mkOption
    types
    ;

  cfg = config.custom.roles.nas.syncthing;

  localUrl = "http://${config.services.syncthing.guiAddress}";
  remoteUrl = "https://${cfg.host}";

in

{
  options = {
    custom.roles.nas.syncthing = {
      enable = mkEnableOption "Syncthing config";

      host = mkOption {
        type = types.str;
        default = "syncthing.local.harke.ch";
        description = "Host where Syncthing is available";
      };
    };
  };

  config = mkIf cfg.enable {
    custom = {
      base.system.btrfs.impermanence.extraDirectories = [ config.services.syncthing.dataDir ];
      roles.nas.dashboard.services = [
        {
          Syncthing = {
            icon = "syncthing.svg";
            href = remoteUrl;
            siteMonitor = localUrl;
          };
        }
      ];
    };

    services = {
      syncthing = {
        enable = true;
        dataDir = "/var/lib/syncthing";
        openDefaultPorts = true;

        settings = {
          devices = {
            acrux = {
              id = "LRTIDK7-EFT7M7P-SVD3S7N-RNGGU2G-QJD6U56-WUYRJYE-QXCLF34-OZTVZAN";
            };
            altair = {
              id = "5X2IF5F-VEV27CQ-B3SIGJH-AMCKBCJ-3D7N7MC-I4TNSCG-AKOGL4P-ABM2VQR";
            };
            antares = {
              id = "BFLX7H6-4QQFQ7B-UNDSAAV-WW3E5RL-KK35XEJ-4EJCQ5V-46YEFEJ-T3QO3AJ";
            };
            batocera = {
              id = "XUGTNP2-MX4GBSM-E3WC6LQ-U56MH5N-YSRENT5-4EJFXTD-PN3GRDP-4HOMJQA";
            };
            malmok = {
              addresses = [ "tcp://10.0.10.2:22000" ];
              id = "JJXAPCO-MOJLFVL-3YHBIXK-YUGQWXF-SWEGZTH-7DW2XAS-GDSQ3KC-RUQVBAB";
            };
            pc-win-chr = {
              id = "4F3YSKI-OS2DO77-KKX2F45-5L627YH-6IL7KNK-72OBJ6U-7K4KMAV-ZRHZGQV";
            };
            pixel-7a = {
              addresses = [
                "tcp://10.0.10.7:22000"
                "dynamic"
              ];
              id = "XKSHGGN-JSMIPZ3-MUDZHEM-LH2I6KZ-B3WTV3X-R2ZLCBI-QHPJTFR-ELYCIQN";
            };
            retropie = {
              id = "WJM37IG-DIXQ5NL-6BBLEJP-MT67BKR-C7WMLT3-QD2HZYZ-SQGR25I-JLA4DAI";
            };
            sirius-a = {
              id = "WTYJYH5-XTTBBTX-TJ2KUSE-7R7Q77T-4HCEO4R-CJMWKCD-ZGYV2AI-TG3NHQH";
            };
          };

          folders = {
            Batocera = {
              enable = true;
              devices = [
                config.services.syncthing.settings.devices.batocera.name
              ];
              id = "piyww-5jav7";
              path = "/data/syncthing/Batocera";
            };
            FreeTube = {
              enable = true;
              devices = [
                config.services.syncthing.settings.devices.acrux.name
                config.services.syncthing.settings.devices.altair.name
                config.services.syncthing.settings.devices.pc-win-chr.name
                config.services.syncthing.settings.devices.malmok.name
                config.services.syncthing.settings.devices.pixel-7a.name
                config.services.syncthing.settings.devices.sirius-a.name
              ];
              id = "jongs-ayrxt";
              path = "/data/syncthing/FreeTube";
            };
            Logseq = {
              enable = true;
              devices = [
                config.services.syncthing.settings.devices.acrux.name
                config.services.syncthing.settings.devices.altair.name
                config.services.syncthing.settings.devices.antares.name
                config.services.syncthing.settings.devices.pc-win-chr.name
                config.services.syncthing.settings.devices.malmok.name
                config.services.syncthing.settings.devices.pixel-7a.name
                config.services.syncthing.settings.devices.sirius-a.name
              ];
              id = "erdif-3jmbn";
              path = "/data/syncthing/Logseq";
            };
            # Claude's L2 knowledge base (see home/roles/dev/claudecode).
            LogseqClaude = {
              enable = true;
              devices = [
                config.services.syncthing.settings.devices.acrux.name
                config.services.syncthing.settings.devices.altair.name
                config.services.syncthing.settings.devices.antares.name
                config.services.syncthing.settings.devices.pc-win-chr.name
                config.services.syncthing.settings.devices.malmok.name
                config.services.syncthing.settings.devices.sirius-a.name
              ];
              id = "oce6r-2p1ft";
              maxConflicts = 1;
              path = "/data/syncthing/LogseqClaude";
            };
            RetroDeck = {
              enable = true;
              devices = [
                config.services.syncthing.settings.devices.sirius-a.name
              ];
              id = "gbpxu-zscyz";
              path = "/data/syncthing/RetroDeck";
            };
            RetroPie = {
              enable = true;
              devices = [
                config.services.syncthing.settings.devices.retropie.name
              ];
              id = "l75h5-auqfx";
              path = "/data/syncthing/RetroPie";
            };
            TrackMania = {
              enable = true;
              devices = [
                config.services.syncthing.settings.devices.sirius-a.name
              ];
              id = "flgrz-5ytrt";
              path = "/data/container/steam-headless/games/GameLibrary/Steam/steamapps/compatdata/11020/pfx/drive_c/users/steamuser/Documents/TrackMania";
            };
          };

          # Prevent "Host check error"
          # https://docs.syncthing.net/users/faq.html#why-do-i-get-host-check-error-in-the-gui-api
          gui.insecureSkipHostcheck = true;

          options = {
            globalAnnounceEnabled = false;
            natEnabled = false;
            relaysEnabled = false;
            urAccepted = -1;
          };
        };
      };

      traefik = {
        dynamicConfigOptions = {
          http = {
            services = {
              syncthing.loadBalancer.servers = [ { url = localUrl; } ];
            };

            routers = {
              syncthing = {
                entryPoints = [ "websecure" ];
                rule = "Host(`${cfg.host}`)";
                service = "syncthing";
                tls.certResolver = "letsencrypt";
                middlewares = [ "authelia" ];
              };
            };
          };
        };
      };
    };
  };
}
