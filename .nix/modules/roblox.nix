# Roblox: the player is Sober (ships only as a Flatpak), Studio runs under Wine through Vinegar
{ pkgs, ... }:
{
  users.users.raf.packages = [ pkgs.vinegar ];
  services.flatpak.packages = [ "org.vinegarhq.Sober" ];
}
