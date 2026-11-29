# Tailscale, with its tray icon (`tailscale systray`) in the DMS bar for every graphical session:
# status, peers, exit nodes, and Connect/Disconnect to bring the tailnet up or down without sudo
{ config, ... }:
{
  services.tailscale = {
    enable = true;
    # raf may run `tailscale up/down/set` without sudo, which the tray's menu needs
    extraSetFlags = [ "--operator=raf" ];
  };

  systemd.user.services.tailscale-systray = {
    description = "Tailscale tray icon";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    serviceConfig = {
      ExecStart = "${config.services.tailscale.package}/bin/tailscale systray";
      Restart = "always"; # it exits when tailscaled restarts
      RestartSec = 5;
    };
  };
}
