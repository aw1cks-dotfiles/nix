{
  inputs,
  lib,
  pkgs,
  aiModule,
}:
let
  # A stand-in binary keeps the check from building Estus itself.
  estus = pkgs.writeShellScriptBin "estus" "exit 0";
  home =
    modules:
    inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs.hostFacts = { };
      modules = [
        inputs.oh-my-pi.homeManagerModules.default
        aiModule
        {
          home.username = "omp-mcp-check";
          home.homeDirectory = "/build/omp-mcp-check";
          home.stateVersion = "25.05";
          home.packages = lib.mkForce [ ];
          programs.estus = {
            enable = true;
            package = estus;
          };
          programs.mcp.servers = {
            secret = {
              command = "/bin/secret-server";
              args = [ "--flag" ];
              env = {
                LITERAL = "value";
                TOKEN.file = "/run/secrets/token";
              };
            };
            off = {
              command = "/bin/off";
              enabled = false;
            };
          };
        }
      ]
      ++ modules;
    };
  mcpJson = result: result.config.home.file.".omp/agent/mcp.json".source;
  defaults = home [ ];
  limited = home [
    {
      programs.estus.settings.limits = {
        max_timeout_secs = 120;
        connect_timeout_secs = 5;
      };
    }
  ];
  explicit = home [ { programs.mcp.servers.estus.timeout = 42; } ];
in
pkgs.runCommand "omp-mcp-checks" { nativeBuildInputs = [ pkgs.python3 ]; } ''
  python3 - <<'PY'
  import json
  from pathlib import Path

  def servers(path):
      return json.loads(Path(path).read_text())["mcpServers"]

  default = servers("${mcpJson defaults}")

  # Stdio servers must not be emitted as remote servers with a null URL.
  estus = default["estus"]
  assert estus == {
      "type": "stdio",
      "command": "${estus}/bin/estus",
      "args": ["--config", "/build/omp-mcp-check/.config/estus/estus.toml"],
      "timeout": (600 + 10 + 30) * 1000,
  }, estus

  # File-backed env values are read by a wrapper, never written as objects.
  secret = default["secret"]
  assert secret["type"] == "stdio", secret
  assert secret["command"].endswith("-mcp-secret-wrapper"), secret
  assert "args" not in secret, secret
  assert secret["env"] == {"LITERAL": "value"}, secret
  wrapper = Path(secret["command"]).read_text()
  assert "/run/secrets/token" in wrapper and "/bin/secret-server" in wrapper, wrapper

  assert default["off"] == {"type": "stdio", "command": "/bin/off", "enabled": False}, default["off"]

  context7 = default["context7"]
  assert context7 == {
      "type": "http",
      "url": "https://mcp.context7.com/mcp",
      "headers": {"CONTEXT7_API_KEY": "''${CONTEXT7_API_KEY}"},
  }, context7

  assert servers("${mcpJson limited}")["estus"]["timeout"] == (120 + 5 + 30) * 1000
  assert servers("${mcpJson explicit}")["estus"]["timeout"] == 42
  PY
  touch "$out"
''
