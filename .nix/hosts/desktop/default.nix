{ pkgs, ... }:
{
  imports = [
    ../../modules/common.nix
    ../../modules/raf-user.nix
    ./boot.nix
    ./hardware-configuration.nix
    ./nvidia.nix
    ./ollama.nix
    ./spam-remote.nix
    ./spam-engine.nix
    ./sunshine.nix
    ./waydroid.nix
    ./windows-vm.nix
    ./xbox-bluetooth-sync.nix
  ];

  # Define your hostname.
  networking.hostName = "nixos";

  # Enable networking.
  networking.networkmanager.enable = true;

  users.users.raf.extraGroups = [
    "networkmanager"
  ];

  # Ensure X11 is disabled.
  services.xserver.enable = false;
  hardware.graphics.enable = true; # both GPUs (Waydroid renders on the AMD iGPU)

  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
    settings = {
      General = {
        # Shows battery charge of connected devices on supported
        # Bluetooth adapters. Defaults to 'false'.
        Experimental = true;
        # When enabled other devices can connect faster to us, however
        # the tradeoff is increased power consumption. Defaults to
        # 'false'.
        FastConnectable = true;
      };
    };
  };
  hardware.xone.enable = true; # support for the xbox controller USB dongle

  # compressed swap in RAM, used before the swapfile (higher priority)
  zramSwap.enable = true;
  # SSD, peripheral and board firmware through fwupdmgr
  services.fwupd.enable = true;

  # Let the browser (WebHID) open the MAD60's hidraw nodes so hub.f.gg can configure it.
  # uaccess must be tagged before 73-seat-late.rules, so this can't go in extraRules (99-local).
  services.udev.packages = [
    (pkgs.writeTextDir "lib/udev/rules.d/70-madlions.rules" ''
      KERNEL=="hidraw*", SUBSYSTEM=="hidraw", ATTRS{idVendor}=="373b", TAG+="uaccess"
    '')
  ];

  # Enable CUPS to print documents.
  services.printing.enable = true;

  services.udisks2.enable = true;

  # NTFS drive "Crucial P2", through ntfs-3g: the kernel's ntfs3 fails to load its $BadClus,
  # then marks the volume dirty.
  boot.supportedFilesystems = [ "ntfs" ];
  fileSystems."/mnt/crucial" = {
    device = "/dev/disk/by-partuuid/5bdc5a40-839c-427d-a047-63d05725f5ba";
    fsType = "ntfs-3g";
    options = [
      "rw"
      "uid=1000"
      "nofail"
    ];
  };
  # Windows' C:, at a fixed place for the link below
  fileSystems."/mnt/windows" = {
    device = "/dev/disk/by-uuid/4C5E92005E91E34E";
    fsType = "ntfs-3g";
    options = [
      "rw"
      "uid=1000"
      "nofail"
    ];
  };
  # Windows links on D: (crucial) that point into C:, such as the launcher's shared GTA saves, show up here as
  # .NTFS-3G/C:/...; ntfs-3g's way to follow them is a link of that name to where C: is mounted.
  systemd.services.crucial-drive-c = {
    wantedBy = [ "multi-user.target" ];
    unitConfig.RequiresMountsFor = "/mnt/crucial";
    serviceConfig.Type = "oneshot";
    script = "mkdir -p /mnt/crucial/.NTFS-3G && ln -sfn /mnt/windows '/mnt/crucial/.NTFS-3G/C:'";
  };
  # file managers too: mount.ntfs is ntfs-3g (udisks tries ntfs3 first by default)
  services.udisks2.settings."mount_options.conf".defaults.ntfs_drivers = "ntfs";

  # Enable sound with pipewire.
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };

  services.hardware.openrgb = {
    enable = true;
    motherboard = "amd";
  };

  # Install firefox.
  programs.firefox.enable = true;

  # Keep the state version explicit per host.
  system.stateVersion = "25.11";
}
