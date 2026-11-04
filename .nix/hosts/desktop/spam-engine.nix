# SPAM Engine (~/code/spam-engine): its training dashboard and sparring server, and whatever training plan was under way.
# All three come back after a power cut. `tailscale serve` keeps their /training and /play paths itself.
{ ... }:
let
  cache = "%h/.cache/spam-engine";
  repo = "%h/code/spam-engine";
in
{
  systemd.user.services.spam-dashboard = {
    description = "SPAM Engine training dashboard";
    wantedBy = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    path = [ "/run/current-system/sw" ]; # nix
    serviceConfig = {
      WorkingDirectory = "${repo}/trainer";
      ExecStart = "/run/current-system/sw/bin/nix develop ..#trainer -c python dash_server.py 8793";
      Restart = "on-failure";
      RestartSec = 10;
    };
  };

  systemd.user.services.spam-sparring = {
    description = "SPAM Engine sparring server";
    wantedBy = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    path = [ "/run/current-system/sw" ]; # nix
    environment = {
      SPAM_LANG = "English";
      SPAM_ENGINE_WEB = "${repo}/web";
      SPAM_RUST_LIB = "${repo}/rust/target/play/release/libspam_core.so";
    };
    serviceConfig = {
      WorkingDirectory = repo;
      ExecStart = "/run/current-system/sw/bin/nix develop -c dotnet ${cache}/play-bin/spam-engine.dll play 8792 rust:${cache}/nets/best.net:8192";
      Restart = "on-failure";
      RestartSec = 10;
    };
  };

  # Carries on after the plan's last finished step. It exits when one is already running or nothing is left, and a failed step isn't retried until the next start.
  systemd.user.services.spam-training = {
    description = "SPAM Engine training plan";
    wantedBy = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    path = [ "/run/current-system/sw" ]; # nix, systemd-inhibit
    unitConfig.ConditionPathExists = "${cache}/plans/current.txt";
    serviceConfig = {
      WorkingDirectory = "${repo}/trainer";
      ExecStart = "/run/current-system/sw/bin/nix develop ..#trainer -c python run_plan.py ${cache}/plans/current.txt";
    };
  };
}
