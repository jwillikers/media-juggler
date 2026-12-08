# Tests for the lossless functions in media-juggler-lib

use std/assert

use ../media-juggler-lib *
use helpers/fixtures.nu *

# Create a PDF with one page showing a baseline JPEG with a comment marker
def create_pdf_with_jpeg [
  directory: path
  comment: string
]: path -> path {
  let pdf = $in
  let source = $directory | path join "source.ppm"
  ^magick -seed 1 -size 256x256 plasma:fractal $source
  let plain = $directory | path join "plain.jpg"
  ^cjpeg -quality 90 -outfile $plain $source
  let jpeg = $directory | path join "image.jpg"
  ^wrjpgcom -comment $comment $plain | save --raw $jpeg
  let page = $directory | path join "page.txt"
  [
    "%%MediaBox 0 0 256 256"
    $"%%Image Im0 ($jpeg)"
    "q 256 0 0 256 0 0 cm /Im0 Do Q"
  ] | str join "\n" | save $page
  ^mutool create -o $pdf $page
  $pdf
}

# The comments of the JPEG images in a PDF
def pdf_jpeg_comments []: path -> list<string> {
  let pdf = $in
  let directory = mktemp --directory --tmpdir
  ^pdfimages -j $pdf ($directory | path join "i")
  let comments = (
    glob ($directory | path join "*.jpg")
    | sort
    | each {|jpeg| ^exiftool -s3 -File:Comment $jpeg | str trim }
  )
  rm --recursive $directory
  $comments
}

export def test_pdf_optimize_jpegs [] {
  let directory = mktemp --directory --tmpdir
  let pdf = $directory | path join "input.pdf" | create_pdf_with_jpeg $directory "Scanned by media-juggler tests"
  assert equal ($pdf | pdf_jpeg_comments) ["Scanned by media-juggler tests"]
  let output = $directory | path join "output.pdf"
  let working_directory = $directory | path join "work"
  mkdir $working_directory
  assert ($pdf | pdf_optimize_jpegs $output $working_directory)
  assert ((ls $output | get size.0) < (ls $pdf | get size.0))
  assert equal ($pdf | lossless_check $output pdf) null
  assert equal ($output | pdf_jpeg_comments) ["Scanned by media-juggler tests"]
  rm --recursive $directory
}

export def test_pdf_optimize_jpegs_without_jpegs [] {
  let directory = mktemp --directory --tmpdir
  let pdf = $directory | path join "input.pdf" | create_pdf ["No images here"]
  let output = $directory | path join "output.pdf"
  let working_directory = $directory | path join "work"
  mkdir $working_directory
  assert not ($pdf | pdf_optimize_jpegs $output $working_directory)
  assert not ($output | path exists)
  rm --recursive $directory
}
