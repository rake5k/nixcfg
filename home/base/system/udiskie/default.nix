{ pkgs, ... }:

{
  services.udiskie.enable = pkgs.stdenv.hostPlatform.isLinux;
}
