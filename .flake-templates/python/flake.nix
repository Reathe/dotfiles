{
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { nixpkgs, ... }:
    let
      pkgs = nixpkgs.legacyPackages.x86_64-linux;
    in
    {
      devShells.x86_64-linux.default = pkgs.mkShell {
        packages = [
          pkgs.python3
          pkgs.uv
        ];
        # uv uses this Python instead of downloading its own
        env = {
          UV_PYTHON = "${pkgs.python3}/bin/python";
          UV_PYTHON_DOWNLOADS = "never";
        };
      };
    };
}
