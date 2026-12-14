{
  lib,
  osConfig,
  ...
}: let
  # GPU-ownership switch on the homelab server
  # (modules/server/ai-stack.nix). zsh.nix is shared by both homes, so
  # make the aliases host-aware: from xps the switch is one ssh away
  # (`-t` gives sudo its password prompt), on the server itself it runs
  # locally — the `server` ssh host alias is xps-only
  # (modules/desktop/ssh.nix).
  onServer = (osConfig.networking.hostName or "") == "server";
  gpu = cmd:
    if onServer
    then "sudo systemctl ${cmd}"
    else "ssh -t server sudo systemctl ${cmd}";
  # Labeled status — bare `systemctl is-active` prints two unlabeled
  # words in unit order, which reads as nonsense. Also shows the CUDA
  # residents so the "GPU actually free" question is answered directly.
  # removeSuffix: the indented string keeps its trailing newline, which
  # would embed a real newline in the alias value (ugly .zshrc, and
  # `gpu-status | grep …` would re-parse into a broken pipeline).
  gpuStatus = lib.removeSuffix "\n" ''
    for u in ai-stack.target immich-machine-learning.service; do printf "%-32s %s\n" "$u" "$(systemctl is-active "$u")"; done; apps=$(nvidia-smi --query-compute-apps=pid,process_name --format=csv,noheader 2>/dev/null); echo "cuda residents: ''${apps:-none}"
  '';
in {
  programs.zsh = {
    enable = true;

    # ── Behaviour ────────────────────────────────────────────────
    autocd = true;

    # ── History ──────────────────────────────────────────────────
    history = {
      path = "$HOME/.zsh_history";
      # HM defaults ignoreDups to true (a bare removal is a no-op);
      # HIST_IGNORE_ALL_DUPS subsumes consecutive-dup suppression.
      ignoreDups = false;
      ignoreAllDups = true;
      ignoreSpace = true;
    };

    # ── History substring search ─────────────────────────────────
    historySubstringSearch = {
      enable = true;
    };

    # ── Aliases ──────────────────────────────────────────────────
    shellAliases = {
      ".." = "cd ..";
      "..." = "cd ../..";
      "...." = "cd ../../..";
      grep = "grep --color=auto";
      ip = "ip -color=auto";
      diff = "diff --color=auto";
      mkdir = "mkdir -p";

      # Homelab GPU switch: hand the GPU to the AI stack / back to
      # immich-ML (restored within ~1 min, or start it yourself).
      "gpu-ai" = gpu "start ai-stack";
      "gpu-immich" = gpu "stop ai-stack";
      "gpu-status" =
        if onServer
        then gpuStatus
        else "ssh server ${lib.escapeShellArg gpuStatus}";
    };

    # ── Oh-My-Zsh ────────────────────────────────────────────────
    oh-my-zsh = {
      enable = true;
      theme = "gnzh";
      plugins = [
        "git"
        "sudo"
        "colored-man-pages"
        "extract"
      ];
    };

    # ── Autosuggestions ──────────────────────────────────────────
    autosuggestion = {
      enable = true;
      strategy = [
        "history"
        "completion"
      ];
    };

    # ── Syntax highlighting ──────────────────────────────────────
    syntaxHighlighting = {
      enable = true;
    };

    # ── .zshrc content (ordered init) ────────────────────────────
    initContent = lib.mkMerge [
      # Order 550: before compinit (autocorrection)
      (lib.mkOrder 550 ''
        # Autocorrect minor typos (e.g. "sl" → "ls")
        ENABLE_CORRECTION="true"
      '')

      # Order 1000: general config (completion, prompt, bindkeys)
      ''
        # ── Environment variables ───────────────────────────────
        # Force proton-pass-cli to use D-Bus Secret Service instead of
        # the kernel keyring, which fails with EACCES on Linux 7.x.
        export PROTON_PASS_LINUX_KEYRING="dbus"

        # ── Bitwarden CLI ───────────────────────────────────────
        # `bwu` captures the session key straight into BW_SESSION via
        # command substitution: the key never lands on the command
        # line, so it cannot end up in ~/.zsh_history (persisted).
        # Session lives in the shell env only; `bw lock` or
        # `unset BW_SESSION` when done.
        bwu() { export BW_SESSION="$(bw unlock --raw)"; }
        # Lock when done: invalidates the session and clears the env var.
        bwl() { bw lock; unset BW_SESSION; }

        # ── Completion ──────────────────────────────────────────
        # Case-insensitive completion
        zstyle ':completion:*' matcher-list 'm:{a-z}={A-Z}' 'm:{A-Z}={a-z}'

        # Menu-based selection on second <Tab>
        zstyle ':completion:*' menu select
        zstyle ':completion:*' group-name ""
        zstyle ':completion:*:descriptions' format '%F{yellow}-- %d --%f'
        zstyle ':completion:*:warnings' format '%F{red}no matches%f'

        # ── Virtual-env prompt indicator ────────────────────────
        if [[ -n $IN_NIX_SHELL || -n $DIRENV_DIR ]]; then
          export VIRTUAL_ENV_DISABLE_PROMPT=1
        fi

        # ── Key bindings ────────────────────────────────────────
        bindkey '^[[1;5D' backward-word
        bindkey '^[[1;5C' forward-word
        bindkey '^[[H' beginning-of-line
        bindkey '^[[F' end-of-line
        bindkey '^[[3~' delete-char

        # devenv — only the desktop home installs it (devenv.nix), so
        # guard: on the server this would error in every shell
        if command -v devenv > /dev/null 2>&1; then
          eval "$(devenv hook zsh)"
        fi
      ''

      # ── Foot shell integration ───────────────────────────────────
      (lib.mkOrder 1200 ''
        # OSC-7: report current working directory to foot
        function osc7-pwd() {
          emulate -L zsh
          setopt extendedglob
          local LC_ALL=C
          printf '\e]7;file://%s%s\e\\' $HOST ''${PWD//(#m)([^@-Za-z&-;_~])/%''${(l:2::0:)$(([##16]#MATCH))}}
        }
        function chpwd-osc7-pwd() {
          (( ZSH_SUBSHELL )) || osc7-pwd
        }
        add-zsh-hook -Uz chpwd chpwd-osc7-pwd

        # OSC-133: prompt markers for jumping between prompts (Ctrl+Shift+z/x)
        function precmd() {
          print -Pn "\e]133;A\e\\"
        }
        function preexec() {
          print -n "\e]133;C\e\\"
        }
      '')
    ];
  };

  # ── Persistence ────────────────────────────────────────────────
  home.persistence."/persist" = {
    directories = [
      ".zsh"
    ];

    files = [
      ".zsh_history"
    ];
  };
}
