# Lossless optimizations for PDFs, PNGs and JPEGs that keep all metadata
#
# Each step's result is used only if it's smaller than the best result so far,
# and the checks find the same content and metadata as in the original.
# A step that fails is skipped.
#
# Checks for PDFs: diff-pdf (every page renders the same), pdftotext (same text,
# including invisible OCR layers), pdfinfo and pdfdetach (same links and
# attachments), exiftool (same PDF and XMP metadata), the same number of
# /Metadata entries, the same metadata in embedded JPEGs, and the same /ID.
# Checks for images: odiff (identical pixels) and exiftool (same metadata).

use std/log

# The size of a file in bytes
def file_size [file: path]: nothing -> int {
  ^stat -c %s $file | str trim | into int
}

# Run a slow command without letting the computer sleep, where that's possible
export def --wrapped run_inhibited [
  ...command: string # The command and its arguments
]: nothing -> record {
  let can_inhibit = (
    (which systemd-inhibit | is-not-empty)
    and ((do { ^systemd-inhibit --what=sleep:shutdown --who=media-juggler --why=test true } | complete).exit_code == 0)
  )
  if $can_inhibit {
    do {
      ^systemd-inhibit --what=sleep:shutdown --who=media-juggler "--why=Running expensive file optimizations" ...$command
    } | complete
  } else {
    do { run-external ($command | first) ...($command | skip 1) } | complete
  }
}

# Metadata as exiftool sees it, minus things that describe the file or its encoding rather than its content
#
# JPEG comments are in exiftool's File group, so they are read separately.
# exiftool can't read some cross-reference streams, like those pdfsizeopt writes, and then reports no PDF metadata at all.
# So a PDF is read from a copy rewritten by qpdf with a cross-reference table.
export def file_metadata []: path -> string {
  let original_file = $in
  let rewritten = (
    if ($original_file | path parse | get extension | str lowercase) == "pdf" {
      let copy = mktemp --suffix ".pdf" --tmpdir "media-juggler-lossless.XXXXXXXXXX"
      let result = do { ^qpdf $original_file --object-streams=disable --stream-data=preserve $copy } | complete
      # qpdf exits with 3 when there are only warnings.
      if $result.exit_code in [0 3] {
        $copy
      } else {
        rm --force $copy
        null
      }
    }
  )
  let file = $rewritten | default $original_file
  let tags = (
    do { ^exiftool -q -q -a -s -G1 -n --System:all --File:all --ExifTool:all --Composite:all -- $file }
    | complete
    | get stdout
    | lines
  )
  let comments = do { ^exiftool -q -q -a -s -G1 -File:Comment -- $file } | complete | get stdout | lines
  if $rewritten != null {
    rm --force $rewritten
  }
  $tags
  | where {|line| not ($line =~ '^\[PNG[^\]]*\]\s+(BitDepth|ColorType|Compression|Filter|Interlace|Palette\w*|Transparency)\s') }
  | where {|line| not ($line =~ '^\[PDF\]\s+(Linearized|PDFVersion)\s') }
  | append $comments
  | sort
  | str join "\n"
}

# Metadata which exiftool doesn't report for a PDF
#
# This is the number of /Metadata entries on pages, images, and so on, and the metadata in embedded JPEGs.
# JFIF and Adobe markers in JPEGs only describe the encoding.
export def pdf_inner_metadata []: path -> string {
  let pdf = $in
  let metadata_entries = (
    do { ^qpdf --json --json-key=qpdf $pdf }
    | complete
    | get stdout
    | ^jq '[.. | objects | select(has("/Metadata"))] | length'
    | str trim
  )
  let directory = mktemp --directory --tmpdir "media-juggler-lossless.XXXXXXXXXX"
  do { ^pdfimages -j $pdf ($directory | path join "i") } | complete | ignore
  let jpeg_metadata = (
    glob ($directory | path join "*.jpg")
    | sort
    | each {|jpeg|
      $jpeg | file_metadata | lines | where {|line| not ($line =~ '^\[(JFIF|Adobe)\]') }
    }
    | flatten
    | sort
  )
  rm --force --recursive $directory
  [$metadata_entries] | append $jpeg_metadata | str join "\n"
}

# Check whether two images have identical pixels
export def same_pixels [
  other: path # The image to compare with
]: path -> bool {
  let image = $in
  (do { ^odiff --threshold 0 --fail-on-layout $image $other } | complete).exit_code == 0
}

