# polaris user composition — first wave is CLI + dev + desktop sessions
# (plan Phase 1; GUI app parity grows on demand in Phase 4).
{ mkUser, ... }:
mkUser {
  name = "fernando";

  # Shell & CLI
  atuin.enable = true;
  bat.enable = true;
  ssh = {
    enable = true;
    authorizedKeys = import ../../keys/fernando.nix;
  };
  fish.enable = true;
  starship.enable = true;
  direnv.enable = true;
  zoxide.enable = true;
  eza.enable = true;
  fzf.enable = true;
  gum.enable = true;
  fd.enable = true;
  realdu.enable = true;
  ripgrep.enable = true;
  nix-rebuild.enable = true;
  fastfetch.enable = true;

  # Dev tools
  git.enable = true;
  lazygit.enable = true;
  incus.enable = true;
  claude.enable = true;
  "claude-code".enable = true;
  # Nalum (this host's omo), the mux as `tmux`, and the wt tools.
  limi-suite.enable = true;
  ollama = {
    enable = true;
    models = [
      "gpt-oss:20b" # agents: reliable tool calling
      "gemma4:26b-a4b-qat" # general: smartest fit for 16 GB, 4B-active MoE
    ];
  };
  "llama-cpp".enable = true;

  # Editors
  nvim.enable = true;
  vscode.enable = true;

  # Browsers
  firefox.enable = true;
  chrome.enable = true;

  # Terminal
  ghostty.enable = true;

  # Chat
  discord.enable = true;

  # Games
  heroic.enable = true; # Rocket League (Epic)
  steam.enable = true;
  dualsense.enable = true; # shared with the PS5: `dualsense-pair`
  sony.enable = true; # PS5 Remote Play (chiaki-ng)
  forza-horizon.enable = true; # FH1 ReImagined (Xbox 360 recomp)

  # Networking
  tailscale.enable = true;
  varia.enable = true; # direct downloads
  qbittorrent.enable = true; # torrents
  # Receives vega's keyboard + mouse; with the receiver (Easy-Switch 2) in
  # use, the pointer crosses back to vega the same way. vega's address and
  # fingerprint come from what vega advertises (modules/system/fleet.nix).
  "lan-mouse" = {
    enable = true;
    # polaris's own ~/.config/lan-mouse/lan-mouse.pem, advertised to vega.
    fingerprint = "5a:07:ca:06:ca:66:8e:04:e1:65:02:43:7a:e7:63:e1:4c:e7:02:96:04:e9:58:f3:b0:37:3e:b5:92:37:87:3e";
    peers.vega = "right";
  };

  # Security
  "1password".enable = true;
  # Pushes and signs with no 1Password unlocked (Polaris SSH Key).
  "ssh-key" = {
    enable = true;
    publicKey = import ../../keys/fernando-polaris.nix;
  };
  yubikey = {
    enable = true;
    # Touch-to-authenticate (sudo, lock screen). `pamu2fcfg` on polaris.
    u2fKeys = [
      "uPIFzVCaaqHhUL3MfvUcihgs/qp9KuA8uq/5ujm/sYJLj0G1ISpFvHVIAxM6SebbF2fNUpDkSv3k3nL+nEJDCg==,0WQqbztd1fklkvGHIE9W7i1SqpFccbgJvD4RUetcswX7YAXlSnT7nHS5I9vDpick43KW3jDF89M0ckZO4WSJhg==,es256,+presence"
    ];
  };

  # Desktop sessions
  xremap.enable = true;
  feh.enable = true;
  niri.enable = true;
  noctalia.enable = true;
  vicinae.enable = true;
  nautilus.enable = true;
  gtk.enable = true;
  qt.enable = true;
  xdg-user-dirs.enable = true;
}
