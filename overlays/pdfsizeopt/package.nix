{
  stdenv,
  lib,
  advancecomp,
  efficient-compression-tool,
  fetchFromGitHub,
  ghostscript_headless,
  imgdataopt,
  jbig2enc,
  makeWrapper,
  nix-update-script,
  optipng,
  withPngout ? false,
  pngout, # disabled by default because it's unfree
  python3,
  # sam2p,
  versionCheckHook,
  zopfli,
  # patch
  image_optim,
  media-juggler-png-optimizer,
  oxipng,
  pngcrush,
  pngquant,
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "pdfsizeopt";
  version = "2023-04-18";

  src = fetchFromGitHub {
    owner = "pts";
    repo = "pdfsizeopt";
    tag = finalAttrs.version;
    hash = "sha256-kp61nxzxCzjZZ5ojHf3M0+CnG/L6CxfoipgwkmWHx5o=";
  };

  patches = [
    ./1980-zip.patch
    ./ect.patch
    ./image_optim.patch
    # Port to Python 3. This must be applied after the patches above.
    ./python3.patch
    # Use Ghostscript 10 with restricted file access, skip JBIG2 images, and turn font optimizations off by default.
    ./ghostscript-10.patch
  ];

  postPatch = ''
    rm pdfsizeopt.single mksingle.py
    substituteInPlace lib/pdfsizeopt/main.py \
      --replace-fail "rev or 'UNKNOWN'" "'${finalAttrs.version}'"
  '';

  nativeBuildInputs = [
    advancecomp
    ghostscript_headless
    imgdataopt
    jbig2enc
    makeWrapper
    python3
    # sam2p can corrupt data
    # sam2p
  ];

  dontBuild = true;

  doCheck = true;

  checkPhase = ''
    runHook preCheck
    python3 pdfsizeopt_test.py
    runHook postCheck
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share/pdfsizeopt
    cp -r lib pdfsizeopt $out/share/pdfsizeopt/
    makeWrapper ${lib.getExe python3} $out/bin/pdfsizeopt \
      --add-flags $out/share/pdfsizeopt/pdfsizeopt \
      --prefix PATH : ${
        lib.makeBinPath (
          [
            advancecomp
            efficient-compression-tool
            ghostscript_headless
            imgdataopt
            jbig2enc
            optipng
            # sam2p
            zopfli
            # patch
            image_optim
            media-juggler-png-optimizer
            oxipng
            pngcrush
            pngquant
          ]
          ++ lib.optionals withPngout [ pngout ]
        )
      }
    runHook postInstall
  '';

  doInstallCheck = true;
  nativeInstallCheckInputs = [ versionCheckHook ];

  passthru = {
    updateScript = nix-update-script { };
  };

  meta = {
    description = "A program for converting large PDF files to small ones, without decreasing visual quality or removing interactive features";
    homepage = "https://github.com/pts/pdfsizeopt";
    license = lib.licenses.gpl2Only;
    platforms = lib.platforms.all;
    maintainers = with lib.maintainers; [ jwillikers ];
    mainProgram = "pdfsizeopt";
  };
})
