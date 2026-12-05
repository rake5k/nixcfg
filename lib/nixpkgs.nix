{ inputs, system }:

let

  config = {
    allowUnfree = true;
    allowUnsupportedSystem = builtins.match "aarch64-linux" system != null;
    nvidia.acceptLicense = true;
    # luhman-a's `nvidiaPackages.legacy_470` still depends on gtk2, which 26.11
    # marks broken (upstream removal before NixOS 27.05); warn keeps it building.
    problems.handlers = {
      "gtk+".broken = "warn";
    };
    permittedInsecurePackages = [
      # The broadcom-sta NVR carries the consuming host's kernel version, so
      # re-derive it from the insecure-package refusal after every nixpkgs bump.
      "broadcom-sta-6.30.223.271-63-6.18.66"
      "electron-45.4.1"
      "immich-3.4.2"
      "intellij-idea-oss-2025.3.4"
      "openclaw-2026.10.5"
    ];
  };

in

import inputs.nixpkgs {
  inherit config system;

  overlays =
    let
      unstable = import inputs.nixpkgs-unstable { inherit config system; };
      isX86 = builtins.match "x86_64-.*" system != null;
    in
    [
      (_final: _prev: {
        inherit system unstable;

        inherit (inputs.agenix-cli.packages."${system}") agenix-cli;
      })

      inputs.nur.overlays.default
    ]
    ++ (if isX86 then [ inputs.nvidia-patch.overlays.default ] else [ ]);
}
