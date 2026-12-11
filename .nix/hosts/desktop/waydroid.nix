# Android in a container (no VM): `sudo waydroid init -s GAPPS` once, then `waydroid show-full-ui`.
# It renders on the iGPU (amdgpu): waydroid skips nvidia render nodes on its own.
{ pkgs, ... }:
let
  # nftables: the wiki's pick for newer kernels (6.18 here).
  # Patched: waydroid saves the render node at init, and renderD128/129 can swap between boots, so pick it on each start.
  waydroid = pkgs.waydroid-nftables.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      substituteInPlace tools/actions/container_manager.py --replace-fail \
        "helpers.lxc.generate_session_lxc_config(args, session)" \
        "vars(args).update({k: tools.config.load(args)['waydroid'][k] for k in ('vendor_type', 'images_path', 'system_ota', 'vendor_ota')}); helpers.lxc.set_lxc_config(args);helpers.lxc.make_base_props(args); helpers.lxc.generate_session_lxc_config(args, session)"
    '';
  });
in
{
  virtualisation.waydroid = {
    enable = true;
    package = waydroid;
  };
  # tray icon (Open / Stop) while a Waydroid session runs; also opens its window 460 px wide in niri
  systemd.user.services.waydroid-tray = {
    description = "Waydroid tray icon";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ]; # niri exports WAYLAND_DISPLAY and NIRI_SOCKET before reaching it
    path = [
      waydroid
      pkgs.niri
    ];
    serviceConfig = {
      ExecStart = "${
        pkgs.stdenv.mkDerivation {
          name = "waydroid-tray";
          dontUnpack = true;
          nativeBuildInputs = [
            pkgs.wrapGAppsHook3
            pkgs.gobject-introspection
          ];
          buildInputs = [
            pkgs.gtk3
            pkgs.libayatana-appindicator
          ];
          installPhase = ''
            install -D ${
              pkgs.writers.writePython3 "waydroid-tray" {
                libraries = [ pkgs.python3Packages.pygobject3 ];
                # E402: the gi imports must follow gi.require_version
                flakeIgnore = [
                  "E501"
                  "E402"
                ];
              } (builtins.readFile ./waydroid-tray.py)
            } $out/bin/waydroid-tray
          '';
        }
      }/bin/waydroid-tray";
      Restart = "on-failure";
    };
  };
}
