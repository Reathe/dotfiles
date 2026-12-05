# SPAM Remote (~/code/spam-client): play SPAM from the phone over Tailscale. Its launcher serves the phone app,
# starts the game through Steam on request, forwards the rest to the BepInEx mod inside the game (localhost:8791)
# and keeps the desktop awake while a phone is connected.
{ config, pkgs, ... }:
{
  # 8790: plain HTTP; 443: the same over HTTPS (tailscale serve, below), which Android needs to install it as an app
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [
    443
    8790
  ];

  # https://nixos.<tailnet>.ts.net → the launcher; tailscaled keeps the setting, this just asserts it
  systemd.services.spam-remote-https = {
    description = "Tailscale HTTPS for SPAM Remote";
    after = [ "tailscaled.service" ];
    wants = [ "tailscaled.service" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      # skipped, not failed, while tailscale is disconnected (tray/`tailscale down`): it would loop and fail every switch
      ExecCondition = "${config.services.tailscale.package}/bin/tailscale status --peers=false";
      ExecStart = "${config.services.tailscale.package}/bin/tailscale serve --bg --https=443 http://127.0.0.1:8790";
      Restart = "on-failure"; # tailscaled may not be up yet
      RestartSec = 10;
    };
  };

  systemd.user.services.spam-remote = {
    description = "SPAM Remote launcher";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ]; # the game it starts needs niri's WAYLAND_DISPLAY and DISPLAY
    path = [ "/run/current-system/sw" ]; # steam, systemd-run, systemd-inhibit
    serviceConfig = {
      ExecStart = "${pkgs.python3}/bin/python3 %h/code/spam-client/launcher.py";
      Restart = "on-failure";
    };
  };
}