# Hashes of a PDF's text, links, and attachments
def pdf_content []: path -> string {
  let pdf = $in
  [
    (do { ^pdftotext -layout $pdf - } | complete | get stdout | hash md5)
    (do { ^pdfinfo -url $pdf } | complete | get stdout | hash md5)
    (do { ^pdfdetach -list $pdf } | complete | get stdout | hash md5)
  ] | str join "\n"
}

# Check whether two PDFs render the same and have the same text, links, and attachments
def same_pdf [
  other: path # The PDF to compare with
]: path -> bool {
  let pdf = $in
  if (do { ^diff-pdf $pdf $other } | complete).exit_code != 0 {
    return false
  }
  ($pdf | pdf_content) == ($other | pdf_content)
}

# Check that a candidate has the same content and metadata as the original
#
# Returns null if it does, and otherwise the reason it doesn't.
export def lossless_check [
  candidate: path # The optimized file
  kind: string # Either pdf or image
]: path -> oneof<nothing, string> {
  let original = $in
  if $kind == "pdf" {
    if not ($original | same_pdf $candidate) {
      return "pages, text, links or attachments differ"
    }
    if ($original | pdf_inner_metadata) != ($candidate | pdf_inner_metadata) {
      return "metadata inside the PDF differs"
    }
  } else {
    if not ($original | same_pixels $candidate) {
      return "pixels differ"
    }
  }
  let original_metadata = $original | file_metadata
  let candidate_metadata = $candidate | file_metadata
  # exiftool always reports a PDF's page count, unless it couldn't read the PDF.
  if $kind == "pdf" and not ([$original_metadata $candidate_metadata] | all {|m| $m =~ '(?m)^\[PDF\]\s+PageCount\s' }) {
    return "exiftool can't read the PDF's metadata"
  }
  if $original_metadata != $candidate_metadata {
    return "metadata differs"
  }
  null
}

# Is the candidate there, smaller than the best so far, and the same as the original?
def try_candidate [
  original: path
  best: path
  candidate: path
  kind: string
]: nothing -> record<better: bool, reason: any> {
  if not ($candidate | path exists) or (file_size $candidate) == 0 {
    return {better: false, reason: null}
  }
  if (file_size $candidate) >= (file_size $best) {
    return {better: false, reason: null}
  }
  let reason = $original | lossless_check $candidate $kind
  {better: ($reason == null), reason: $reason}
}

# Losslessly optimize a PNG, keeping all metadata
#
# Tries oxipng and then ect, with and without --reuse.
# If nothing passes the checks, tries again without colour type and palette changes.
# Returns the path to the smallest file which passed the checks, which is the original if none did.
export def shrink_png [
  working_directory: path # A directory for working files
]: path -> record<file: path, reasons: list<string>> {
  let original = $in
  mkdir $working_directory
  let candidate = $working_directory | path join "p.png"
  let ect_candidate = $working_directory | path join "e.png"
  let best_file = $working_directory | path join "best.png"
  mut best = $original
  mut reasons = []
  for flags in [[] ["--nc" "--np"]] {
    rm --force $candidate
    run_inhibited oxipng --opt max --strip none --quiet ...$flags --out $candidate -- $original | ignore
    # oxipng writes nothing if it can't make the file smaller.
    if not ($candidate | path exists) {
      ^cp -p -- $original $candidate
    }
    let result = try_candidate $original $best $candidate image
    if $result.reason != null {
      $reasons = $reasons | append $result.reason
    }
    if $result.better {
      ^cp -p -- $candidate $best_file
      $best = $best_file
    }
    for ect_flags in [[] ["--reuse"]] {
      ^cp -p -- $candidate $ect_candidate
      ^chmod u+w $ect_candidate
      run_inhibited ect -9 --mt-deflate ...$ect_flags $ect_candidate | ignore
      let result = try_candidate $original $best $ect_candidate image
      if $result.reason != null {
        $reasons = $reasons | append $result.reason
      }
      if $result.better {
        ^cp -p -- $ect_candidate $best_file
        $best = $best_file
      }
    }
    if $best != $original {
      break
    }
  }
  {file: $best, reasons: ($reasons | uniq)}
}

