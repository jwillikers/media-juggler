{
  fetchFromGitHub,
  lib,
  stdenvNoCC,
  zip,
}:
stdenvNoCC.mkDerivation rec {
  pname = "embedcomicmetadata";
  version = "1.38-unstable-2026-07-26";

  src = fetchFromGitHub {
    owner = "dickloraine";
    repo = "EmbedComicMetadata";
    rev = "ae4fe95fd5e4d8b59b5cf9e51ef8a441288d0e31";
    hash = "sha256-do1d6hH/4tfwZN5d0Y658LYHZFCy84fg4EzfMoblxBc=";
  };

  nativeBuildInputs = [ zip ];

  buildPhase = ''
    runHook preBuild
    zip --recurse-paths EmbedComicMetadata *
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -D --mode=0644 --target-directory=$out/lib/calibre/calibre-plugins EmbedComicMetadata.zip
    runHook postInstall
  '';

  meta = {
    homepage = "https://www.mobileread.com/forums/showthread.php?t=264710";
    changelog = "https://github.com/dickloraine/EmbedComicMetadata/releases/tag/v${version}";
    platforms = with lib.platforms; linux ++ darwin ++ windows;
    license = with lib.licenses; [ gpl3Only ];
    maintainers = with lib.maintainers; [ jwillikers ];
  };
}
