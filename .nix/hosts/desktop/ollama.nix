# Ollama: local LLMs on the NVIDIA card (CUDA build)
{ unstable, ... }:
{
  imports = [ ./nvidia.nix ]; # its driver

  services.ollama = {
    enable = true;
    # Only this card's arch (RTX 3060, Ampere): the stock build compiles CUDA for 10 archs, which takes
    # hours whenever cache.nixos-cuda.org lags behind nixos-unstable; this one is always built locally.
    package = (unstable.ollama-cuda.override { cudaArches = [ "sm_86" ]; }).overrideAttrs (old: {
      # ollama 0.40.18's llama.cpp includes nvml.h, which nixpkgs doesn't pass in: drop once it does
      buildInputs = old.buildInputs ++ [ unstable.cudaPackages.cuda_nvml_dev ];
    });
  };
}
