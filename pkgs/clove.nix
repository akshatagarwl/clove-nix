{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  callPackage,
}:

let
  sources = lib.importJSON ./sources.json;
  inherit (sources) version;
  asset =
    sources.assets.${stdenv.hostPlatform.system}
      or (throw "clove: no prebuilt release for ${stdenv.hostPlatform.system}");
in
stdenv.mkDerivation (finalAttrs: {
  pname = "clove";
  inherit version;

  src = fetchurl {
    url = "https://github.com/pierre-borckmans/clove/releases/download/v${version}/clove-v${version}-${asset.target}.tar.gz";
    inherit (asset) hash;
  };

  sourceRoot = "clove-v${version}-${asset.target}";

  nativeBuildInputs = lib.optionals stdenv.hostPlatform.isLinux [ autoPatchelfHook ];
  # The Linux binary links glibc and libgcc_s only.
  buildInputs = lib.optionals stdenv.hostPlatform.isLinux [ stdenv.cc.cc.lib ];

  dontConfigure = true;
  dontBuild = true;
  # The macOS binaries are signed and notarized: keep them byte-identical.
  dontStrip = true;
  dontFixup = stdenv.hostPlatform.isDarwin;

  installPhase = ''
    runHook preInstall
    install -Dm755 clove $out/bin/clove
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    HOME=$TMPDIR CLOVE_NO_UPDATE_CHECK=1 CLOVE_NO_AGENT_UPDATE=1 \
      $out/bin/clove --version | grep -F "${version}"
    runHook postInstallCheck
  '';

  passthru = {
    # Version-matched agent integration files, from this exact binary.
    agentFiles = callPackage ./agent-files.nix { clove = finalAttrs.finalPackage; };
    updateScript = ../scripts/update.sh;
  };

  meta = {
    description = "Copy-on-write git worktrees with dependencies already installed (prebuilt release)";
    homepage = "https://clove.fast";
    changelog = "https://github.com/pierre-borckmans/clove/releases/tag/v${version}";
    license = lib.licenses.mit;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = builtins.attrNames sources.assets;
    mainProgram = "clove";
  };
})