# Losslessly optimize a JPEG, keeping all metadata
#
# Tries image_optim, told to keep all metadata and without jhead, which strips Exif and rotates,
# and jpegtran -copy all, with and without -progressive.
# These keep the DCT coefficients, so the image data is unchanged.
# Returns the path to the smallest file which passed the checks, which is the original if none did.
export def shrink_jpeg [
  working_directory: path # A directory for working files
]: path -> record<file: path, reasons: list<string>> {
  let original = $in
  mkdir $working_directory
  mut best = $original
  mut reasons = []

  let image_optim_candidate = $working_directory | path join "io.jpg"
  ^cp -p -- $original $image_optim_candidate
  ^chmod u+w $image_optim_candidate
  # Ignore config files, so that lossy compression can't be enabled.
  (
    run_inhibited image_optim --config-paths "" --no-progress --no-jhead --jpegoptim-strip none
      --jpegtran-copy-chunks "true" $image_optim_candidate
    | ignore
  )
  let result = try_candidate $original $best $image_optim_candidate image
  if $result.reason != null {
    $reasons = $reasons | append $result.reason
  }
  if $result.better {
    $best = $image_optim_candidate
  }

  let candidate = $working_directory | path join "j.jpg"
  let best_file = $working_directory | path join "best.jpg"
  for flags in [["-optimize"] ["-optimize" "-progressive"]] {
    rm --force $candidate
    do { ^jpegtran -copy all ...$flags -outfile $candidate $original } | complete | ignore
    let result = try_candidate $original $best $candidate image
    if $result.reason != null {
      $reasons = $reasons | append $result.reason
    }
    if $result.better {
      ^cp -p -- $candidate $best_file
      $best = $best_file
    }
  }
  {file: $best, reasons: ($reasons | uniq)}
}

# The first, permanent half of a PDF's /ID as JSON, which is "null" if it has none
export def pdf_id []: path -> string {
  let pdf = $in
  let result = do { ^qpdf --json --json-key=qpdf --json-object=trailer $pdf } | complete
  if $result.exit_code not-in [0 3] {
    return "null"
  }
  $result.stdout | from json | get qpdf.1.trailer.value | get --optional "/ID" | get --optional 0 | to json --raw
}

# Put the original's /ID back into a PDF written by pdfsizeopt
#
# It goes straight into the cross-reference stream's dictionary, which is the last object in the file, so no offsets change.
# A pass with qpdf would do it too, but makes the file bigger.
export def pdf_restore_id [
  input: path # The PDF written by pdfsizeopt
  output: path # Where to write the PDF with the /ID restored
]: path -> bool {
  let original = $in
  let result = do { ^qpdf --json --json-key=qpdf --json-object=trailer $original } | complete
  let ids = (
    if $result.exit_code in [0 3] {
      $result.stdout | from json | get qpdf.1.trailer.value | get --optional "/ID" | default []
    } else {
      []
    }
  )
  if ($ids | is-empty) {
    ^cp -- $input $output
    return true
  }
  let script = r#'
    use strict; my ($in, $out, @ids) = @ARGV;
    local $/; open(my $i, "<:raw", $in) or die; my $d = <$i>;
    my @hex = map { /^b:([0-9a-f]*)$/ ? "<$1>" : /^u:([\x20-\x7e]*)$/ ? "<" . unpack("H*", $1) . ">" : die "odd ID" } @ids;
    $d =~ /startxref\s+(\d+)\s+%%EOF\s*$/ or die "no startxref";
    pos($d) = $1; $d =~ /\G\s*\d+ \d+ obj\s*<</gc or die "no xref stream";
    substr($d, pos($d), 0) = "/ID[" . join("", @hex) . "]";
    open(my $o, ">:raw", $out) or die; print $o $d; close($o) or die;
  '#
  let result = do { ^perl -e $script $input $output ...$ids } | complete
  if $result.exit_code != 0 {
    log debug $"Failed to restore the PDF /ID: ($result.stderr)"
  }
  $result.exit_code == 0
}

