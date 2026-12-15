# pipeline/3_Batch_Generation.R
#
# DO NOT RUN THIS SCRIPT YOURSELF: it is run by GENERATE_BATCH.R in the project
# folder (once per coder), which also holds all its settings.
#
# Step 3 of the pipeline. Makes the package for one coder: a folder, and a .zip
# of it to send, with everything the coder needs:
#   Phase1_Anouk/
#     Setup_instructions.pdf, ...   the instruction files
#     index.html                    the coder opens this
#     Phase1_Anouk_P001_10.zip      the batch: the coder uploads it in index.html
#                                   without unzipping it
# The batch .zip holds only the PDFs for that batch, the filtered links-and-
# keywords report, papers_batch.json and index.html (which the coder's backups
# and the batches for third coders are made with). The instructions are not in
# it, as everything in it also ends up in the coder's backups.
#
# Steps 1 and 2 (pipeline/1_pdf_to_XML.qmd, pipeline/2_link_and_keyword_
# extraction.qmd) must have run before; this script only reads their merged
# output (auto_report_input_data.rds) and packages a filtered subset of it.
# R/report_template.qmd is an internal template this script renders (see the
# "Render" section below).
#
# All paths are relative to the project folder: GENERATE_BATCH.R runs this
# script with the project folder as working directory.

library(dplyr)
library(jsonlite)
library(quarto)

source("R/batch_json.R")

project_root <- getwd()

# ── Settings ─────────────────────────────────────────────────────────────────
# Settings come from GENERATE_BATCH.R. The values after %||% are only fallbacks
# for when this script is run on its own, which is not needed.

cfg <- if (exists("batch_settings", envir = globalenv())) get("batch_settings", envir = globalenv()) else list()

coder_id   <- cfg$coder_id %||% "coder01"
batch_name <- cfg$batch_name %||% ""   # e.g. "Phase1"; starts the folder name

# Papers to include: an explicit ID vector. Use sprintf() for a contiguous
# range, or list specific IDs directly.
batch_ids <- cfg$batch_ids %||% sprintf("P%03d", 1:15)
# batch_ids <- c("P003", "P017", "P204")

pdf_path    <- cfg$pdf_folder  %||% "Pilot3/files"                 # PDFs (incl. subfolders)
data_file   <- cfg$data_file   %||% "auto_report_input_data.rds"   # step 2's merged output
batches_dir <- cfg$batches_dir %||% "Batches"
instruction_files <- cfg$instruction_files %||% character(0)   # put next to index.html

# ── Internal wiring — shouldn't normally need to change ─────────────────────
# All fixed names coming from, or feeding into, the rest of the pipeline.

report_qmd  <- "R/report_template.qmd"
index_file  <- "index.html"

# ── Load and filter ──────────────────────────────────────────────────────────

if (!file.exists(data_file)) stop("Data file not found: ", data_file)
articles <- readRDS(data_file)

missing_ids <- setdiff(batch_ids, articles$ID)
if (length(missing_ids) > 0)
  warning("Requested IDs not found in ", data_file, ": ", paste(missing_ids, collapse = ", "))

batch <- articles %>% filter(ID %in% batch_ids)
if (nrow(batch) == 0) stop("None of the requested IDs were found in ", data_file)

message("Packaging ", nrow(batch), " of ", length(batch_ids), " requested papers for ", coder_id)

# ── Create output folders ────────────────────────────────────────────────────

# Name of the batch: the batch name (if set), the coder, the first paper of
# each run of consecutive paper numbers, and the number of papers, e.g.
# "Phase1_Anouk_P001_P061_40" for P001-P020 and P061-P080 (a range like
# P001-P080 would suggest all 80 papers)
id_nums <- suppressWarnings(as.integer(sub("^[^0-9]*", "", batch$ID)))
if (anyNA(id_nums)) {
  run_starts <- batch$ID[1]
} else {
  ord <- order(id_nums)
  run_starts <- batch$ID[ord][c(TRUE, diff(id_nums[ord]) != 1)]
}
folder_name <- paste(c(if (nzchar(batch_name)) batch_name, coder_id, run_starts, nrow(batch)), collapse = "_")

