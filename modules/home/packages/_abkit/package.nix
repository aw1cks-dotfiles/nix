{ pkgs }:
let
  inherit (pkgs) lib stdenv;
  inherit (stdenv.hostPlatform) isLinux;
  version = "0.2.10";
  # The build folder build.stencil.so/d/abkit/latest/<target> redirected to.
  build = "20261210-053324-adbbe09";
  artifacts = {
    aarch64-darwin = {
      target = "darwin-arm64";
      hash = "sha256-ek6RVjlcf6azjLmJcQlzd7mPKj/4FDvQ8xs4NujxDtY=";
    };
    x86_64-linux = {
      target = "linux-x64";
      hash = "sha256-HlfcQtgr4RyLqkoAzpfd2gbNy34+QvbGDaz7YC0sAwI=";
    };
    aarch64-linux = {
      target = "linux-arm64";
      hash = "sha256-4OiSS0wQVCrys2PyfkkNb9FklOSs4z0iPrA7JQCfi2s=";
    };
  };
  artifact =
    artifacts.${stdenv.hostPlatform.system}
      or (throw "ABKit has no pinned build for ${stdenv.hostPlatform.system}");
in
stdenv.mkDerivation {
  pname = "abkit";
  inherit version;
  src = pkgs.fetchurl {
    url = "https://dl.stencil.so/builds/abkit/${build}/abkit-${version}-${artifact.target}.tar.gz";
    inherit (artifact) hash;
  };
  sourceRoot = "abkit";
  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;
  # Darwin's bundle is signed and resolves its libraries through @loader_path:
  # install it unmodified. Linux's bundles every library except glibc,
  # libstdc++ and libgcc_s.
  dontFixup = !isLinux;
  nativeBuildInputs = lib.optional isLinux pkgs.autoPatchelfHook;
  buildInputs = lib.optional isLinux stdenv.cc.cc.lib;
  installPhase = ''
    runHook preInstall
    mkdir -p "$out/lib"
    cp -R . "$out/lib/abkit"
    # As the release installer does, so clients see a released engine.
    echo ${version} > "$out/lib/abkit/VERSION"
    runHook postInstall
  '';
  # The release installer's start check; on Darwin run it after the build, not
  # on the signed binary inside its builder.
  doInstallCheck = isLinux;
  installCheckPhase = ''
    runHook preInstallCheck
    export HOME="$TMPDIR"
    printf '\014\000\000\000{"hello":{}}' | "$out/lib/abkit/ABHost" > hello.out 2>&1 || true
    grep -q '"welcome"' hello.out || { cat hello.out; exit 1; }
    runHook postInstallCheck
  '';
  meta = {
    description = "WPE WebKit engine and headless ABHost browser for agents, used by Tern and omp";
    homepage = "https://github.com/stencil-hq/abkit";
    license = with lib.licenses; [
      bsd2
      lgpl2Plus
    ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = builtins.attrNames artifacts;
  };
}
