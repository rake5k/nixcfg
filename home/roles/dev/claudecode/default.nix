{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.custom.roles.dev.claudecode;
  claudeCfg = config.programs.claude-code;

  inherit (pkgs.stdenv.hostPlatform) isLinux;

  claude-code = pkgs.unstable.claude-code;
  claude-agent-acp = pkgs.unstable.claude-agent-acp;
  claude-seccomp = pkgs.callPackage ../../../../pkgs/claude-seccomp { };
  ccstatusline = pkgs.callPackage ../../../../pkgs/ccstatusline { };
  # The `codegraph prompt-hook` hook below and the `codegraph` command on PATH
  # (see `home.packages`) come from this pin; the MCP server is declared once for
  # both agents in `custom.roles.dev.agents`.
  codegraph = pkgs.unstable.codegraph;

  llmWiki = config.custom.programs.llm-wiki;

  # Packaged with jq, since a container sandbox lacks the Home Manager profile on PATH.
  simplifyNudge = pkgs.writeShellApplication {
    name = "simplify-nudge";
    runtimeInputs = [ pkgs.jq ];
    text = builtins.readFile ./hooks/simplify-nudge.sh;
  };
  simplifyNudgeHook = mode: {
    type = "command";
    command = "${lib.getExe simplifyNudge} ${mode}";
  };

  # The wiki index hook below: packaged once in `custom.roles.dev.agents` (see
  # `home/roles/dev/agents`) so opencode's `wiki-index` plugin runs the same store path.
  wikiIndex = lib.getExe config.custom.roles.dev.agents.wikiIndex;

  # Merge two settings attrsets like `recursiveUpdate`, but concatenate lists
  # instead of letting the right-hand side replace them. This lets downstream
  # flakes append to `permissions.{allow,deny,ask}`, `hooks.<event>` and the
  # `sandbox` rule lists without having to redeclare the shared entries.
  mergeSettings =
    a: b:
    let
      mergeValue =
        x: y:
        if lib.isList x && lib.isList y then
          x ++ y
        else if lib.isAttrs x && lib.isAttrs y then
          mergeAttrs x y
        else
          y;
      mergeAttrs =
        x: y: x // lib.mapAttrs (name: value: if x ? ${name} then mergeValue x.${name} value else value) y;
    in
    mergeAttrs a b;

  # `additionalDirectories` turns the wiki into a working directory of every
  # session, so `/wiki` reads and writes it without `/add-dir` and without
  # tripping `permissions.blockReadsOutsideWorkingDirectories`. The key takes
  # plain directory paths, hence the interpolated home instead of a `~` entry
  # in settings_common.json.
  #
  # Hook commands are store paths, not `~/.claude/hooks/` files or bare names:
  # a container sandbox can hide `~/.claude` and lack the Home Manager profile
  # on PATH while still mounting the host's nix store.
  commonSettings = mergeSettings (lib.importJSON ./settings_common.json) {
    permissions.additionalDirectories = [ llmWiki.root ];
    # Packaged rather than `npx`, so rendering needs no route to registry.npmjs.org.
    statusLine = {
      type = "command";
      command = lib.getExe ccstatusline;
    };
    hooks = {
      SessionStart = [
        {
          matcher = "startup|resume|clear|compact";
          hooks = [
            {
              type = "command";
              command = wikiIndex;
            }
          ];
        }
      ];
      PostToolUse = [
        {
          matcher = "Edit|Write|MultiEdit|NotebookEdit";
          hooks = [ (simplifyNudgeHook "record") ];
        }
      ];
      Stop = [ { hooks = [ (simplifyNudgeHook "stop") ]; } ];
      UserPromptSubmit = [
        {
          hooks = [
            {
              type = "command";
              command = "${codegraph}/bin/codegraph prompt-hook";
            }
          ];
        }
      ];
    };
  };

  localEnv = (lib.importJSON ./settings_local.json).env;

  # Per-backend env overrides. `cloud` adds nothing (native Anthropic endpoint);
  # `container` talks to the same endpoint from inside a container sandbox.
  # `strata` is a local Strata server, with the timeouts of the local ollama.
  backendEnv = {
    cloud = { };
    container = { };
    local = localEnv;
    strata = localEnv // {
      ANTHROPIC_BASE_URL = "http://127.0.0.1:8080";
      ANTHROPIC_AUTH_TOKEN = "strata";
    };
    hyperion = (lib.importJSON ./settings_hyperion.json).env;
  };

  # Ask rules that must prompt in every backend, bypass included: the GitLab
  # writes that create or mutate merge requests. `settings_common.json` puts
  # them in `permissions.ask`; the container backend keeps only these.
  isGitlabWriteRule =
    rule:
    lib.any (prefix: lib.hasPrefix prefix rule) [
      "Bash(glab api "
      "Bash(glab mr create"
    ];

  # `container` and the backends listed in `containerBackends` run inside a
  # container sandbox.
  inContainer = backend: backend == "container" || lib.elem backend cfg.containerBackends;

  # Rewrite of a container backend's merged settings, for what a merge cannot
  # express: removing keys. It drops the host-only blocks — the bubblewrap
  # `sandbox` (the container is the boundary, and bubblewrap does not start
  # inside podman) and all `permissions.ask` rules but the GitLab writes
  # (content-scoped ask rules still prompt under bypass) — and makes bypass the
  # default mode. `statusLine` stays: the packaged renderer runs inside the
  # sandbox.
  # Mirrors nixcfg-home's microvm guest.
  finalizeContainer =
    settings:
    removeAttrs settings [ "sandbox" ]
    // {
      permissions = settings.permissions // {
        ask = lib.filter isGitlabWriteRule (settings.permissions.ask or [ ]);
        defaultMode = "bypassPermissions";
      };
    };

  # Full, self-contained merged settings for one backend: common + backend env
  # + extraSettings, with the container rewrite applied to a container backend.
  mergedSettingsFor =
    backend:
    let
      backendSettings = mergeSettings commonSettings { env = backendEnv.${backend}; };
      unified = mergeSettings (mergeSettings backendSettings cfg.extraSettings) (
        cfg.extraBackendSettings.${backend} or { }
      );
    in
    (if inContainer backend then finalizeContainer else lib.id) unified;

  # The default backend's settings become the Home Manager-managed settings.json
  # (see `programs.claude-code` below); the other backends get them as a store
  # file passed to `claude --settings`, which outranks that file.
  settingsFileFor =
    backend:
    pkgs.writeText "claude-settings-${backend}.json" (builtins.toJSON (mergedSettingsFor backend));

  # `claude-<backend>` wrapper pinning the backend's settings and MCP servers.
  # MCP servers no longer go through `--mcp-config`: `programs.claude-code.mcpServers`
  # writes them to the managed `.mcp.json`. The default backend reads the managed
  # settings.json and takes no `--settings`; every other backend pins its own file.
  wrapperFor =
    backend:
    pkgs.writeShellScriptBin "claude-${backend}" ''
      # `home.profileDirectory` puts ~/.nix-profile on PATH, which the Bash
      # sandbox does not materialize, leaving every Home Manager package
      # unreachable. Prepend the profile directory nix itself manages; the
      # path is absent where home-manager installs through the NixOS module.
      export PATH="$HOME/.local/state/nix/profiles/profile/bin:$PATH"

      ${lib.optionalString (!inContainer backend) ''
        # The sandbox masks a missing protected path with a `nodev` bind of
        # /dev/null, which opens with EACCES. Started in $HOME, the cwd-only
        # `.gitconfig` mask lands on ~/.gitconfig, which git probes as a global
        # config and aborts on. Naming the XDG file skips that probe. Not in a
        # container backend: it drops the `sandbox` block, so no mask exists,
        # the XDG file is absent inside the container, and pinning git there
        # hides the container's own `~/.gitconfig`.
        export GIT_CONFIG_GLOBAL="${config.xdg.configHome}/git/config"
      ''}

      exec ${claudeCfg.finalPackage}/bin/claude \
        ${lib.optionalString (backend != cfg.defaultBackend) "--settings ${settingsFileFor backend} "} \
        "$@"
    '';

  backendType = lib.types.enum [
    "cloud"
    "container"
    "local"
    "strata"
    "hyperion"
  ];
