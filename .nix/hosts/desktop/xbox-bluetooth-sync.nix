# Both OSes share one Bluetooth adapter, but each creates its own link key when pairing,
# and the controller only remembers the latest one. So Windows owns the pairing: before
# bluetoothd starts, copy its key over the one in the existing NixOS pairing.
#
# To set up or repair: pair on NixOS, then forget + pair on Windows, then boot NixOS.
# Pairing on NixOS last breaks Windows.
{ pkgs, ... }:
let
  controller = "98:7A:14:28:D9:38";

  sync = pkgs.writeShellApplication {
    name = "xbox-bluetooth-sync";
    runtimeInputs = with pkgs; [
      coreutils
      gawk
      gnugrep
      gnused
      hivex
    ];
    # Usage: xbox-bluetooth-sync <SYSTEM hive> <bluez state dir> <controller MAC>
    text = ''
      hive=$1 state=$2 mac=$3
      value=$(tr -d : <<<"$mac" | tr '[:upper:]' '[:lower:]')

      control_set=$(hivexregedit --export "$hive" '\Select' |
        sed -n 's/^"Current"=dword:0*\([0-9a-f]*\)$/\1/p')
      control_set=$(printf 'ControlSet%03d' "0x$control_set")
      keys=$(hivexregedit --export "$hive" "\\$control_set\\Services\\BTHPORT\\Parameters\\Keys")

      shopt -s nullglob
      for info in "$state"/*/"$mac"/info; do
        adapter=$(basename "$(dirname "$(dirname "$info")")" | tr -d : | tr '[:upper:]' '[:lower:]')
        # Never print the key: it is a secret and this output lands in the journal.
        key=$(awk -v adapter="$adapter" -v name="\"$value\"=" '
          /^\[/ { n = split(tolower($0), path, /[\\\]]/); found = (path[n - 1] == adapter) }
          found && index(tolower($0), name) == 1 { sub(/^[^:]*:/, ""); gsub(/,/, ""); print toupper($0) }
        ' <<<"$keys")

        if [[ ! $key =~ ^[0-9A-F]{32}$ ]]; then
          echo "Windows has no pairing for $mac, leaving the NixOS one alone"
        elif ! grep -q '^\[LinkKey\]' "$info"; then
          echo "$mac is not fully paired on NixOS, pair it here once first"
        else
          # Trusted lets the controller reconnect by itself.
          sed -i -e "/^\[LinkKey\]/,/^\[/ s/^Key=.*/Key=$key/" -e 's/^Trusted=.*/Trusted=true/' "$info"
          echo "Using the Windows pairing for $mac"
          exit 0
        fi
      done
      echo "Nothing synced: $mac needs a pairing on both NixOS and Windows"
    '';
  };
in
{
  systemd.services.xbox-bluetooth-sync = {
    description = "Reuse the Windows Bluetooth pairing of the Xbox controller";
    wantedBy = [ "bluetooth.service" ];
    before = [ "bluetooth.service" ];
    # nofail mount: without Windows this service fails, but Bluetooth still starts
    unitConfig.RequiresMountsFor = "/mnt/windows";
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = "${sync}/bin/xbox-bluetooth-sync /mnt/windows/WINDOWS/System32/config/system /var/lib/bluetooth ${controller}";
  };
}
