{ pkgs }:
let
  inherit (pkgs) lib;
  version = "0.13.2";
  artifacts = {
    aarch64-darwin = {
      target = "darwin_arm64";
      hash = "sha256-S7i6yuyAap33kAT4nHYPvrTpp467ThgphhGiy7Bnq8Q=";
    };
    x86_64-linux = {
      target = "linux_amd64";
      hash = "sha256-y9ltk3gipbLFe72jo9NIy8DEl0LOppU3WnoKH6KyzGM=";
    };
    aarch64-linux = {
      target = "linux_arm64";
      hash = "sha256-GtKsaSjssufFLaw96+KfZtUWdj9I15z91Pk/qMfCbSg=";
    };
  };
  artifact =
    artifacts.${pkgs.stdenv.hostPlatform.system}
      or (throw "ovnfs has no pinned release for ${pkgs.stdenv.hostPlatform.system}");
in
# Release binaries, not a source build: ovnfs reports the version Go stamps into
# its build info, which `ovnfs send` installs on remotes and the daemon compares
# with its clients. A source build outside module mode reports "(devel)".
pkgs.stdenvNoCC.mkDerivation {
  pname = "ovnfs";
  inherit version;
  src = pkgs.fetchurl {
    url = "https://github.com/stencil-hq/ovnfs/releases/download/v${version}/ovnfs_${version}_${artifact.target}.tar.gz";
    inherit (artifact) hash;
  };
  sourceRoot = ".";
  dontConfigure = true;
  dontBuild = true;
  # Static Go binaries on Linux, linker-signed Mach-O on Darwin.
  dontFixup = true;
  installPhase = ''
    runHook preInstall
    install -Dm755 ovnfs "$out/bin/ovnfs"
    runHook postInstall
  '';
  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    "$out/bin/ovnfs" version | grep -F "ovnfs v${version} "
    runHook postInstallCheck
  '';
  meta = {
    description = "Isolated copy-on-write checkouts of any folder, for agents";
    homepage = "https://github.com/stencil-hq/ovnfs";
    changelog = "https://github.com/stencil-hq/ovnfs/releases/tag/v${version}";
    license = lib.licenses.mit;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "ovnfs";
    platforms = builtins.attrNames artifacts;
  };
}
