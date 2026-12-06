{ lib, config, ... }:
{
  aw1cks.modules.nixos.user =
    {
      identity,
      hostFacts,
      resolvedUser,
      resolvedHomeDirectory,
      ...
    }:
    {
      imports = [ config.aw1cks.modules.nixos.user-shell-policy ];

      users.users.${resolvedUser} = {
        isNormalUser = true;
        description = identity.fullName;
        home = lib.mkDefault resolvedHomeDirectory;
        extraGroups = [ "wheel" ];
        openssh.authorizedKeys.keys = lib.mkDefault identity.authorizedKeys;
      };

      # Opt-in per identity, and only for hosts whose facts name it, so a host
      # that falls back to the default identity keeps sudo's password prompt.
      security.sudo.wheelNeedsPassword = lib.mkIf (hostFacts ? identity && identity.passwordlessSudo) (
        lib.mkDefault false
      );
    };
}
