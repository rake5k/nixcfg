{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.custom.roles.dev.agents;

  inherit (lib)
    mkEnableOption
    mkIf
    mkOption
    types
    ;

  # Wiring is guarded on each agent's own module being on: enabling either
  # `custom.roles.dev.{claudecode,opencode}` pulls this role in (see those files),
  # and a host that runs one agent leaves the other's assignments as unevaluated
  # conditions. Same idiom as `custom.programs.herdr`.
  claudeEnabled = config.programs.claude-code.enable or false;
  opencodeEnabled = config.programs.opencode.enable or false;

  # Pinned here rather than in `codegraph install`'s output: the MCP server below,
  # claude-code's `codegraph prompt-hook` hook and the guidance in `../codegraph.md`
  # all come from the same package, so one version serves every agent.
  codegraph = pkgs.unstable.codegraph;

  # The `/wiki` command file, built by `custom.programs.llm-wiki` and linked
  # into both agents' command directories.
  wikiCommand = config.custom.programs.llm-wiki.command;

  # The wiki routing index both agents inject at session start, packaged once so
  # claudecode's `SessionStart` hook and opencode's `wiki-index` plugin call the same
  # store path. `writeShellApplication` rather than `bash <script>`: a container sandbox
  # hides the Home Manager profile, so the `find`, `awk`, `sed` and `git` the script
  # shells out to have to come from its own closure.
  wikiIndex = pkgs.writeShellApplication {
    name = "wiki-index";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.findutils
      pkgs.gawk
      pkgs.git
      pkgs.gnugrep
      pkgs.gnused
    ];
    text = builtins.readFile ./hooks/wiki-index.sh;
  };

  # Skills cherry-picked from the ponytail plugin (v5.3.3), without its hooks: the
  # plugin is installed only at project/local scope, so a user-scope session has
  # nothing else to fall back on. Only the two with dispatch counters at user
  # scope, plus the mode skill; `ponytail-gain` and `ponytail-debt` were reached
  # through the plugin's own namespaced copies, so seeding them would add entries
  # to every session for skills that never run there.
  ponytail = pkgs.fetchFromGitHub {
    owner = "DietrichGebert";
    repo = "ponytail";
    rev = "96608e078b2d5ea607c5c3b8b5a54d1c1fba6846";
    hash = "sha256-PhPtZbeX2wBp19GtWRy+fV93+fFYZe5S487eXPDl/us=";
  };

  # Skills from mattpocock/skills (plugin v1.3.1), seeded in place of the
  # mattpocock-skills plugin, which settings_common.json disables. Values are the
  # repo's group directories. The plugin's own `code-review` is left out: a bare
  # skill of that name would collide with the skill claude-code bundles.
  mattpocockSkills = pkgs.fetchFromGitHub {
    owner = "mattpocock";
    repo = "skills";
    rev = "49dd158d1076134a641b33efb035946536778336";
    hash = "sha256-NljCSZNI3sZ+vbCw7pRdrwR7try4BxOFp4gdjuWYtzs=";
  };

  securityAudit = pkgs.fetchFromGitHub {
    owner = "cloudflare";
    repo = "security-audit-skill";
    rev = "c1c8a8c1471069fb0e188eeaff69b8e8db6564a8";
    hash = "sha256-oVVACjotkHvllQGxEP8yWaEt4c3GxT0d909TUM5P3NM=";
  };

  # Honey (honey-for-devs v1.4.0), plugin and hooks both off: only
  # `/honey-compress` stays, and it needs nothing from the plugin once
  # `honeySkill` bakes the store paths for `bin/check.js` and node into its SKILL.md.
  honey = pkgs.fetchFromGitHub {
    owner = "Green-PT";
    repo = "honey-for-devs";
    rev = "cc82b7e7250a8295b4ba556e0aa291d78a9ed38a";
    hash = "sha256-ZYPoMSOjwfYEWMbqHC7XFTDfNtuKQ+ABbQHz+qmuqMk=";
  };
  honeyNode = lib.getExe pkgs.nodejs;
  # Skills calling the plugin's scripts get the plugin root and node as store paths.
  honeySkill =
    name:
    pkgs.runCommand "honey-skill-${name}" { pluginRootVar = "\${CLAUDE_PLUGIN_ROOT}"; } ''
      cp -r ${honey}/skills/${name} $out
      chmod -R u+w $out
      if grep -qF "$pluginRootVar" $out/SKILL.md; then
        substituteInPlace $out/SKILL.md \
          --replace-fail "$pluginRootVar" ${honey} \
          --replace-fail '`node ' '`${honeyNode} '
      fi
    '';

  # Shared rules, then the notes only that agent can act on, then the codegraph
  # guidance both use. Both modules take a string here rather than a path because
  # the three files go in one piece of context.
  contextFor =
    own:
    lib.concatStringsSep "\n" [
      (builtins.readFile ./instructions.md)
      (builtins.readFile own)
      (builtins.readFile ../codegraph.md)
    ];

