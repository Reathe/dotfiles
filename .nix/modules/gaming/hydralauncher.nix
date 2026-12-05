# Hydra: its Install button runs the game's setup .exe through the umu-run it bundles, a Python
# zipapp (`#!/usr/bin/env python3`). The AppImage's FHS env has no python3, so umu-run exited with
# 127 and Hydra quietly reset the game to "Install". Add python3 to that env.
# Its game shortcuts' Exec is $APPIMAGE, else $PORTABLE_EXECUTABLE_FILE, else its own binary: here the
# unwrapped one in the extracted store path, which can't find its libs outside the FHS env (and dies
# at the next GC). Point it at the stable wrapper; PORTABLE_EXECUTABLE_FILE only does more on Windows.
{ unstable, ... }:
let
  inherit (unstable) appimageTools;
in
{
  # its built-in torrent downloader listens on 5881; peers can't connect in without this
  networking.firewall.allowedTCPPorts = [ 5881 ];
  networking.firewall.allowedUDPPorts = [ 5881 ];

  users.users.raf.packages = [
    (unstable.hydralauncher.override {
      appimageTools = appimageTools // {
        wrapType2 =
          args:
          appimageTools.wrapType2 (
            args
            // {
              extraPkgs = pkgs: [ pkgs.python3 ];
              extraBwrapArgs = [
                "--setenv PORTABLE_EXECUTABLE_FILE /etc/profiles/per-user/raf/bin/hydralauncher"
              ];
            }
          );
      };
    })
  ];
}
