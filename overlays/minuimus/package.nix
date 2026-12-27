{
  stdenv,
  lib,
  advancecomp,
  brotli,
  bzip2,
  cabextract,
  coreutils, # for sha256sum
  fetchzip,
  ffmpeg-headless,
  file,
  flac,
  flexigif,
  gif2apng,
  gifsicle,
  gnutar,
  gzip,
  image_optim,
  imagemagick,
  imgdataopt,
  jbig2enc,
  jbig2dec,
  jpeg2png,
  jpegoptim,
  # todo knusperli, https://github.com/google/knusperli
  leanify,
  libjpeg,
  libtiff,
  libwebp,
  lzip,
  makeWrapper,
  media-juggler-png-optimizer,
  mupdf-headless,
  nix-update-script,
  optipng,
  p7zip,
  pdfsizeopt,
  withPdfsizeopt ? true,
  perl,
  tif22pnm,
  withPngout ? false,
  pngout, # disabled by default because it's unfree
  poppler-utils,
  qpdf,
  rzip,
  sam2p,
  unrar-free,
  versionCheckHook,
  which,
  zip,
  zlib,
  zopfli,
  zpaq,
}:
stdenv.mkDerivation {
  pname = "minuimus";
  version = "4.3";

  src = fetchzip {
    url = "https://birds-are-nice.me/software/minuimus.zip";
    hash = "sha256-iDcIKBE/FG6lu3OTFzsde/3fTSqIVI+evAv8/XbbK/A=";
    stripRoot = false;
  };

  patches = [
    ./image_optim.patch
    # Find the streams of PDFs whose dictionary entries aren't separated by spaces.
    ./pdf-compact-dictionaries.patch
    # Add --keep-meta, which keeps all metadata in JPEGs, including those inside PDFs.
    ./keep-meta.patch
    # Only convert JPEGs to greyscale when every pixel is exactly grey.
    # Version 4.3 compares raw bytes as numbers, which misdetects color images as greyscale.
    ./exact-greyscale.patch
  ];

  postPatch = ''
    rm zopfli/*.c
    # Upstream didn't update the version number for the 4.3 release.
    substituteInPlace minuimus.pl \
      --replace-fail "version 4.2 (" "version 4.3 (" \
      --replace-fail "my \$im_identify='identify-im6';" "my \$im_identify='magick';" \
      --replace-fail "my \$im_convert='convert-im6';" "my \$im_convert='magick';" \
      --replace-fail "my \$im_mode=0;" "my \$im_mode=1;"
    for program in "cab_analyze" "minuimus_def_helper" "minuimus_woff_helper"; do
      substituteInPlace minuimus.pl \
        --replace-fail "/usr/bin/$program" "${placeholder "out"}/bin/$program"
    done
    substituteInPlace makefile \
      --replace-fail "i686-w64-mingw32-gcc" "${stdenv.cc.targetPrefix}cc" \
      --replace-fail "gcc" "${stdenv.cc.targetPrefix}cc" \
      --replace-fail "zopfli/deflate.c zopfli/lz77.c zopfli/hash.c zopfli/tree.c zopfli/squeeze.c zopfli/blocksplitter.c  zopfli/cache.c zopfli/katajainen.c zopfli/util.c zopfli/zlib_container.c -lm" "-lzopfli" \
      --replace-fail "zopfli/deflate.c zopfli/lz77.c zopfli/hash.c zopfli/tree.c zopfli/squeeze.c zopfli/blocksplitter.c zopfli/cache.c zopfli/katajainen.c zopfli/util.c zopfli/zlib_container.c -lm" "-lzopfli"

    ${lib.optionalString (!withPdfsizeopt) ''
      substituteInPlace minuimus.pl \
        --replace-fail "pdfsizeopt(\$file) && pdfsizeopt(\$file, 1);" "# pdfsizeopt(\$file) && pdfsizeopt(\$file, 1);"
    ''}
  '';

  nativeBuildInputs = [
    makeWrapper
  ];

  buildInputs = [
    perl
    zlib
    zopfli
  ];

  buildFlags = lib.optionals stdenv.hostPlatform.isWindows [ "windows" ];

  installPhase = ''
    runHook preInstall
    install -Dm0755 --target-directory $out/bin \
      minuimus_def_helper \
      minuimus_woff_helper \
      cab_analyze \
      minuimus.pl \
      minuimus_swf_helper
    wrapProgram $out/bin/minuimus.pl \
      --set PERL5LIB $PERL5LIB \
      --prefix PATH : $out/bin \
      --prefix PATH : ${
        lib.makeBinPath (
          [
            advancecomp
            brotli
            bzip2
            cabextract
            file
            flac
            ffmpeg-headless
            flexigif
            gif2apng
            gifsicle
            gnutar
            gzip
            image_optim
            imagemagick
            imgdataopt
            jbig2enc
            jbig2dec
            jpeg2png
            jpegoptim
            # todo knusperli
            leanify
            libjpeg
            libtiff
            libwebp
            lzip
            media-juggler-png-optimizer
            mupdf-headless
            optipng
            p7zip
            poppler-utils
            tif22pnm # Not used directly, but existence is verified in minuimus.pl for pdfsizeopt
            pngout
            qpdf
            rzip
            sam2p # Not used directly, but existence is verified in minuimus.pl for pdfsizeopt
            unrar-free
            zip
            zpaq
          ]
          ++ lib.optionals withPdfsizeopt [
            pdfsizeopt
          ]
          ++ lib.optionals withPngout [
            pngout
          ]
          ++ lib.optionals stdenv.hostPlatform.isUnix [
            coreutils # sha256sum
            which
          ]
        )
      }
    runHook postInstall
  '';

  doInstallCheck = true;
  nativeInstallCheckInputs = [ versionCheckHook ];
  versionCheckProgram = "${placeholder "out"}/bin/minuimus.pl";

  passthru = {
    updateScript = nix-update-script { };
  };

  meta = {
    description = "A file optimiser utility script: You point it at a file, and it makes the file smaller without compromising the file contents.";
    homepage = "https://birds-are-nice.me/software/minuimus.html";
    license = lib.licenses.gpl3Only;
    platforms = lib.platforms.all;
    maintainers = with lib.maintainers; [ jwillikers ];
    mainProgram = "minuimus.pl";
  };
}
