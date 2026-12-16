{ ... }:
{
  aw1cks.modules.darwin.sudo-touch-id = {
    security.pam.services.sudo_local.touchIdAuth = true;
  };
}
