#!/usr/bin/env nu

# Make PDFs, PNGs and JPEGs smaller without changing their content or losing metadata
#
# A file is replaced only when every check passes and the result is smaller.
# The original's modification time, permissions, and attributes are kept.
# Folders are searched recursively.
#
# PDF: minuimus, qpdf with zopfli, jpegtran for JPEG images, then pdfsizeopt for streams and images.
# PNG: oxipng and ect, keeping all chunks.
# JPEG: image_optim and jpegtran, keeping all markers.
# PNGs and JPEGs with a C2PA manifest are skipped, since any change invalidates the signature.
#
# See media-juggler-lib/lossless.nu for the details of each step and check.

use std/log
use media-juggler-lib *

const extensions = ["pdf" "png" "jpg" "jpeg"]

# Replace a file with its optimized version, all at once, so an interruption can't leave half a file
def replace_file [
  file: path # The file to replace
  optimized: path # The optimized version
  original_copy: path # An unmodified copy of the original, for the modification time
]: nothing -> bool {
  let directory = $file | path dirname
  let new = $directory | path join $".shrink-lossless-(random chars --length 10).($file | path parse | get extension)"
  # Copying the file first keeps the original's permissions and attributes.
  try {
    ^cp --preserve=all -- $file $new
    open --raw $optimized | save --force --raw $new
    ^cmp -s $optimized $new
    ^touch -r $original_copy $new
    ^mv -f -- $new $file
    true
  } catch {
    rm --force $new
    false
  }
}

def main [
  ...paths: path # The files and folders to optimize
  --keep-working-files # Keep the working files even when nothing went wrong
] {
  if ($paths | is-empty) {
    log error "No files or folders given"
    exit 1
  }
  let files = (
    $paths
    | each {|p|
      let p = $p | path expand
      if ($p | path type) == "dir" {
        $extensions
        | each {|e| glob --no-dir $"($p)/**/*.{($e),($e | str uppercase)}" }
        | flatten
        | uniq
        | sort
      } else {
        [$p]
      }
    }
    | flatten
  )

  mut total_before = 0
  mut total_after = 0
  for file in $files {
    let name = $file | path basename
    let kind = $file | path parse | get extension | str lowercase
    if $kind not-in $extensions {
      print $"($name): skipped \(not a PDF, PNG or JPEG\)"
      continue
    }
    if $kind != "pdf" and ($file | has_c2pa_manifest) {
      print $"($name): skipped \(it has a C2PA manifest, which any change would invalidate\)"
      continue
    }
    let working_directory = mktemp --directory --tmpdir "shrink-lossless.XXXXXXXXXX"
    let original = $working_directory | path join $"orig.($kind)"
    ^cp -p -- $file $original
    let result = (
      match $kind {
        "pdf" => ($original | shrink_pdf $working_directory)
        "png" => ($original | shrink_png $working_directory)
        _ => ($original | shrink_jpeg $working_directory)
      }
    )
    let before = ls $original | get size | first | into int
    let after = ls $result.file | get size | first | into int
    $total_before += $before
    if $result.file != $original {
      if not (replace_file $file $result.file $original) {
        print --stderr $"($name): couldn't be replaced; original kept. Working files left in ($working_directory)"
        $total_after += $before
        continue
      }
      $total_after += $after
      let percent = 100 * ($before - $after) / $before | math round --precision 1
      print $"($name): ($before) → ($after) bytes \(($percent)% smaller\)"
      if not $keep_working_files { rm --force --recursive $working_directory }
    } else {
      $total_after += $before
      if ($result.reasons | is-not-empty) {
        print $"($name): original kept; a smaller version failed a check \(($result.reasons | str join '; ')\). Working files left in ($working_directory)"
      } else {
        print $"($name): no saving, original kept"
        if not $keep_working_files { rm --force --recursive $working_directory }
      }
    }
  }
  if $total_before > 0 {
    let percent = 100 * ($total_before - $total_after) / $total_before | math round --precision 1
    print $"Total: ($total_before) → ($total_after) bytes \(($percent)% smaller\)"
  }
}
