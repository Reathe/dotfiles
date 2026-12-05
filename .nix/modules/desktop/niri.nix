# niri, the Wayland compositor (its config: dot_config/niri)
{ pkgs, ... }:
{
  programs.niri.enable = true;
  environment.systemPackages = [ pkgs.xwayland-satellite ]; # xwayland support

  # niri's portal config falls back to gtk and uses it for Access and Notification, but its module only adds gnome's
  xdg.portal = {
    enable = true;
    #xdgOpenUsePortal = true;
    extraPortals = [
      pkgs.xdg-desktop-portal-gtk
    ];
  };
}
