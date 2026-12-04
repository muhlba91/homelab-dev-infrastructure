# Antigravity CLI (`agy`) for the host's user in ~/.local/bin; a user timer installs it once and runs `agy update` daily.
# Google publishes no signature: the manifest's sha512 is the only check. Login stays manual (`agy`).
{
  config,
  pkgs,
  ...
}:
let
  u = config.dev.user;
  platform =
    {
      x86_64-linux = "linux_amd64";
      aarch64-linux = "linux_arm64";
    }
    .${pkgs.stdenv.hostPlatform.system};
  curl = "curl -fsSL --proto =https --proto-redir =https --connect-timeout 15 --max-time 600 --retry 3";
in
{
  systemd.user.services.antigravity-cli-update = {
    description = "Install or update the Antigravity CLI";
    unitConfig.ConditionUser = u.name;
    path = [
      pkgs.curl
      pkgs.jq
      pkgs.gnutar
      pkgs.gzip
      pkgs.coreutils
    ];
    # no Restart=: a run waiting to restart is not "failed", and dev-health would not see it
    serviceConfig = {
      Type = "oneshot";
      TimeoutStartSec = "20min";
    };
    script = ''
      export PATH="$HOME/.local/bin:$PATH"
      bin="$HOME/.local/bin/agy"
      if [ -x "$bin" ] && "$bin" --version >/dev/null 2>&1; then
        exec "$bin" update
      fi
      manifest=$(${curl} https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests/${platform}.json)
      url=$(jq -er .url <<< "$manifest")
      sha512=$(jq -er .sha512 <<< "$manifest")
      if ! [[ $sha512 =~ ^[0-9a-f]{128}$ ]]; then
        echo "unexpected sha512 in the manifest: $sha512" >&2
        exit 1
      fi
      if ! [[ $url =~ ^https://storage\.googleapis\.com/antigravity-public/ ]]; then
        echo "unexpected download url: $url" >&2
        exit 1
      fi
      tmp=$(mktemp -d)
      trap 'rm -rf "$tmp"' EXIT
      ${curl} -o "$tmp/agy.tar.gz" "$url"
      echo "$sha512  $tmp/agy.tar.gz" | sha512sum --check --quiet -
      tar -xzf "$tmp/agy.tar.gz" -C "$tmp" antigravity
      mkdir -p "$HOME/.local/bin"
      install -m 755 "$tmp/antigravity" "$bin"
      # the shell profiles belong to the dotfiles
      "$bin" install --skip-path --skip-aliases
    '';
  };
  systemd.user.timers.antigravity-cli-update = {
    wantedBy = [ "timers.target" ];
    unitConfig.ConditionUser = u.name;
    timerConfig = {
      OnStartupSec = "5min";
      OnCalendar = "daily";
      Persistent = true;
      RandomizedDelaySec = "1h";
    };
  };
}