# Losslessly re-encode the JPEG images in a PDF with jpegtran, keeping all of their markers
#
# Neither pdfsizeopt nor minuimus does this for us.
# pdfsizeopt never re-encodes /DCTDecode streams.
# minuimus only finds them when the dictionary entries are separated by spaces, and it strips their markers, which the checks reject.
# jpegtran only changes the entropy coding, so the DCT coefficients, and the decoded pixels, stay the same.
# Each JPEG stream is replaced by the smallest of jpegtran -optimize and -optimize -progressive, when that's smaller.
# Stream dictionaries are kept as they are, apart from /Length, which qpdf sets.
# Inline images and streams with more than one filter are left alone, as are encrypted PDFs.
# Returns true when at least one JPEG was replaced and the output was written.
export def pdf_optimize_jpegs [
  output: path # Where to write the PDF
  working_directory: path # A directory for working files
]: path -> bool {
  let pdf = $in
  # qpdf --is-encrypted exits with 0 for an encrypted PDF.
  if (do { ^qpdf --is-encrypted $pdf } | complete).exit_code == 0 {
    return false
  }
  let streams_directory = $working_directory | path join "jpeg-streams"
  mkdir $streams_directory
  let dump = (
    do {
      (
        ^qpdf --json --json-key=qpdf --json-stream-data=file
          $"--json-stream-prefix=($streams_directory | path join s)" --decode-level=none $pdf
      )
    }
    | complete
  )
  # qpdf exits with 3 when there are only warnings.
  if $dump.exit_code not-in [0 3] {
    return false
  }
  let json = $dump.stdout | from json
  let updates = (
    $json.qpdf.1
    | transpose key value
    | where {|object|
      (
        ($object.value | get --optional stream.datafile) != null
        and ($object.value | get --optional stream.dict."/Filter") in ["/DCTDecode" ["/DCTDecode"]]
      )
    }
    | each {|object|
      let data = $object.value.stream.datafile
      let size = file_size $data
      let smallest = (
        [["-optimize"] ["-optimize" "-progressive"]]
        | enumerate
        | each {|flags|
          let jpeg = $"($data).($flags.index).jpg"
          let result = do { ^jpegtran -copy all ...$flags.item -outfile $jpeg $data } | complete
          if $result.exit_code == 0 and ($jpeg | path exists) and (file_size $jpeg) > 0 {
            {file: $jpeg size: (file_size $jpeg)}
          }
        }
        | compact
        | sort-by size
        | get --optional 0
      )
      if $smallest != null and $smallest.size < $size {
        {($object.key): {stream: {dict: $object.value.stream.dict datafile: $smallest.file}}}
      }
    }
    | compact
  )
  if ($updates | is-empty) {
    return false
  }
  let update_file = $working_directory | path join "jpeg-update.json"
  {qpdf: [$json.qpdf.0 ($updates | reduce --fold {} {|update, all| $all | merge $update })]} | to json | save --force $update_file
  # Linearize PDFs over 1 MiB, as media-juggler does, so they render quickly over the web.
  let linearize = if (file_size $pdf) > 1048576 { ["--linearize"] } else { [] }
  let result = (
    do {
      (
        ^qpdf $pdf $"--update-from-json=($update_file)" --stream-data=preserve --object-streams=preserve
          ...$linearize $output
      )
    }
    | complete
  )
  $result.exit_code in [0 3] and ($output | path exists)
}

# Run pdfsizeopt with the image optimizers media-juggler uses
def --wrapped run_pdfsizeopt [
  working_directory: path
  input: path
  output: path
  ...flags: string
]: nothing -> nothing {
  let pdfsizeopt_directory = $working_directory | path join "pso"
  mkdir $pdfsizeopt_directory
  # media-juggler-png-optimizer.nu writes its working files to the current directory.
  let result = do {
    cd $working_directory
    run_inhibited pdfsizeopt $"--tmp-dir=($pdfsizeopt_directory)" ...$flags $input $output
  }
  log debug $"pdfsizeopt ($flags | str join ' ') exited with ($result.exit_code)"
}

