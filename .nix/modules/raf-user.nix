{
  pkgs,
  inputs,
  unstable,
  ...
}:
{
  # Programs whose setup outgrew a line or two, in .nix/modules/<theme>/. Not sorted: this order sets the system
  # package list's, and so which package wins a file both install
  imports = [
    ./desktop/dms.nix
    ./gaming/hydralauncher.nix
    ./desktop/kanata.nix
    ./desktop/niri.nix
    ./gaming/roblox.nix
    ./media/spicetify.nix
    ./gaming/steam.nix
    ./network/tailscale.nix
    ./desktop/voxtype.nix
    ./gaming/wine.nix
    ./media/jelly.nix
  ];

  # qBittorrent's listen port (Options > Connection): the router forwards it, the firewall must let peers in too
  networking.firewall.allowedTCPPorts = [ 18122 ];
  networking.firewall.allowedUDPPorts = [ 18122 ];

  # Define a user account. Don't forget to set a password with `passwd`.
  users.users.raf = {
    isNormalUser = true;
    description = "raf";
    extraGroups = [
      "wheel"
    ];
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINoK0Yz0b6ktXjUpbt9gtMwFI5jDHNrXfhUWzKekBvar bachourian@gmail.com"
    ];
    packages =
      (with pkgs; [
        # NixOS 26.11 (stable). Move a package to the unstable block below to use nixos-unstable instead.
        neovim
        carapace
        lazygit
        zellij
        cava
        chromium
        google-chrome
        vesktop
        git
        ghostty
        zoxide
        starship
        tlrc
        bat
        tree-sitter
        nerd-fonts.jetbrains-mono
        nodejs_24
        bws
        chezmoi
        gcc
        gh
        ripgrep
        fd
        unzip
        cargo
        statix
        nixfmt
        jujutsu
        fzf
        stylua
        # with nixfmt, stylua and nufmt: the formatters .fmt.nu runs (jj push refuses without them)
        taplo
        shfmt
        prettier
        markdownlint-cli2
        ruff
        rustfmt
        nix-search-tv
        television
        jjui
        plex-desktop
        telegram-desktop
        anydesk
        piper
        proton-vpn
        libreoffice
        yazi
        jellyfin-desktop
        libnotify
        wl-clipboard
        btop-cuda
        nvtopPackages.nvidia
        bitwarden-desktop
      ])
      ++ (with unstable; [
        # nixos-unstable. Move a package here to get the unstable version instead of 26.11.
        nushell
        nufmt # unstable: 26.05 has a March snapshot that drops comments and is not idempotent
        opencode
        codex
        claude-code
        qbittorrent
      ]);
  };

  programs = {
    ssh.startAgent = true; # prompts for the key's passphrase in the terminal
    nh = {
      enable = true;
      # its nushell completer uses the `{|spans|}` input nushell 0.117 deprecates; --replace-fail flags when to drop this
      package = pkgs.nh.overrideAttrs (old: {
        postInstall = old.postInstall + ''
          substituteInPlace $out/share/nushell/vendor/autoload/nh.nu \
            --replace-fail '{|spans|' '{|place| let spans = $place.command'
        '';
      });
      flake = "/home/raf/.local/share/chezmoi"; # NH_FLAKE, so `nh os switch` needs no path
      clean = {
        enable = true; # replaces nix.gc
        extraArgs = "--keep-since 30d --keep 5";
      };
    };
    claude-desktop = {
      enable = true;
      cowork.kvmUsers = [ "raf" ]; # /dev/kvm access for Cowork's micro-VM
    };
    direnv = {
      enable = true; # per-project envs from .envrc (hooked into nushell in config.nu)
      nix-direnv.enable = true; # cached `use flake` / `use nix`
    };
    amnezia-vpn.enable = true;
    localsend.enable = true; # also opens its port, 53317, to find and receive from devices on the LAN
    # `, ffprobe` runs a command from whichever package has it; nix-locate (prebuilt weekly index) also
    # backs nushell's command-not-found hook in config.nu
    nix-index-database.comma.enable = true;
  };

  services = {
    ratbagd.enable = true; # for logitech mouse
    gnome.gnome-keyring.enable = true; # secret service
    gnome.gcr-ssh-agent.enable = false; # its ssh-add spins on the passphrased key with no prompter; programs.ssh.startAgent instead
    # nix-flatpak (flake.nix) installs services.flatpak.packages from Flathub at activation (Sober: roblox.nix)
    flatpak = {
      enable = true;
      update.auto.enable = true; # weekly
    };
    cloudflare-warp.enable = true;
  };

  environment = {
    systemPackages =
      (with pkgs; [
        uv
        papirus-icon-theme
      ])
      ++ (with unstable; [ ]);

    variables = {
      TERMINAL = "ghostty";
    };
  };

  services.gvfs.enable = true; # trash, phones and network places for GTK apps

  security.polkit.enable = true; # polkit
}
