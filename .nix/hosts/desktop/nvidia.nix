# The NVIDIA card (Ampere): niri renders on it, Sunshine and Ollama use it; plus the cache for its CUDA builds
_: {
  services.xserver.videoDrivers = [ "nvidia" ]; # Required for NVIDIA kernel modules

  hardware.nvidia = {
    modesetting.enable = true;
    powerManagement.enable = true;
    open = true; # NVIDIA's recommendation from Turing on; this card is Ampere. Older generations in the boot menu.
  };
  hardware.graphics.enable = true; # the driver's OpenGL/Vulkan libraries
  # niri never returns freed VRAM to the driver (~1 GiB instead of ~100 MiB). The driver's own
  # profiles fix this for other compositors but not niri; this is the fix from niri's wiki (Nvidia).
  environment.etc."nvidia/nvidia-application-profiles-rc.d/50-limit-free-buffer-pool-in-wayland-compositors.json".text =
    builtins.toJSON {
      rules = [
        {
          pattern = {
            feature = "procname";
            matches = "niri";
          };
          profile = "Limit Free Buffer Pool On Wayland Compositors";
        }
      ];
      profiles = [
        {
          name = "Limit Free Buffer Pool On Wayland Compositors";
          settings = [
            {
              key = "GLVidHeapReuseRatio";
              value = 0;
            }
          ];
        }
      ];
    };

  nix.settings = {
    # unfree CUDA builds (ollama-cuda, nvtop) that cache.nixos.org doesn't carry; checked after it (priority 50 vs 40)
    substituters = [ "https://cache.nixos-cuda.org" ];
    trusted-public-keys = [
      "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
    ];
  };
}
