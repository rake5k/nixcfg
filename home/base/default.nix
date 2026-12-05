{
  config,
  lib,
  ...
}:

{
  home = {
    homeDirectory = lib.mkDefault "/home/${config.home.username}";

    sessionPath = [
      "$HOME/bin"
      "$HOME/.local/bin"
    ];

    enableNixpkgsReleaseCheck = true;
  };

  news.display = "silent";

  # Home Manager gates the GTK 4 theme default on `home.stateVersion`: the
  # legacy `config.gtk.theme` below 26.05, `null` from 26.05 on. Pin `null`
  # so it holds regardless of a profile's stateVersion.
  # stylix enables `gtk` for every profile, so set it here rather than in the
  # GTK role; `mkDefault` keeps per-profile overrides working.
  gtk.gtk4.theme = lib.mkDefault null;

  # See: https://github.com/nix-community/stylix/issues/1832
  stylix.overlays.enable = false;

  # niri's home module is imported for every profile (see lib/mkHome), so its
  # stylix target is on by default. That generates a `config.kdl` which is
  # validated with `niri validate` at build time, forcing `pkgs.niri` to build
  # even on hosts that never run niri. Keep it off unless the niri role enables
  # it (see roles/desktop/wayland/niri).
  stylix.targets.niri.enable = lib.mkDefault false;
}
