{ ... }:
{
  aw1cks.modules.nixos.server-security =
    {
      config,
      lib,
      hostFacts,
      ...
    }:
    {
      users.mutableUsers = false;

      services.openssh = {
        enable = true;
        # The host's network port when its facts name an identity (set by the
        # constructor); otherwise keep management SSH off port 22.
        ports = lib.mkIf (!(hostFacts ? sshPort)) [ 222 ];
        settings = {
          PasswordAuthentication = false;
          KbdInteractiveAuthentication = false;
          PermitRootLogin = "no";
        };
      };

      # The tarpit only takes port 22 when sshd doesn't listen there.
      services.endlessh = {
        enable = lib.mkDefault (!(lib.elem 22 config.services.openssh.ports));
        port = 22;
        openFirewall = true;
      };
    };
}
