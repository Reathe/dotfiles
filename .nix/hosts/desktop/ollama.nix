# Ollama: local LLMs on the NVIDIA card (CUDA build)
{ pkgs, ... }:
{
  imports = [ ./nvidia.nix ]; # its driver and the CUDA cache

  services.ollama = {
    enable = true;
    package = pkgs.ollama-cuda;
    environmentVariables = {
      OLLAMA_CONTEXT_LENGTH = "65536"; # coding agents; the default on 12 GB is too small for them
      # an 8-bit context cache takes about half the memory; it needs flash attention
      OLLAMA_FLASH_ATTENTION = "1";
      OLLAMA_KV_CACHE_TYPE = "q8_0";
    };
  };
}