# The package has one batch, so its name needs no papers, e.g. "Phase1_Anouk".
# One that holds a batch with other papers is not overwritten: it may have been
# sent, or be the wrong one to send now.
package_name <- paste(c(if (nzchar(batch_name)) batch_name, coder_id), collapse = "_")
package_dir  <- file.path(batches_dir, package_name)
other_batch  <- setdiff(list.files(package_dir, pattern = "\\.zip$"), paste0(folder_name, ".zip"))
if (length(other_batch) > 0)
  stop(package_dir, " already has a batch with other papers (", paste(other_batch, collapse = ", "), "). ",
       "Delete or move that folder and its .zip if they are outdated, or use another batch_name.")
dir.create(package_dir, recursive = TRUE, showWarnings = FALSE)

# The batch folder itself is put together in a temporary folder and only its
# .zip goes into the package
build_dir <- tempfile("batch_")
out_dir   <- file.path(build_dir, folder_name)
pdf_dir   <- file.path(out_dir, "pdfs")
dir.create(pdf_dir, recursive = TRUE, showWarnings = FALSE)

# ── Copy only the needed PDFs, flattened by doi_no_slash ────────────────────

pdf_files  <- list.files(pdf_path, pattern = "\\.pdf$", recursive = TRUE, full.names = TRUE)
pdf_lookup <- setNames(pdf_files, tools::file_path_sans_ext(basename(pdf_files)))

missing_pdfs <- character(0)
for (doi in batch$doi_no_slash) {
  src <- pdf_lookup[doi]
  if (is.na(src)) {
    missing_pdfs <- c(missing_pdfs, doi)
    next
  }
  file.copy(src, file.path(pdf_dir, paste0(doi, ".pdf")), overwrite = TRUE)
}
if (length(missing_pdfs) > 0)
  warning("No PDF found for these doi_no_slash values: ", paste(missing_pdfs, collapse = ", "))

message("Copied ", nrow(batch) - length(missing_pdfs), " of ", nrow(batch), " PDFs")

# ── Render the filtered report ───────────────────────────────────────────────
# batch_ids and pdf_link_dir are passed as Quarto params (see the template's
# YAML) so the report is filtered to this batch and its PDF links point at
# the flat pdfs/ folder above, instead of the template's default full-corpus
# behavior. pdf_path and data_file are passed too, so the report looks for the
# PDFs (to decide whether to show an "Open PDF" link) and the data in the same
# places as this script. execute_dir is set explicitly to the project root because
# report_qmd now lives in R/ — without it, the template's own relative paths
# (data_file, pdf_path) would resolve relative to R/ instead and fail.
#
# Note: execute_dir only affects where *code* runs, not where the *output
# file* lands — quarto always writes output_file next to the input .qmd
# (i.e. into R/), regardless of execute_dir. So the rendered file has to be
# looked up there before it can be copied into the batch folder.

tmp_report <- "_batch_render_tmp.html"
quarto_render(
  input = report_qmd,
  output_file = tmp_report,
  execute_dir = project_root,
  execute_params = list(batch_ids = batch$ID, pdf_link_dir = "pdfs",
                        pdf_path = pdf_path, data_file = data_file)
)
rendered_path <- file.path(dirname(report_qmd), tmp_report)
file.copy(rendered_path, file.path(out_dir, "support_file.html"), overwrite = TRUE)
file.remove(rendered_path)

# ── Write the papers batch JSON (upload target for index.html) ──────────────
# Matches pilot_batch.json's structure: papers[] (short "Author (Year)"
# labels for the sidebar) plus records[] (pre-fills each paper's metadata
# fields in the protocol form — authors, year, journal, title, DOI).

write_batch_json(batch, file.path(out_dir, paste0("papers_batch_", coder_id, ".json")), coder_id = coder_id)

