# DankMaterialShell: the bar/shell on niri (dms-shell) and its login screen (dms-greeter)
{
  pkgs,
  unstable,
  ...
}:
{
  imports = [ ./niri.nix ]; # the greeter runs on niri and logs into its session

  programs.dms-shell = {
    enable = true;
    # Two `dms open` picker bugs left .exe files with no app to pick:
    # - it types files by Go's built-in table, where .exe is application/octet-stream, which no app claims:
    #   ask the freedesktop database for those instead
    # - it hides every NoDisplay handler but the shell's own, Wine's among them: list them all
    # If upstream changes either spot, --replace-fail stops the build; a fix made elsewhere would leave the patch
    # applying silently, so a new version warns until checked: drop the override, or bump 2.1.2.
    package =
      pkgs.lib.warnIf (unstable.dms-shell.version != "2.1.2")
        "dms-shell ${unstable.dms-shell.version}: check whether the open-with picker patch in dms.nix is still needed, then bump 2.1.2 there"
        (
          unstable.dms-shell.overrideAttrs (old: {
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

    systemd = {
      enable = true; # Systemd service for auto-start
      restartIfChanged = true; # Auto-restart dms.service when dms-shell changes
    };

    # Core features
    enableSystemMonitoring = true; # System monitoring widgets (dgop)
    enableVPN = true; # VPN management widget
    enableDynamicTheming = true; # Wallpaper-based theming (matugen)
    enableAudioWavelength = true; # Audio visualizer (cava)
    enableCalendarEvents = true; # Calendar integration (khal)
    enableClipboardPaste = true; # Pasting from the clipboard history (wtype)
  };

  services.displayManager = {
    dms-greeter = {
      enable = true;
      package = unstable.dms-greeter;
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
      # Sync your user's DankMaterialShell theme with the greeter. You'll probably want this
      configHome = "/home/raf";
    };
    autoLogin = {
      enable = true;
      user = "raf";
    };
    defaultSession = "niri";
  };
  # the cursor theme DMS applies (cursorSettings in .settings.json); missing, it falls back silently
  environment.systemPackages = [
    pkgs.phinger-cursors
    unstable.dux-files
  ];

  # The DMS file picker (Dux Files) for every app's open/save dialogs, through the portal. Stable nixpkgs has no
  # programs.dux-files module yet, so this is what unstable's does with portal.enable.
  services.dbus.packages = [ unstable.dux-files ];
  xdg.portal.extraPortals = [ unstable.dux-files ];
  programs.niri.useNautilus = false; # on by default, it keeps Nautilus around for the GNOME portal's picker
  # without Nautilus, niri's module picks the GTK one
  xdg.portal.config.niri."org.freedesktop.impl.portal.FileChooser" = pkgs.lib.mkForce "dfiles";
  security.pam.services.greetd.enableGnomeKeyring = true; # unlock keyring on login (greetd, not dms-greeter, does the actual user auth)
}
