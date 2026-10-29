# Voxtype: push-to-talk voice-to-text (hotkey PAUSE)
{
  pkgs,
  unstable,
  ...
}:
{
  users.users.raf = {
    extraGroups = [ "input" ]; # evdev access for voxtype's push-to-talk hotkey watcher
    packages = [
      unstable.voxtype-vulkan
      # pactl only (pipewire-pulse is the server): the voxtype DMS bar widget's mic bars need it on PATH;
      # the daemon's own wrapper already has it
      pkgs.pulseaudio
    ];
  };

  systemd.user.services.voxtype = {
    description = "Voxtype push-to-talk voice-to-text daemon";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    serviceConfig = {
      # voxtype scans /dev/input/ once at startup and never rescans. kanata-desktop.service
      # (a system service) grabs the physical keyboard exclusively and re-emits through a
      # virtual "kanata" device, so voxtype must see that device in its initial scan — otherwise
      # once kanata later grabs the keyboard, the PAUSE hotkey stops reaching voxtype for good.
      ExecStartPre = "${pkgs.bash}/bin/bash -c 'for i in $(seq 1 100); do [ -e /run/kanata-desktop/desktop ] && exit 0; sleep 0.1; done; exit 0'";
      ExecStart = "${unstable.voxtype-vulkan}/bin/voxtype";
      Restart = "on-failure";
      # back off so a transient failure (e.g. config missing mid `chezmoi apply`) doesn't hit
      # the default 5-starts-in-10s limit and leave the daemon dead until a manual restart
      RestartSec = 5;
    };
  };
}