# ── Copy index.html and the instructions ─────────────────────────────────────

file.copy(index_file, file.path(out_dir, "index.html"), overwrite = TRUE)

package_files <- c(instruction_files, index_file)
copied <- file.copy(package_files, package_dir, overwrite = TRUE)
if (!all(copied))
  stop("Could not copy to ", package_dir, ": ", paste(package_files[!copied], collapse = ", "),
       " (is the file there, and not open in another program?)")

# ── Zip it up ─────────────────────────────────────────────────────────────────
# Shells out to a zip executable rather than using the zip package's zip()/
# utils::zip() — both reliably segfault on OneDrive-synced folders on this
# machine (likely the NTFS security-descriptor metadata OneDrive attaches to
# synced files, which their bundled libzip binding chokes on). The plain
# zip.exe CLI (either on PATH, or the copy the zip package ships internally)
# handles the same folder without issue.

find_zip_exe <- function() {
  on_path <- Sys.which("zip")
  if (nzchar(on_path)) return(unname(on_path))
  bundled <- system.file("bin", "x64", "zip.exe", package = "zip")
  if (nzchar(bundled) && file.exists(bundled)) return(bundled)
  NA_character_
}

# Zips `files` (folders or files inside `dir`) into zip_file; TRUE if it worked
make_zip <- function(zip_exe, dir, files, zip_file) {
  zip_file <- file.path(normalizePath(dirname(zip_file)), basename(zip_file))
  # zip adds to an existing archive instead of replacing it, so start fresh
  unlink(zip_file)
  old_wd <- setwd(dir)
  # tryCatch/finally instead of on.exit(): also restores the folder when stopped
  status <- tryCatch(
    system2(zip_exe, args = c("-r", "-q", shQuote(zip_file, type = "cmd"), shQuote(files, type = "cmd"))),
    finally = setwd(old_wd))
  if (status != 0) warning("zip exited with status ", status, " for ", zip_file)
  status == 0 && file.exists(zip_file)
}

zip_exe    <- find_zip_exe()
batch_zip  <- file.path(package_dir, paste0(folder_name, ".zip"))
zip_path   <- file.path(batches_dir, paste0(package_name, ".zip"))   # the one to send

unlink(file.path(package_dir, folder_name), recursive = TRUE)   # from a run without zip, see below
if (!is.na(zip_exe) && make_zip(zip_exe, build_dir, folder_name, batch_zip)) {
  package_files <- c(basename(package_files), basename(batch_zip))
  if (!make_zip(zip_exe, batches_dir, file.path(package_name, package_files), zip_path)) zip_path <- NA_character_
  # Only these files are zipped, so nothing left from before is sent along
  extra <- setdiff(list.files(package_dir), package_files)
  if (length(extra) > 0)
    warning("Not in ", package_name, ".zip, as this script did not make them: ", paste(extra, collapse = ", "))
} else {
  # Without a zip program: the batch as a folder, which index.html also accepts
  warning("No .zip files made for ", coder_id, " (no working zip program on PATH or in the 'zip' package). ",
          "The batch is in ", package_dir, " as a folder: zip it manually, then zip ", package_dir, ".")
  unlink(zip_path)
  file.copy(out_dir, package_dir, recursive = TRUE)
  zip_path <- NA_character_
}
unlink(build_dir, recursive = TRUE)

# ── Summary ───────────────────────────────────────────────────────────────────

message("\nPackage ready for ", coder_id, ":")
message("  Send:   ", if (is.na(zip_path)) "(.zip not created — see warning)" else zip_path)
message("  Folder: ", package_dir)
message("  Papers: ", nrow(batch), " / ", length(batch_ids), " requested")
if (length(missing_ids) > 0)  message("  Missing from data: ", paste(missing_ids, collapse = ", "))
if (length(missing_pdfs) > 0) message("  Missing PDFs:      ", paste(missing_pdfs, collapse = ", "))