# Losslessly optimize a PDF, keeping all metadata
#
# Runs minuimus, qpdf with zopfli, jpegtran for JPEG images, and pdfsizeopt for streams and then images, again without jbig2 if that changes the pages.
# Fonts are not optimized, because pdfsizeopt needs Ghostscript internals for that which Ghostscript 10 removed.
# After pdfsizeopt, the PDF's /ID, which pdfsizeopt drops, is restored, and the PDF is linearized with qpdf if it is over 1 MiB.
# Returns the path to the smallest file which passed the checks, which is the original if none did.
export def shrink_pdf [
  working_directory: path # A directory for working files
  ...minuimus_args: string # Arguments to pass to minuimus.pl
]: path -> record<file: path, reasons: list<string>> {
  let original = $in
  mkdir $working_directory
  let working_directory = $working_directory | path expand
  let file = {|name| $working_directory | path join $name }
  mut best = $original
  mut reasons = []

  let candidate = do $file "m.pdf"
  ^cp -p -- $original $candidate
  ^chmod u+w $candidate
  # Without --keep-meta, minuimus strips the markers of JPEGs inside PDFs and the XMP metadata of their objects.
  with-env {QPDF_ZOPFLI: "force"} { run_inhibited minuimus.pl --keep-meta ...$minuimus_args $candidate } | ignore
  let result = try_candidate $original $best $candidate pdf
  if $result.reason != null { $reasons = $reasons | append $result.reason }
  if $result.better { $best = $candidate }

  let candidate = do $file "q.pdf"
  let input = $best
  (
    with-env {QPDF_ZOPFLI: "force"} {
      (
        run_inhibited qpdf $input --compress-streams=y --compression-level=9 --stream-data=compress
          --decode-level=generalized --object-streams=generate --recompress-flate --linearize $candidate
      )
    }
    | ignore
  )
  let result = try_candidate $original $best $candidate pdf
  if $result.reason != null { $reasons = $reasons | append $result.reason }
  if $result.better { $best = $candidate }

  let candidate = do $file "j.pdf"
  let input = $best
  if ($input | pdf_optimize_jpegs $candidate $working_directory) {
    let result = try_candidate $original $best $candidate pdf
    if $result.reason != null { $reasons = $reasons | append $result.reason }
    if $result.better { $best = $candidate }
  }

  let before_pdfsizeopt = $best
  # qpdf --is-encrypted exits with 0 for an encrypted PDF.
  if (do { ^qpdf --is-encrypted $original } | complete).exit_code != 0 {
    let png_optimizers = "media_juggler_png_optimizer,imgdataopt"

    let candidate = do $file "s.pdf"
    (
      run_pdfsizeopt $working_directory $best $candidate --do-optimize-fonts=no --do-optimize-images=no
        --do-optimize-streams=yes $"--use-image-optimizer=($png_optimizers),jbig2"
    )
    let result = try_candidate $original $best $candidate pdf
    if $result.reason != null { $reasons = $reasons | append $result.reason }
    if $result.better { $best = $candidate }

    let candidate = do $file "i.pdf"
    (
      run_pdfsizeopt $working_directory $best $candidate --do-optimize-fonts=no --do-optimize-images=yes
        --do-optimize-streams=no $"--use-image-optimizer=($png_optimizers),jbig2"
    )
    let result = try_candidate $original $best $candidate pdf
    if $result.reason != null { $reasons = $reasons | append $result.reason }
    if $result.better {
      $best = $candidate
    } else {
      let candidate = do $file "i2.pdf"
      (
        run_pdfsizeopt $working_directory $best $candidate --do-optimize-fonts=no --do-optimize-images=yes
          --do-optimize-streams=no $"--use-image-optimizer=($png_optimizers)"
      )
      let result = try_candidate $original $best $candidate pdf
      if $result.reason != null { $reasons = $reasons | append $result.reason }
      if $result.better { $best = $candidate }
    }
  }

  if $best != $before_pdfsizeopt {
    let with_id = do $file "id.pdf"
    if ($original | pdf_restore_id $best $with_id) {
      $best = $with_id
      # Linearize PDFs over 1 MiB, as media-juggler does, so they render quickly over the web.
      if (file_size $best) > 1048576 {
        let linearized = do $file "final.pdf"
        let input = $best
        do { ^qpdf $input --linearize --stream-data=preserve $linearized } | complete | ignore
        $best = $linearized
      }
    }
    # If finishing used up what pdfsizeopt saved, go back to the step before.
    let result = try_candidate $original $before_pdfsizeopt $best pdf
    if not $result.better {
      if $result.reason != null { $reasons = $reasons | append $result.reason }
      $best = $before_pdfsizeopt
    }
  }

  let original_id = $original | pdf_id
  if $original_id != "null" and $original_id != ($best | pdf_id) {
    $reasons = $reasons | append "PDF /ID differs"
    $best = $original
  }
  {file: $best, reasons: ($reasons | uniq)}
}

# Check whether an image has a C2PA manifest, which is signed provenance that any change to the file invalidates
export def has_c2pa_manifest []: path -> bool {
  let file = $in
  (do { ^exiftool -q -q -a -s -G1 -JUMBF:all -- $file } | complete | get stdout | str trim | is-not-empty)
}
