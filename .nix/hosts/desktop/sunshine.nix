# Sunshine game-stream host for Moonlight clients; web UI at https://localhost:47990.
{ pkgs, ... }:
{
  imports = [ ./nvidia.nix ]; # NVENC capture and encoding run on the NVIDIA card

  services.sunshine = {
    enable = true;
    autoStart = true;
    openFirewall = true;
    # Unpinned, it tries the xdg portal first, whose RemoteDesktop session fails with nobody at the
    # screen to approve it, and then hangs before listening. KMS capture fails on the NVIDIA card.
    settings.capture = "wlr";
    # The web UI reached over the tailnet by hostname; otherwise CSRF protection blocks its forms.
    settings.csrf_allowed_origins = "https://nixos:47990";
    # Capture on the GPU niri renders on (the NVIDIA, pinned in its config.kdl, as it otherwise
    # follows the boot GPU): screencopy can't bind another GPU's dmabufs (black stream). By PCI
    # path, since card/renderD numbers shift between boots. Without CUDA, NVENC would copy every
    # frame through RAM; the CUDA build also finds libcuda through its RUNPATH.
    package = pkgs.sunshine.override { cudaSupport = true; };
    settings.encoder = "nvenc";
    settings.adapter_name = "/dev/dri/by-path/pci-0000:01:00.0-render";
  };
  # Sunshine needs a connected display to capture, so force the Samsung's port (HDMI-A-2, NVIDIA)
  # on with a generated 1080p60 EDID: it stays "connected" when the monitor is off or unplugged.
  hardware.display = {
    edid.modelines."1080p60" = "148.50 1920 2008 2052 2200 1080 1084 1089 1125 +hsync +vsync";
    outputs."HDMI-A-2" = {
      edid = "1080p60.bin";
      mode = "e";
    };
  };
}
