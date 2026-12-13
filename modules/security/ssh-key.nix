# This machine's own SSH key, for ssh and git signing with no 1Password app
# unlocked: agents keep pushing and signing on a host nobody is logged in to.
#
# The key is the 1Password "SSH Key" item "<Host> SSH Key" (e.g. "Polaris SSH
# Key") in the Nix vault. opnix (modules/system/nix.nix) reads it through the
# vault's service account at boot and on every switch, and writes it to
# ~/.ssh/<host>; its public half comes from keys/ through `publicKey`.
#
# ssh offers it after any agent forwarded in from vega, so a login from vega
# still signs and authenticates there first, as without this module. With no
# forwarded agent live, ssh skips every agent, the local 1Password one
# included: a locked 1Password would stop on an unlock prompt nobody answers.
# `agentFirst` keeps the local agent instead, on the machine someone sits at.
# Git always signs with it.
{
  mkUserModule,
  config,
  pkgs,
  lib,
  ...
}:
let
  host = config.networking.hostName;
  keyPath = username: "${config.users.users.${username}.home}/.ssh/${host}";
in
mkUserModule {
  name = "ssh-key";

  extraOptions = {
    publicKey = lib.mkOption {
      type = lib.types.str;
      description = "Public half of this machine's \"<Host> SSH Key\" item (keys/).";
    };
    agentFirst = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Keep the local agent (1Password) first even with no forwarded agent; the key only follows it.";
    };
  };

  system =
    { enabledUsers }:
    let
      localusers = users: "localuser ${lib.concatStringsSep "," (builtins.attrNames users)}";
      agentless = lib.filterAttrs (_: u: !u.ssh-key.agentFirst) enabledUsers;
    in
    {
      services.onepassword-secrets.secrets = lib.mapAttrs' (
        username: _:
        lib.nameValuePair "${username}SshKey" {
          # 1Password stores the key as PKCS#8, which ssh cannot load.
          reference = "op://Nix/${lib.toSentenceCase host} SSH Key/private key?ssh-format=openssh";
          path = keyPath username;
          owner = username;
          mode = "0600";
        }
      ) enabledUsers;

      # Before modules/security/1password.nix's mkBefore: ssh takes the first
      # IdentityAgent it reads. IdentityFile adds up, so it follows whatever
      # agent is live.
      programs.ssh.extraConfig = lib.mkOrder 400 (
        lib.optionalString (agentless != { }) ''
          Match ${localusers agentless} !exec "${pkgs.coreutils}/bin/test -S %d/.ssh/agent.sock"
            IdentityAgent none

        ''
        + ''
          Match ${localusers enabledUsers}
            IdentityFile %d/.ssh/${host}
        ''
      );
    };

  home =
    {
      cfg,
      username,
      userCfg,
      ...
    }:
    {
      home.file.".ssh/${host}.pub".text = "${cfg.publicKey}\n";

      # ssh-keygen signs with the private key beside the .pub when no agent
      # holds it; a literal public key would need an agent. mkForce: on a host
      # that also runs 1Password, this key signs instead of op-ssh-sign.
      programs.git.settings = lib.mkIf userCfg.git.enable {
        user.signingkey = lib.mkForce "${keyPath username}.pub";
        gpg.format = "ssh";
        "gpg \"ssh\"".program = lib.mkForce (lib.getExe' pkgs.openssh "ssh-keygen");
        commit.gpgsign = true;
      };
    };
}
