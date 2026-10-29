{
  pkgs,
  inputs,
  unstable,
  ...
}:
{
  # Programs whose setup outgrew a line or two
  imports = [
    ./dms.nix
    ./kanata.nix
    ./spicetify.nix
    ./voxtype.nix
    ./wine.nix
  ];

  # Define a user account. Don't forget to set a password with `passwd`.
  users.users.raf = {
    isNormalUser = true;
    description = "raf";
    extraGroups = [
      "wheel"
      "gamemode" # gamemode's polkit rule lets this group change the CPU governor without a password
    ];
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINoK0Yz0b6ktXjUpbt9gtMwFI5jDHNrXfhUWzKekBvar bachourian@gmail.com"
    ];
    packages =
      (with pkgs; [
        # NixOS 26.05 (stable). Move a package to the unstable block below to use nixos-unstable instead.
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
        nix-search-tv
        television
        vesktop
        jjui
        plex-desktop
        telegram-desktop
        anydesk
        piper
        proton-vpn
        open-webui
        lmstudio
        libreoffice
        yazi
        nautilus
        pulseaudio # pactl only (pipewire-pulse is the server): the voxtype bar widget's mic bars need it
        jellyfin-desktop
        libnotify
        wl-clipboard # also lets waydroid share the clipboard with the desktop
        vinegar # Roblox Studio under Wine (wine.nix); the player is Sober (services.flatpak below)
        btop-cuda
        nvtopPackages.nvidia
      ])
      ++ (with unstable; [
        # nixos-unstable. Move a package here to get the unstable version instead of 26.05.
        neovim
        nushell
        carapace # unstable to match nushell: 26.05's carapace emits a completer nushell deprecated
        nufmt # unstable: 26.05 has a March snapshot that drops comments and is not idempotent
        lazygit
        zellij
        opencode
        codex
        claude-code
        chromium
        google-chrome
        cava
      ]);
  };

  programs = {
    nh = {
      enable = true;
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
    niri.enable = true;
    direnv = {
      enable = true; # per-project envs from .envrc (hooked into nushell in config.nu)
      nix-direnv.enable = true; # cached `use flake` / `use nix`
    };
    amnezia-vpn.enable = true;
    # `, ffprobe` runs a command from whichever package has it; nix-locate (prebuilt weekly index) also
    # backs nushell's command-not-found hook in config.nu
    nix-index-database.comma.enable = true;
    steam = {
      enable = true;
      remotePlay.openFirewall = true; # Open ports in the firewall for Steam Remote Play
      dedicatedServer.openFirewall = true; # Open ports in the firewall for Source Dedicated Server
      localNetworkGameTransfers.openFirewall = true; # Open ports in the firewall for Steam Local Network Game Transfers
    };
    gamemode.enable = true; # per game in Steam: launch options `gamemoderun %command%`
  };

  services = {
    ratbagd.enable = true; # for logitech mouse
    tailscale = {
      enable = true;
      # Enable tailscale at startup
      # use tailscale login
    };
    gnome.gnome-keyring.enable = true; # secret service
    # nix-flatpak (flake.nix) installs these from Flathub at activation
    flatpak = {
      enable = true;
      packages = [ "org.vinegarhq.Sober" ]; # Roblox player: ships only as a Flatpak
      update.auto.enable = true; # weekly
    };
    ollama = {
      enable = true;
      package = unstable.ollama-cuda; # not overridden, so cache.nixos-cuda.org has it (common.nix)
    };
  };

  environment = {
    systemPackages =
      (with pkgs; [
        uv
        xwayland-satellite # xwayland support
        papirus-icon-theme
        phinger-cursors
        inputs.zen-browser.packages.${pkgs.stdenv.hostPlatform.system}.default
        kdePackages.qtsvg
      ])
      ++ (with unstable; [ ]);

    variables = {
      TERMINAL = "ghostty";
    };
  };

  services.gvfs.enable = true; # Nautilus's trash, phones and network places
  programs.nautilus-open-any-terminal = {
    enable = true;
    terminal = "ghostty";
  };

  xdg.portal = {
    enable = true;
    #xdgOpenUsePortal = true;
    extraPortals = [
      pkgs.xdg-desktop-portal-gtk
    ];
  };
  security.polkit.enable = true; # polkit
}
