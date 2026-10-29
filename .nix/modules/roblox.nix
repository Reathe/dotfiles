# Roblox: the player is Sober (ships only as a Flatpak), Studio runs under Wine through Vinegar
{ pkgs, ... }:
{
  users.users.raf.packages = [ pkgs.vinegar ];
  # nix-flatpak drops the package list silently while flatpak is off, so enable it here too
  services.flatpak.enable = true;
  services.flatpak.packages = [ "org.vinegarhq.Sober" ];
}
