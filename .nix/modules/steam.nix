# Steam, and gamemode for its games
{
  unstable,
  ...
}:
{
  programs = {
    steam = {
      enable = true;
      remotePlay.openFirewall = true; # Open ports in the firewall for Steam Remote Play
      dedicatedServer.openFirewall = true; # Open ports in the firewall for Source Dedicated Server
      localNetworkGameTransfers.openFirewall = true; # Open ports in the firewall for Steam Local Network Game Transfers
      extraCompatPackages = with unstable; [
        proton-ge-bin
      ];
    };
    gamemode.enable = true; # per game in Steam: launch options `gamemoderun %command%`
  };
  users.users.raf.extraGroups = [
    "gamemode" # gamemode's polkit rule lets this group change the CPU governor without a password
  ];
}
