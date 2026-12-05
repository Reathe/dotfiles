# Windows apps: installers' Start Menu shortcuts become launcher entries, .exe files open with wine.
{
  pkgs,
  unstable,
  ...
}:
{
  users.users.raf.packages = with pkgs; [
    # Not staging: its winemenubuilder skipped them in testing ("no XDG-compliant desktop environment
    # detected"); stable has no such check.
    # nixpkgs bundles an older wine-mono than wine wants, so the first new prefix asks to download it
    # (cached in ~/.cache/wine after that).
    wineWow64Packages.stableFull
    # winetricks reads Wine's arch from the ELF header of `wine`, here a wrapper script, so it can't pick the
    # wine for 64-bit prefixes; point it at the binary. Its 64-bit warnings can't be acted on: this Wine
    # (new WoW64) makes no 32-bit prefixes.
    (winetricks.overrideAttrs (old: {
      postInstall = old.postInstall + ''
        wrapProgram $out/bin/winetricks \
          --set WINE_BIN ${wineWow64Packages.stableFull}/bin/.wine \
          --set W_NO_WIN64_WARNINGS 1
      '';
    }))
  ];

  # .exe is typed as this now; wine.desktop only claims an alias of its parent type, which openers don't follow
  xdg.mime.defaultApplications."application/vnd.microsoft.portable-executable" = "wine.desktop";

  # Wine never removes the launcher entries and icons it makes for Start Menu and Desktop shortcuts: drop those
  # whose shortcut is gone each time the shortcut folders change (an uninstall), and at login.
  # shortcut: subfolders aren't watched, so a shortcut deleted from a folder that stays waits for the next run
  systemd.user.services.wine-menu-cleanup = {
    description = "Remove Wine launcher entries whose shortcut is gone";
    wantedBy = [ "default.target" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${unstable.nushell}/bin/nu -n ${./wine-menu-cleanup.nu}";
    };
  };
  systemd.user.paths.wine-menu-cleanup = {
    wantedBy = [ "default.target" ];
    pathConfig.PathChanged = [
      "/home/raf/.wine/drive_c/ProgramData/Microsoft/Windows/Start Menu/Programs"
      "/home/raf/.wine/drive_c/users/raf/AppData/Roaming/Microsoft/Windows/Start Menu/Programs"
      "/home/raf/.wine/drive_c/users/Public/Desktop"
      "/home/raf/Desktop"
    ];
  };

  # One set of saves for all prefixes (~/.wine, Hydra's, Steam's): link each new prefix's save folders to
  # ~/.local/share/wine-saves as soon as its folder appears, and every prefix at login.
  systemd.user.services.wine-shared-saves = {
    description = "Point every Wine prefix's save folders at ~/.local/share/wine-saves";
    wantedBy = [ "default.target" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${unstable.nushell}/bin/nu -n ${./wine-shared-saves.nu}";
    };
  };
  systemd.user.paths.wine-shared-saves = {
    wantedBy = [ "default.target" ];
    pathConfig.PathChanged = [
      "/home/raf/.config/hydralauncher/wine-prefixes"
      "/home/raf/.local/share/Steam/steamapps/compatdata"
    ];
  };
}
