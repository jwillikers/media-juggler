{
  advancecomp,
  b3sum,
  beets,
  calibre,
  chromaprint,
  diff-pdf,
  efficient-compression-tool,
  epubcheck,
  exiftool,
  ffmpeg,
  file,
  image_optim,
  imagemagick,
  isbntools,
  jq,
  keyfinder-cli,
  libjpeg_turbo,
  lib,
  m4b-tool,
  makeWrapper,
  media-juggler-png-optimizer,
  minuimus,
  mupdf-headless,
  nushell,
  odiff,
  oxipng,
  pdfsizeopt,
  perl,
  picard,
  poppler-utils,
  qpdf,
  rhash,
  rsync,
  stdenvNoCC,
  tesseract,
  tone,
  udisks,
  unzip,
  util-linux,
  zip,
}:
if lib.versionOlder nushell.version "0.99" then
  throw "media-juggler is not available for Nushell ${nushell.version}"
else
  stdenvNoCC.mkDerivation {
    pname = "media-juggler";
    version = "0.1.0";

    src = ./.;

    nativeBuildInputs = [ makeWrapper ];

    doCheck = true;

    buildInputs = [
      beets
      advancecomp
      b3sum
      calibre
      efficient-compression-tool
      ffmpeg
      file
      image_optim
      imagemagick
      isbntools
      # kcc
      keyfinder-cli
      m4b-tool
      media-juggler-png-optimizer
      minuimus
      mupdf-headless
      nushell
      odiff
      picard
      rhash
      rsync
      tesseract
      udisks
      unzip
      util-linux
      zip
    ];

    checkPhase = ''
      runHook preCheck
      nu media-juggler-lib-tests.nu
      nu import-music-tests.nu
      runHook postCheck
    '';

    installPhase = ''
      runHook preInstall
      install -D --mode=0755 --target-directory=$out/bin *.nu
      install -D --mode=0644 --target-directory=$out/bin/media-juggler-lib media-juggler-lib/*.nu
      wrapProgram $out/bin/export-to-ereader.nu \
        --prefix PATH : ${
          lib.makeBinPath [
            advancecomp
            calibre
            diff-pdf
            efficient-compression-tool
            image_optim
            media-juggler-png-optimizer
            minuimus
            odiff
            qpdf
            udisks
            unzip
            util-linux
            zip
          ]
        }
      wrapProgram $out/bin/import-audiobooks.nu \
        --prefix PATH : ${
          lib.makeBinPath [
            b3sum
            chromaprint
            diff-pdf
            efficient-compression-tool
            ffmpeg
            image_optim
            isbntools
            m4b-tool
            media-juggler-png-optimizer
            minuimus
            odiff
            qpdf
            rhash
            rsync
            tone
            unzip
            zip
          ]
        }
      wrapProgram $out/bin/import-comics.nu \
        --prefix PATH : ${
          lib.makeBinPath [
            advancecomp
            b3sum
            calibre
            diff-pdf
            efficient-compression-tool
            exiftool
            image_optim
            media-juggler-png-optimizer
            imagemagick
            # kcc
            minuimus
            mupdf-headless
            odiff
            qpdf
            rhash
            rsync
            tesseract
            udisks
            unzip
            util-linux
            zip
          ]
        }
      wrapProgram $out/bin/import-ebooks.nu \
        --prefix PATH : ${
          lib.makeBinPath [
            advancecomp
            calibre
            diff-pdf
            efficient-compression-tool
            epubcheck
            file
            image_optim
            isbntools
            media-juggler-png-optimizer
            minuimus
            mupdf-headless
            odiff
            qpdf
            rsync
            tesseract
            udisks
            unzip
            util-linux
            zip
          ]
        }
      wrapProgram $out/bin/import-music.nu \
        --prefix PATH : ${
          lib.makeBinPath [
            # todo optimize flacs like minuimus does?
            beets
            diff-pdf
            efficient-compression-tool
            image_optim
            # jpegli
            media-juggler-png-optimizer
            odiff
            qpdf
            rsync
            keyfinder-cli
            picard # For mbsubmit Beets plugin
          ]
        }
      wrapProgram $out/bin/shrink-lossless.nu \
        --prefix PATH : ${
          lib.makeBinPath [
            diff-pdf
            efficient-compression-tool
            exiftool
            image_optim
            jq
            libjpeg_turbo
            media-juggler-png-optimizer
            minuimus
            odiff
            oxipng
            pdfsizeopt
            perl
            poppler-utils
            qpdf
          ]
        }
      runHook postInstall
    '';
  }
