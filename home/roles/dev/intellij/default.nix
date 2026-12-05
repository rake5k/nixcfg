{
  config,
  lib,
  pkgs,
  ...
}:

with lib;

let

  cfg = config.custom.roles.dev.intellij;
  inherit (pkgs.stdenv.hostPlatform) isLinux;

in

{
  options = {
    custom.roles.dev.intellij = {
      enable = mkEnableOption "IntelliJ config";

      install = mkEnableOption "Whether to install IntelliJ" // {
        default = true;
      };
    };
  };

  config = mkIf cfg.enable {
    home = {
      file.".ideavimrc".text = ''
        Plug 'tpope/vim-surround'
        set ideajoin
        set clipboard+=unnamedplus
        set visualbell
        set nu rnu
      '';

      packages =
        with pkgs;
        [
          fira-code

          # language-servers
          nil
          nixfmt
        ]
        # idea-oss pulls jetbrains-jdk, which is only built for Linux platforms
        ++ (optionals (cfg.install && isLinux) [ jetbrains.idea-oss ]);
    };
  };
}