in
{
  options.custom.roles.dev.claudecode = {
    enable = lib.mkEnableOption "claude-code";
    backends = lib.mkOption {
      type = lib.types.listOf backendType;
      default = [
        "cloud"
        "hyperion"
      ];
      description = ''
        Backends to expose as `claude-<backend>` commands. Each is a wrapper
        around the managed `programs.claude-code` package. `cloud` uses the
        native Anthropic endpoint and reads the Home Manager-managed
        `settings.json`; `container` does too but passes a per-backend settings
        file with the host-only settings stripped for a run inside a container
        sandbox; `local` and `hyperion` point at ollama (see settings_local.json
        / settings_hyperion.json); `strata` points at a Strata server on
        127.0.0.1:8080 with the timeouts of `local`.
      '';
    };
    containerBackends = lib.mkOption {
      type = lib.types.listOf backendType;
      default = [ ];
      description = ''
        Backends besides `container` that run inside a container sandbox, such
        as `strata` launched through a sandbox launcher. Their settings get the
        `container` rewrite (no `sandbox` block, only the GitLab write `ask`
        rules, `bypassPermissions`) and their wrapper leaves
        `GIT_CONFIG_GLOBAL` unset.
      '';
    };
    defaultBackend = lib.mkOption {
      type = backendType;
      default = "cloud";
      description = ''
        Backend the bare `claude` shell alias resolves to. Must be listed in
        `backends`. Its settings become the managed `programs.claude-code`
        `settings.json`; the other backends still pass a per-backend file via
        `--settings`.
      '';
    };
    extraSettings = lib.mkOption {
      type = lib.types.attrs;
      default = { };
      description = ''
        Additional settings merged into every backend's settings on top of
        the common defaults. Lists are concatenated; all other keys follow
        `lib.recursiveUpdate` semantics (right-hand side wins).
      '';
    };
    extraBackendSettings = lib.mkOption {
      type = lib.types.attrsOf lib.types.attrs;
      default = { };
      description = ''
        Settings merged on top of `extraSettings` for a single backend, keyed
        by backend name. Holds what is bound to one endpoint rather than to the
        machine — model tags, context window — which set globally would follow
        `claude-cloud` to the Anthropic API and name a model it does not serve.
      '';
    };
    wrapperPackages = lib.mkOption {
      type = lib.types.attrsOf lib.types.package;
      readOnly = true;
      description = ''
        The generated `claude-<backend>` wrappers keyed by backend, for
        downstream launchers that wrap one of them (a sandbox launcher around
        `container`, say) without matching names in `home.packages`.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    custom = {
      # The herd runtime comes from `custom.roles.dev.agents.herd`; this role
      # only enables the modules the agents role does not own.
      programs.llm-wiki.enable = true;

      roles = {
        # Skills, the `/wiki` command, the codegraph MCP server and the shared
        # instructions live in `custom.roles.dev.agents` (see
        # `home/roles/dev/agents`), which wires them into both coding agents.
        dev.agents.enable = lib.mkDefault true;

        dev.claudecode.wrapperPackages = lib.genAttrs cfg.backends wrapperFor;

        # Agent microVM workspaces hold git checkouts, recoverable from their remotes.
        backup.excludes = [ "${config.home.homeDirectory}/microvm/*/workspace/" ];
      };
    };

    assertions = [
      {
        assertion = lib.elem cfg.defaultBackend cfg.backends;
        message = "custom.roles.dev.claudecode.defaultBackend (${cfg.defaultBackend}) must be listed in backends ([ ${lib.concatStringsSep " " cfg.backends} ]).";
      }
    ];

    # The backend-independent config (package, settings.json, seccomp) is handed
    # to Home Manager's Claude Code module; `custom.roles.dev.agents` adds the
    # instructions, skills, `/wiki` command and MCP servers it shares with opencode.
    # `mutableSettings` merges these into a writable `settings.json` and
    # preserves Claude Code's own edits. `configDir` follows Home Manager's default
    # (`$XDG_CONFIG_HOME/claude` when `home.preferXdgDirectories`, else `~/.claude`);
    # the seccomp files below key off it so they sit beside the rest of the config.
    programs.claude-code = {
      enable = true;
      package = claude-code;
      mutableSettings = true;

      settings = mergedSettingsFor cfg.defaultBackend;
    };

    home = {
      shellAliases.claude = "claude-${cfg.defaultBackend}";

      # Opts out of telemetry (codegraph and others) in shells; settings_common.json covers sessions.
      sessionVariables.DO_NOT_TRACK = "1";

      packages = [
        pkgs.gh
        pkgs.unstable.ccusage
        claude-agent-acp
        ccstatusline
        codegraph
      ]
      ++ lib.attrValues cfg.wrapperPackages
      # Only include seccomp on Linux - macOS uses native sandbox
      ++ lib.optionals isLinux [ claude-seccomp ];

      file = {
        # ccstatusline layout (statusLine command set in commonSettings).
        # Leading git-root-dir widget shows the project name.
        ".config/ccstatusline/settings.json".source = ./ccstatusline.json;
      }
      // lib.optionalAttrs isLinux {
        # Seccomp sandbox filter for Claude Code native sandbox, keyed off the
        # managed config directory so it follows `programs.claude-code.configDir`.
        "${claudeCfg.configDir}/seccomp/apply-seccomp".source =
          "${claude-seccomp}/share/claude-seccomp/apply-seccomp";
        "${claudeCfg.configDir}/seccomp/unix-block.bpf".source =
          "${claude-seccomp}/share/claude-seccomp/unix-block.bpf";
        # npm global fallback path (Claude Code UI check looks here before loading settings)
        ".npm/lib/node_modules/@anthropic-ai/sandbox-runtime/vendor/seccomp/x64/apply-seccomp".source =
          "${claude-seccomp}/share/claude-seccomp/apply-seccomp";
        ".npm/lib/node_modules/@anthropic-ai/sandbox-runtime/vendor/seccomp/x64/unix-block.bpf".source =
          "${claude-seccomp}/share/claude-seccomp/unix-block.bpf";
      };
    };
  };
}
