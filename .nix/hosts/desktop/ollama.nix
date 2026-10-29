# Ollama: local LLMs on the NVIDIA card (CUDA build)
{ unstable, ... }:
{
  imports = [ ./nvidia.nix ]; # its driver, and the cache that has ollama-cuda

  services.ollama = {
    enable = true;
    package = unstable.ollama-cuda; # not overridden, so cache.nixos-cuda.org has it
  };
}
