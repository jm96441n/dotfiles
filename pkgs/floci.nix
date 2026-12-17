{
  lib,
  stdenvNoCC,
  fetchurl,
  autoPatchelfHook,
  stdenv,
  zlib,
}:
# Prebuilt floci CLI binary (floci-io/floci-cli); no nixpkgs packaging, see
# https://github.com/floci-io/floci/issues/4565. Linux binaries dynamically
# link glibc >=2.34 and zlib, hence autoPatchelfHook.
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "floci";
  version = "1.1.2";

  src =
    let
      sources = {
        x86_64-linux.asset = "floci-linux-amd64";
        x86_64-linux.sha256 = "9bf6b640d6b7132cc6fb085e801d7b55ad8d06b24dd1c052ba688cdf4652d2cc";
        aarch64-linux.asset = "floci-linux-arm64";
        aarch64-linux.sha256 = "a55f48e4cbe9df8710ffd590f0f5dbb3fb9d4cceaa219ae8d7a2d99e96bb0467";
        x86_64-darwin.asset = "floci-darwin-amd64";
        x86_64-darwin.sha256 = "c71e59e3e2fed5225d372affc9408ee15ba5f7b50384c07a3d104b7d304de21a";
        aarch64-darwin.asset = "floci-darwin-arm64";
        aarch64-darwin.sha256 = "6d53685796b7f6d4c8b7624d4c2c25e8e861f57ca27655f6aed61ea69a449837";
      };
      src =
        sources.${stdenvNoCC.hostPlatform.system} or (throw "floci: unsupported system ${stdenvNoCC.hostPlatform.system}");
    in
    fetchurl {
      url = "https://github.com/floci-io/floci-cli/releases/download/${finalAttrs.version}/${src.asset}";
      inherit (src) sha256;
    };

  dontUnpack = true;

  nativeBuildInputs = lib.optionals stdenv.hostPlatform.isLinux [ autoPatchelfHook ];
  buildInputs = lib.optionals stdenv.hostPlatform.isLinux [ zlib ];

  installPhase = ''
    runHook preInstall
    mkdir -p $out/bin
    install -m755 $src $out/bin/floci
    runHook postInstall
  '';

  meta = {
    description = "Floci CLI (floci-io/floci-cli): manages the Floci AWS/GCP/Azure/OCI emulators";
    homepage = "https://github.com/floci-io/floci-cli";
    license = lib.licenses.asl20;
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
      "x86_64-darwin"
      "aarch64-darwin"
    ];
    mainProgram = "floci";
  };
})
