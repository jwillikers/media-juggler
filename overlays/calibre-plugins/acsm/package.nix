{
  fetchFromGitHub,
  lib,
  openssl_legacy,
  pkgsCross,
  python3,
  python3Packages,
  stdenv,
  stdenvNoCC,
  zip,
}:
let
  oscrypto = python3Packages.oscrypto.overrideAttrs (_prevAttrs: {
    # It's necessary to use cryptographic protocols from openssl_legacy in order to communicate with the ADE server.
    # OSError: OpenSSL has been compiled without RC2 support
    postPatch = ''
      for file in oscrypto/_openssl/_lib{crypto,ssl}_c{ffi,types}.py; do
        substituteInPlace $file \
          --replace "get_library('crypto', 'libcrypto.dylib', '42')" "'${openssl_legacy.out}/lib/libcrypto${stdenv.hostPlatform.extensions.sharedLibrary}'" \
          --replace "get_library('ssl', 'libssl', '44')" "'${openssl_legacy.out}/lib/libssl${stdenv.hostPlatform.extensions.sharedLibrary}'"
      done
    '';
  });
in
stdenvNoCC.mkDerivation rec {
  pname = "acsm";
  version = "0.0.16-unstable-2026-11-19";

  src = fetchFromGitHub {
    owner = "Leseratte10";
    repo = "acsm-calibre-plugin";
    rev = "c3f50909d20a6eac59cf22a6ccd783600c230820";
    hash = "sha256-acEKvhkkNbEF+dU8ntxA2AUvHW16BnUkhokmmxJsTSI=";
  };

  # asn1cryptoSrc = fetchurl {
  #   url = "https://github.com/Leseratte10/acsm-calibre-plugin/releases/download/config/asn1crypto_1.5.1.zip";
  #   hash = "sha256-f0Wtf5qLAtuPqQ80uOfWtV4grf5CChRL3fcjkMSmEFA=";
  # };

  # oscryptoSrc = fetchurl {
  #   url = "https://github.com/Leseratte10/acsm-calibre-plugin/releases/download/config/oscrypto_1.3.0_fork_2023-12-19.zip";
  #   hash = "sha256-D872/kQemxB2D7yUSuCIreAMGJOc9V7PtVommZPlwxc=";
  # };

  # The plugin only extracts its bundled modules again when the ID in module_id.txt changes,
  # and upstream only changes it when the bundled modules change.
  # The Nix build patches the path to OpenSSL into oscrypto, so add the path to oscrypto to the ID.
  # Otherwise, the plugin keeps using the previously extracted copy of oscrypto, which refers to an old OpenSSL.
  postPatch = ''
    substituteInPlace bundle_calibre_plugin.sh \
      --replace-fail 'echo -n "2023-12-19-01" > module_id.txt' 'echo -n "2023-12-19-01-${builtins.baseNameOf oscrypto}" > module_id.txt'
  '';

  nativeBuildInputs = [
    pkgsCross.mingw-msvcrt-i686.buildPackages.gcc
    pkgsCross.mingw-msvcrt-x86_64.buildPackages.gcc
    zip
  ];

  propagatedBuildInputs = [
    python3Packages.asn1crypto
    oscrypto
  ];

  # cp ${asn1cryptoSrc} calibre-plugin/asn1crypto.zip
  # cp ${oscryptoSrc} calibre-plugin/oscrypto.zip
  buildPhase = ''
    runHook preBuild
    mkdir -p calibre-plugin/{asn1crypto,oscrypto}
    ln --symbolic ${python3Packages.asn1crypto}/lib/python${python3.pythonVersion}/site-packages/asn1crypto calibre-plugin/asn1crypto/asn1crypto
    ln --symbolic ${oscrypto}/lib/python${python3.pythonVersion}/site-packages/oscrypto calibre-plugin/oscrypto/oscrypto

    cd calibre-plugin/
    ${lib.getExe zip} --recurse-paths asn1crypto asn1crypto
    ${lib.getExe zip} --recurse-paths oscrypto oscrypto
    rm -rf asn1crypto oscrypto
    cd -

    bash ./bundle_calibre_plugin.sh
    bash ./bundle_migration_plugin.sh
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -D --mode=0644 --target-directory=$out/lib/calibre/calibre-plugins calibre-plugin.zip calibre-migration-plugin.zip
    runHook postInstall
  '';

  meta = {
    description = "Calibre plugin for ACSM->EPUB and ACSM->PDF conversion";
    homepage = "https://www.mobileread.com/forums/showthread.php?t=341975";
    changelog = "https://github.com/Leseratte10/acsm-calibre-plugin/releases/tag/v${version}";
    platforms = with lib.platforms; linux ++ darwin ++ windows;
    license = with lib.licenses; [ gpl3Only ];
    maintainers = with lib.maintainers; [ jwillikers ];
  };
}