in

{
  options.custom.roles.dev.agents = {
    enable = mkEnableOption "the config the coding agents share: skills, the /wiki command, MCP servers, instructions, wiki index";

    herd = mkOption {
      type = types.enum [
        "tui"
        "core"
      ];
      default = "core";
      description = ''
        Which herd runtime the dev roles enable: `core` — herdr-core (`hc`), the
        runtime the Herdr desktop app and the mobile apps speak — or `tui`, the
        herdr TUI whose own server those apps cannot see. Enables
        `custom.programs.herdr-core` or `custom.programs.herdr` accordingly;
        each module installs its CLI and links its own agent skill.
      '';
    };

    skills = mkOption {
      type = types.attrsOf (types.either types.path types.lines);
      default = {
        commit = ./skills/commit;
        updating-nixcfg = ./skills/updating-nixcfg;
        security-audit = "${securityAudit}/skills/security-audit";
        honey-compress = honeySkill "honey-compress";
        ponytail = "${ponytail}/skills/ponytail";
        ponytail-audit = "${ponytail}/skills/ponytail-audit";
        ponytail-review = "${ponytail}/skills/ponytail-review";
        domain-modeling = "${mattpocockSkills}/skills/engineering/domain-modeling";
        grill-me = "${mattpocockSkills}/skills/productivity/grill-me";
        grill-with-docs = "${mattpocockSkills}/skills/engineering/grill-with-docs";
        grilling = "${mattpocockSkills}/skills/productivity/grilling";
        implement-spec = "${mattpocockSkills}/skills/engineering/implement-spec";
        setup-matt-pocock-skills = "${mattpocockSkills}/skills/engineering/setup-matt-pocock-skills";
        to-spec = "${mattpocockSkills}/skills/engineering/to-spec";
        tdd = "${mattpocockSkills}/skills/engineering/tdd";
      };
      description = ''
        Skills seeded into every enabled coding agent, keyed by the name the
        attribute becomes in each agent's skills directory; the values are skill
        directories, `SKILL.md` files or inline markdown. Add a machine- or
        employer-specific skill with `custom.roles.dev.agents.skills.<name> = ...`
        rather than by setting `programs.{claude-code,opencode}.skills` directly.
        `custom.programs.herdr` and `custom.programs.herdr-core` link their own
        skills, and
        `programs.claude-code.skillOverrides` hides a seeded one per backend without
        dropping the seed.
      '';
    };

    wikiIndex = mkOption {
      type = types.path;
      readOnly = true;
      default = wikiIndex;
      description = ''
        The wiki routing index, injected at session start by each agent: claudecode
        registers it as a `SessionStart` hook, opencode's `wiki-index` plugin execs it
        and pushes its output into the system prompt. Read-only; what it prints is steered
        by `LLM_WIKI_ROOT` and `LLM_WIKI_INDEX_MAX_CHARS` in the agent's environment.
      '';
    };
  };

  config = mkIf cfg.enable {
    # One herd runtime per host, chosen by `herd`; the roles no longer enable
    # either module themselves.
    custom.programs = {
      herdr.enable = mkIf (cfg.herd == "tui") true;
      herdr-core.enable = mkIf (cfg.herd == "core") true;
    };

    programs = {
      # One declaration, one version, for every agent Home Manager integrates:
      # claude-code writes it into the generated `hm` plugin's `.mcp.json`, so its
      # tools stay namespaced `mcp__plugin_hm_codegraph__*` (the allow rule in
      # settings_common.json), and opencode writes it into `settings.mcp`. A store
      # path rather than a bare `codegraph` keeps the server reachable where a
      # container sandbox hides the Home Manager profile.
      mcp = {
        enable = true;
        servers.codegraph = {
          command = "${codegraph}/bin/codegraph";
          args = [
            "serve"
            "--mcp"
          ];
        };
      };

      claude-code = {
        enableMcpIntegration = mkIf claudeEnabled true;
        context = mkIf claudeEnabled (contextFor ../claudecode/CLAUDE.md);
        skills = mkIf claudeEnabled cfg.skills;
        commands.wiki = mkIf claudeEnabled wikiCommand;
      };

      opencode = {
        enableMcpIntegration = mkIf opencodeEnabled true;
        context = mkIf opencodeEnabled (contextFor ../opencode/instructions.md);
        skills = mkIf opencodeEnabled cfg.skills;
      };
    };

    # The same `/wiki` command file for opencode. Not `programs.opencode.commands`:
    # that option separates a literal path from a string with `lib.isPath`, so a
    # store path coming from an option lands in the `text` branch and Home Manager
    # rejects it as file content; `programs.claude-code.commands` accepts store
    # paths, hence the asymmetry above.
    xdg.configFile = mkIf opencodeEnabled {
      "opencode/commands/wiki.md".source = wikiCommand;
    };
  };
}
