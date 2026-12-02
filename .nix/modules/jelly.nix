{ config, pkgs, ... }:

let
  mediaUser = "raf"; # Replace with your actual username
  mediaDir = "/srv/media";
in
{
  # Create a shared 'media' group and add your user
  users.groups.media = { };
  users.users.${mediaUser}.extraGroups = [ "media" ];

  # Create folders & enforce permissions automatically
  systemd.tmpfiles.rules = [
    # 'd' creates the directory if missing and sets permissions (2775 = setgid + rwx for owner/group)
    "d ${mediaDir} 2775 ${mediaUser} media -"
    "d ${mediaDir}/movies 2775 ${mediaUser} media -"
    "d ${mediaDir}/shows 2775 ${mediaUser} media -"
    "d ${mediaDir}/music 2775 ${mediaUser} media -"
  ];

  services.jellyfin = {
    enable = true;
    openFirewall = true;
    group = "media";
  };
}
