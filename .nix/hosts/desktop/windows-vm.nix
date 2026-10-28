# Omarchy's Windows VM (dockur/windows), the very same one: its disk, firmware and
# snapshots stay in Omarchy's home, on its LUKS + btrfs partition on the other NVMe.
{
  config,
  pkgs,
  unstable,
  ...
}:
{
  # The keyfile was added to that partition once (cryptsetup luksAddKey); this root is
  # not encrypted, but it already holds the same secrets. Stage 2 crypttab keeps the
  # key out of the initrd and /boot; nofail, so a failed unlock never blocks boot.
  environment.etc.crypttab.text = ''
    omarchy UUID=5babe784-4c25-42fd-ba8c-0e02ef0ec6b1 /etc/secrets/omarchy.key luks,nofail
  '';
  fileSystems."/mnt/omarchy" = {
    device = "/dev/mapper/omarchy";
    fsType = "btrfs";
    options = [
      "subvol=@home"
      "nofail"
    ];
  };
  # A hibernated Omarchy still has this btrfs mounted in its saved memory: writing to
  # it from here would corrupt it on resume. Its swapfile's header ends in SWAPSPACE2
  # unless a hibernation image is in it; read it where Omarchy's kernel does, at the
  # resume_offset (in pages) of its boot entry in default.nix. A moved swapfile reads something
  # else too, so that also refuses (fail closed); update the offset then.
  systemd.services.omarchy-not-hibernated = {
    description = "Refuse to mount Omarchy's disk while Omarchy is hibernated";
    requires = [ "systemd-cryptsetup@omarchy.service" ];
    after = [ "systemd-cryptsetup@omarchy.service" ];
    before = [ "mnt-omarchy.mount" ];
    requiredBy = [ "mnt-omarchy.mount" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      sig=$(dd if=/dev/mapper/omarchy bs=4096 skip=1931309 count=1 status=none | tail -c 10 | tr -d '\0')
      if [ "$sig" != SWAPSPACE2 ]; then
        echo "Omarchy's swap header reads '$sig', not SWAPSPACE2: hibernated (or its swapfile moved), not mounting it"
        exit 1
      fi
    '';
  };
  virtualisation.docker.enable = true;
  users.users.raf.extraGroups = [ "docker" ]; # root-equivalent, as Omarchy's sudoless Docker
  # On shutdown dockerd gives the VM its stop_grace_period (2 min) to shut Windows down;
  # the unit's default 90 s stop timeout would kill it first, leaving the shared disk dirty.
  systemd.services.docker.serviceConfig.TimeoutStopSec = "3min";
  # Omarchy's compose settings, with its home's paths as seen from here. JSON is valid
  # compose YAML. Started by .tests/windows.nu (run, open) with `docker compose up`.
  environment.etc."windows-vm/compose.yml".text = builtins.toJSON {
    services.windows = {
      # the image Omarchy's Docker has (`latest` when it pulled it, in Sept. 2026), so
      # both boot the shared disk with the same QEMU; to upgrade, `docker pull
      # dockurr/windows` on Omarchy, then copy its new digest (docker images --digests) here
      image = "dockurr/windows:6.05@sha256:0cff9eb0e7aee9953e55bc682852ca4fdca233145a58ae1ec94f0b0c01a2ed30";
      container_name = "omarchy-windows";
      env_file = [ "/mnt/omarchy/raf/.config/windows/credentials" ]; # USERNAME, PASSWORD
      environment = {
        VERSION = "11";
        RAM_SIZE = "16G";
        CPU_CORES = "6";
        DISK_SIZE = "64G";
        PROTECT = "Y";
        TZ = "Europe/Paris";
        ARGUMENTS = "-rtc base=localtime,clock=host,driftfix=slew";
      };
      devices = [
        "/dev/kvm"
        "/dev/net/tun"
      ];
      cap_add = [ "NET_ADMIN" ];
      ports = [
        "127.0.0.1:8006:8006"
        "127.0.0.1:3389:3389/tcp"
        "127.0.0.1:3389:3389/udp"
      ];
      volumes = [
        # create_host_path off: with Omarchy's disk not mounted, Docker would otherwise
        # create empty folders and install a new Windows on this disk
        {
          type = "bind";
          source = "/mnt/omarchy/raf/.windows";
          target = "/storage";
          bind.create_host_path = false;
        }
        {
          type = "bind";
          source = "/mnt/omarchy/raf/Windows";
          target = "/shared";
          bind.create_host_path = false;
        }
        # .tests/windows.nu setup puts an install.bat there that enables SSH on a fresh install
        {
          type = "bind";
          source = "/mnt/omarchy/raf/.local/state/winvm/oem";
          target = "/oem";
          bind.create_host_path = false;
        }
      ];
      restart = "no";
      stop_grace_period = "2m";
    };
  };
  # sdl-freerdp: the RDP window of the launcher (.tests/windows.nu open)
  users.users.raf.packages = [ pkgs.freerdp ];
  # tray icon (Open / Stop) while the Windows VM runs; its Open and Stop run .tests/windows.nu
  systemd.user.services.windows-vm-tray = {
    description = "Windows VM tray icon";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    path = [
      config.virtualisation.docker.package
      unstable.nushell
      pkgs.freerdp
      pkgs.bash # windows.nu open: waits for Windows' RDP port with bash's /dev/tcp
      pkgs.niri # windows.nu open: focuses the RDP window when one is already open
      pkgs.e2fsprogs # chattr, for putting back a VM a test run set aside
    ];
    serviceConfig = {
      ExecStart = "${
        pkgs.rustPlatform.buildRustPackage {
          pname = "windows-vm-tray";
          version = "0.1.0";
          src = ./windows-vm-tray;
          cargoLock.lockFile = ./windows-vm-tray/Cargo.lock;
        }
      }/bin/windows-vm-tray";
      Restart = "on-failure";
      RestartSec = "10s"; # docker events fails at once while dockerd is down
    };
  };
}
