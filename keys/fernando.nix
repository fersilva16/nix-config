# Public keys that may log in as fernando on any host (ssh.authorizedKeys).
# 1Password "SSH Key" — the auth key, distinct from the "SSH Signing Key"
# that modules/security/1password.nix hands to git.
# Plus each host's own key (modules/security/ssh-key.nix), so agents there
# reach the other hosts with no agent.
[
  "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBBF9AdnNjLReo7Z2U0gifKkH3FR4str9pMvBbAcCzaj"
  (import ./fernando-vega.nix)
  (import ./fernando-polaris.nix)
  (import ./fernando-altair.nix)
]
