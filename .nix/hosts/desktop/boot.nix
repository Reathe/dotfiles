# systemd-boot, with Omarchy (through rEFInd, on the other disk) and Windows in its menu
{ pkgs, ... }:
{
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.systemd-boot.configurationLimit = 10;
  boot.loader.timeout = 1; # other OSes: reboot-windows / reboot-omarchy (add_alias.nu)
  boot.loader.systemd-boot.extraEntries = {
    "omarchy.conf" = ''
      title Omarchy
      efi   /EFI/omarchy/refind_x64.efi
      sort-key 10
    '';
    "revios.conf" = ''
      title Windows (ReviOS)
      efi   /EFI/Microsoft/Boot/bootmgfw.efi
      sort-key 05
    '';
  };
  # systemd-boot can only load EFI binaries from its own ESP and Omarchy's is on the
  # other disk, so rEFInd bridges to its UKI, booting it immediately with no menu.
  # rEFInd leaves signature checks to the firmware. Limine and GRUB don't work here:
  # whenever the SecureBoot variable is set, Limine demands a blake2b hash for every
  # path (the UKI's changes on each Omarchy kernel update), and GRUB refuses to
  # chainload anything without shim.
  boot.loader.systemd-boot.extraFiles = {
    "EFI/omarchy/refind_x64.efi" = "${pkgs.refind}/share/refind/refind_x64.efi";
    "EFI/omarchy/refind.conf" = pkgs.writeText "refind.conf" ''
      timeout -1
      use_nvram false
      textonly
      hideui all
      scanfor manual
      default_selection Omarchy

      menuentry "Omarchy" {
          volume OMARCHY_EFI
          loader /EFI/Linux/omarchy_linux.efi
          options "cryptdevice=UUID=5babe784-4c25-42fd-ba8c-0e02ef0ec6b1:omarchy_root root=/dev/mapper/omarchy_root zswap.enabled=0 rootflags=subvol=@ rw rootfstype=btrfs resume=/dev/mapper/omarchy_root resume_offset=1931309 initramfs_async=0 quiet splash loglevel=0 systemd.show_status=false rd.udev.log_level=0 vt.global_cursor_default=0"
      }
    '';
  };

  # The Asmedia ASM107x hub on usb1 (1-5) regularly has a downstream device fail
  # to enumerate ("device descriptor read/64, error -110"); the kernel retries for
  # ~65s and the initrd udev worker handling usb1 stays stuck for the duration, so
  # switch-root waits out the full 90s stop timeout. Cap it -- stage 2 re-triggers
  # udev, so nothing is lost by killing the doomed worker early.
  boot.initrd.systemd.services.systemd-udevd = {
    overrideStrategy = "asDropin";
    serviceConfig.TimeoutStopSec = "30s";
  };
}
