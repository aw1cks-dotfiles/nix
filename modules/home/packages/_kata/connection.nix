{
  stateDirectory,
  isLinux,
}:
let
  # Private (0700) parent of the API socket. On Linux systemd owns the activation
  # socket inside it; on Darwin it is the daemon's XDG_RUNTIME_DIR, under which
  # Kata binds its native <dir>/kata/<storage hash>/daemon.sock.
  runtimeDirectory = "${stateDirectory}/run";
  socketPath = "${runtimeDirectory}/api.sock";
in
{
  inherit runtimeDirectory socketPath;
  environment = {
    KATA_HOME = stateDirectory;
    KATA_DSN = "${stateDirectory}/kata.db";
    KATA_DB = "${stateDirectory}/kata.db";
    # Linux selects the activation socket explicitly: local discovery never
    # connects to a stopped socket-activated daemon. Darwin clears any inherited
    # target so local discovery follows the launchd daemon's runtime record.
    KATA_SERVER = if isLinux then "unix://${socketPath}" else "";
    KATA_AUTH_TOKEN_FILE = "${stateDirectory}/auth-token";
    # Inline credentials take precedence upstream; use only the selected file.
    KATA_AUTH_TOKEN = "";
  };
}
