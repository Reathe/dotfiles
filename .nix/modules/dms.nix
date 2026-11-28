# Dux Shell (DMS, formerly DankMaterialShell): the bar/shell on niri, its login screen (dux-greeter) and the rest
# of the Dux suite: Files (also every app's file picker), Calendar and Search
{
  pkgs,
  unstable,
  ...
}:
let
  # The 2.x modules, from unstable: stable's dms-shell/dms-greeter were written for 1.x (they add dependencies 2.x
  # builds in) and stable has no dux-files/calendar/search modules. Each one's package defaults to pkgs.<name>,
  # which stable lacks, so every package below is set from unstable.
  unstableModule = path: "${unstable.path}/nixos/modules/${path}";
in
{
  imports = [
    ./niri.nix # the greeter runs on niri and logs into its session
    (unstableModule "programs/wayland/dux-shell.nix")
    (unstableModule "services/display-managers/dux-greeter.nix")
    (unstableModule "programs/dux-files.nix")
    (unstableModule "programs/dux-calendar.nix")
    (unstableModule "programs/dux-search.nix")
  ];
  # their options clash with the unstable modules' renames (programs.dms-shell → programs.dux-shell)
  disabledModules = [
    "programs/wayland/dms-shell.nix"
    "services/display-managers/dms-greeter.nix"
    "programs/dsearch.nix"
  ];

  programs.dux-shell = {
    enable = true;
    # Two `dms open` picker bugs left .exe files with no app to pick:
    # - it types files by Go's built-in table, where .exe is application/octet-stream, which no app claims:
    #   ask the freedesktop database for those instead
    # - it hides every NoDisplay handler but the shell's own, Wine's among them: list them all
    # If upstream changes either spot, --replace-fail stops the build; a fix made elsewhere would leave the patch
    # applying silently, so a new version warns until checked: drop the override, or bump 2.1.2.
    package =
      pkgs.lib.warnIf (unstable.dux-shell.version != "2.1.2")
        "dux-shell ${unstable.dux-shell.version}: check whether the open-with picker patch in dms.nix is still needed, then bump 2.1.2 there"
        (
          unstable.dux-shell.overrideAttrs (old: {
            postPatch = (old.postPatch or "") + ''
              substituteInPlace cmd/dms/commands_open.go \
                --replace-fail '"net/url"' '"net/url"; "os/exec"' \
                --replace-fail 'return mime.TypeByExtension(ext)' 'if t := mime.TypeByExtension(ext); t != "application/octet-stream" { return t }; out, _ := exec.Command("${pkgs.xdg-utils}/bin/xdg-mime", "query", "filetype", path).Output(); return strings.TrimSpace(string(out))'
              chmod u+w ../quickshell/Modals/AppPickerModal.qml
              substituteInPlace ../quickshell/Modals/AppPickerModal.qml \
                --replace-fail '!normId.startsWith("dev.duxlabs.shell.") || listedIds' 'listedIds'
            '';
          })
        );
    quickshell.package = unstable.quickshell; # the version 2.x is released against (the greeter follows it)
  };

  services.displayManager = {
    dux-greeter = {
      enable = true;
      package = unstable.dux-greeter;
      compositor = {
        name = "niri"; # Or "hyprland" or "sway"
        customConfig = ''
          output "DP-6" {
              mode "1920x1080@60"
              focus-at-startup
              scale 1
              transform "normal"
              position x=0 y=0
          }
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
    package = unstable.dux-files;
    portal.enable = true;
  };
  programs.niri.useNautilus = false; # on by default, it keeps Nautilus around for the GNOME portal's picker
  # without Nautilus, niri's module picks the GTK one
  xdg.portal.config.niri."org.freedesktop.impl.portal.FileChooser" = pkgs.lib.mkForce "dfiles";

  # The calendar app; its service is the backend for the DMS calendar's events (2.x dropped khal)
  programs.dux-calendar = {
    enable = true;
    package = unstable.dux-calendar;
    quickshell.package = unstable.quickshell;
    systemd.enable = true;
  };

  # The file index behind the launcher's file search
  programs.dux-search = {
    enable = true;
    package = unstable.dux-search;
  };

  # DMS's power profile switch; the 1.x module turned it on, the 2.x one doesn't
  services.power-profiles-daemon.enable = true;

  # the cursor theme DMS applies (cursorSettings in .settings.json); missing, it falls back silently
  environment.systemPackages = [ pkgs.phinger-cursors ];
  security.pam.services.greetd.enableGnomeKeyring = true; # unlock keyring on login (greetd, not dux-greeter, does the actual user auth)
}
