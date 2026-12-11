# Dux Shell (DMS, formerly DankMaterialShell): the bar/shell on niri, its login screen (dux-greeter) and the rest
# of the Dux suite: Files (also every app's file picker), Calendar and Search
{ pkgs, ... }:
{
  imports = [
    ./niri.nix # the greeter runs on niri and logs into its session
  ];

  programs.dux-shell = {
    enable = true;
    # Two `dms open` picker bugs left .exe files with no app to pick:
    # - it types files by Go's table (mailcap's, in nixpkgs), where .exe is application/octet-stream, which no app
    #   claims, and .msi, .bat and .lnk are missing: ask the freedesktop database for those instead
    # - it hides every NoDisplay handler but the shell's own, Wine's among them: list them all
    # If upstream changes either spot, --replace-fail stops the build; a fix made elsewhere would leave the patch
    # applying silently, so a new version warns until checked: drop the override, or bump 2.1.2.
    package =
      pkgs.lib.warnIf (pkgs.dux-shell.version != "2.1.2")
        "dux-shell ${pkgs.dux-shell.version}: check whether the open-with picker patch in dms.nix is still needed, then bump 2.1.2 there"
        (
          pkgs.dux-shell.overrideAttrs (old: {
            postPatch = (old.postPatch or "") + ''
              substituteInPlace cmd/dms/commands_open.go \
                --replace-fail '"net/url"' '"net/url"; "os/exec"' \
                --replace-fail 'return mime.TypeByExtension(ext)' 'if t := mime.TypeByExtension(ext); t != "" && t != "application/octet-stream" { return t }; out, _ := exec.Command("${pkgs.xdg-utils}/bin/xdg-mime", "query", "filetype", path).Output(); return strings.TrimSpace(string(out))'
              chmod u+w ../quickshell/Modals/AppPickerModal.qml
              substituteInPlace ../quickshell/Modals/AppPickerModal.qml \
                --replace-fail '!normId.startsWith("dev.duxlabs.shell.") || listedIds' 'listedIds'
            '';
          })
        );
  };

  services.displayManager = {
    dux-greeter = {
      enable = true;
      compositor = {
        name = "niri"; # Or "hyprland" or "sway"
        customConfig = ''
          hotkey-overlay {
              skip-at-startup
          }
        '';
      };
      # Sync your user's DMS theme with the greeter
      configHome = "/home/raf";
    };
    autoLogin = {
      enable = true;
      user = "raf";
    };
    defaultSession = "niri";
  };

  # The file manager, and the file picker for every app's open/save dialogs, through the portal
  programs.dux-files = {
    enable = true;
    portal.enable = true;
    # Upstream opens an executable .desktop file with an app (whatever "Open with" last used, nvim) and only runs it
    # from "Trust and run" on a non-executable one: run it. Same version guard as dux-shell above.
    package =
      pkgs.lib.warnIf (pkgs.dux-files.version != "2.1.2")
        "dux-files ${pkgs.dux-files.version}: check whether the .desktop launch patch in dms.nix is still needed, then bump 2.1.2 there"
        (
          pkgs.dux-files.overrideAttrs (old: {
            postPatch = old.postPatch + ''
              substituteInPlace core/internal/shellembed/dist/Modules/FileOpenFlow.qml \
                --replace-fail 'if (canRun && FilesFormat.isRunnable(' 'if (canRun && entry.isExecutable && entry.mime === "application/x-desktop") { AppsService.run(entry.path, response => flow.reportError(response)); return; } if (canRun && FilesFormat.isRunnable('
            '';
          })
        );
  };
  programs.niri.useNautilus = false; # on by default, it keeps Nautilus around for the GNOME portal's picker
  # without Nautilus, niri's module picks the GTK one
  xdg.portal.config.niri."org.freedesktop.impl.portal.FileChooser" = pkgs.lib.mkForce "dfiles";

  # The calendar app; its service is the backend for the DMS calendar's events (2.x dropped khal)
  programs.dux-calendar = {
    enable = true;
    systemd.enable = true;
  };

  # The file index behind the launcher's file search
  programs.dux-search = {
    enable = true;
  };

  # DMS's power profile switch; the 1.x module turned it on, the 2.x one doesn't
  services.power-profiles-daemon.enable = true;

  # the cursor theme DMS applies (cursorSettings in .settings.json); missing, it falls back silently
  environment.systemPackages = [ pkgs.phinger-cursors ];
  security.pam.services.greetd.enableGnomeKeyring = true; # unlock keyring on login (greetd, not dux-greeter, does the actual user auth)
}
