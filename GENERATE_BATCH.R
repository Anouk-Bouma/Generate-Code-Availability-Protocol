# GENERATE_BATCH.R
#
# THIS IS THE ONLY SCRIPT YOU RUN to generate coder batches. Change the
# settings below, then run the whole script (in RStudio: open the .Rproj, then
# click "Source").
#
# It runs the pipeline steps in the pipeline/ folder in order, each with the
# settings from this file:
#   1. pipeline/1_pdf_to_XML.qmd                   PDFs -> TEI-XML via GROBID
#                                                   (only PDFs without an XML yet)
#   2. pipeline/2_link_and_keyword_extraction.qmd  XML + BibTeX -> one data file
#                                                   with paper IDs (P001, P002,
#                                                   ...), links and keyword matches
#   3. pipeline/3_Batch_Generation.R               one package per coder in
#                                                   batches_dir: a folder, and a
#                                                   .zip of it to send, with the
#                                                   instructions, index.html and the
#                                                   batch .zip to upload there
# You don't need to open, edit or run the scripts in pipeline/ or R/.

# ══ Settings ══════════════════════════════════════════════════════════════════

# ── Papers and input files ────────────────────────────────────────────────────

pdf_folder <- "Pilot3/files"   # folder with the PDFs (subfolders are searched too)
xml_folder <- "Pilot3"         # folder for the XML files (step 1 writes, step 2 reads)
bib_file   <- "Pilot3.bib"     # BibTeX export (e.g. from Zotero) with the papers' metadata

# Only keep the papers marked as included (column `included`) in an inclusion
# file? FALSE keeps every paper in the BibTeX file that has a DOI.
use_inclusion_file <- FALSE
inclusion_file     <- "all_articles.rds"   # needs columns doi_no_slash and included

# ── The batches ───────────────────────────────────────────────────────────────

# Name for this round of batches, put at the start of every name: batch_name <-
# "Phase1" gives e.g. "Phase1_Anouk.zip" with the batch "Phase1_Anouk_P001_10.zip".
# Use "" for no name. Letters, numbers, - and _ only (no spaces).
batch_name <- "Phase1"

# One batch is made per coder, with the papers listed for that coder: the
# coder ID, then their paper numbers. Write numbers (1:20 is P001-P020) or
# paper IDs (c("P003", "P017")). Coders can get the same or different papers:
#   batches <- list(
#     Anouk  = c(1:20, 61:80),   # P001-P020 and P061-P080
#     Marcel = c(1:20, 41:60),
#     Lieke  = 21:60,
#     Robbie = c(21:40, 61:80)
#   )
# For a coder ID with spaces or other special characters, use quotes:
# "Coder 1" = 1:20.
batches <- list(
  CoderAB  = 1:15,
  CoderLV  = 1:15,
  CoderMvA = 1:15,
  CoderRvA = 1:15
)

# Files for the coders, put next to index.html in every package (not in the
# batch .zip). They are copied from the project folder. The script stops if one
# is missing; to make packages without a file, remove it from the list.
instruction_files <- c("Setup_instructions.pdf", "Code_Availability_Protocol.pdf")

# ── Which steps to run ────────────────────────────────────────────────────────

# Step 1 (PDF -> XML). Only converts PDFs without an XML in xml_folder, so it is
# quick when nothing is new. Needs the GROBID server below to be online.
run_pdf_to_xml <- TRUE

# Step 2 (build the data file). Note: paper IDs are assigned by position in the
# BibTeX file (and inclusion file). If you change those inputs after sending out
# batches, IDs can shift; set this to FALSE to keep the existing data file.
run_extraction <- TRUE

# ── Advanced (normally no need to change) ─────────────────────────────────────

grobid_url  <- "https://grobid.hti.ieis.tue.nl"  # other servers: https://www.scienceverse.org/metacheck/convert.json
data_file   <- "auto_report_input_data.rds"      # data file written by step 2, read by step 3
batches_dir <- "Batches"                         # where the packages for the coders are written

# ══ Run ═══════════════════════════════════════════════════════════════════════
# Nothing below needs editing.

if (!file.exists("index.html") || !file.exists("pipeline/3_Batch_Generation.R"))
  stop("Run this script with the project folder as working directory ",
       "(open Generate-Code-Availability-Protocol.Rproj in RStudio first).")

# `batches`: a list of paper numbers or IDs per coder -> paper IDs per coder
if (!is.list(batches) || !length(batches) || is.null(names(batches)) ||
    any(is.na(names(batches)) | names(batches) == "") || anyDuplicated(names(batches)))
  stop("`batches` must be a list with one entry per coder, each named after the coder, ",
       "e.g. batches <- list(Anouk = 1:20, Marcel = 1:20) (check the settings at the top of GENERATE_BATCH.R)")
batch_ids_per_coder <- lapply(batches, function(x) {
  ids <- if (is.numeric(x)) sprintf("P%03d", x) else as.character(x)
  unique(ids)
})
empty <- names(batch_ids_per_coder)[lengths(batch_ids_per_coder) == 0]
if (length(empty)) stop("No papers listed for: ", paste(empty, collapse = ", "))

if (!is.character(batch_name) || length(batch_name) != 1 || is.na(batch_name) ||
    !grepl("^[A-Za-z0-9_-]*$", batch_name))
  stop("`batch_name` must be one name with only letters, numbers, - and _ (or \"\" for none), ",
       "e.g. batch_name <- \"Phase1\" (check the settings at the top of GENERATE_BATCH.R)")

for (f in c(if (run_pdf_to_xml) pdf_folder, if (run_extraction) c(xml_folder, bib_file),
            if (run_extraction && use_inclusion_file) inclusion_file, instruction_files))
  if (!file.exists(f)) stop("Not found: ", f, " (check the settings at the top of GENERATE_BATCH.R)")

# Runs the R code of a Quarto (.qmd) script, as when running all its chunks
run_qmd <- function(path) {
  r_file <- knitr::purl(path, output = tempfile(fileext = ".R"), quiet = TRUE, documentation = 0)
  source(r_file, local = new.env(parent = globalenv()), echo = FALSE)
}

# The step scripts read their settings from `batch_settings`; it is removed
# again at the end, so running a step script on its own later uses its own
# defaults instead of stale settings from here.
batch_settings <- list(
  pdf_folder = pdf_folder, xml_folder = xml_folder, bib_file = bib_file,
  use_inclusion_file = use_inclusion_file, inclusion_file = inclusion_file,
  grobid_url = grobid_url, data_file = data_file,
  batches_dir = batches_dir, batch_name = batch_name,
  instruction_files = instruction_files
)

tryCatch({
  if (run_pdf_to_xml) {
    message("\n══ Step 1: PDF -> XML ══")
    run_qmd("pipeline/1_pdf_to_XML.qmd")
  }
  if (run_extraction) {
    message("\n══ Step 2: links and keyword extraction ══")
    run_qmd("pipeline/2_link_and_keyword_extraction.qmd")
  }
  if (!file.exists(data_file))
    stop("Data file not found: ", data_file, " (run step 2 by setting run_extraction <- TRUE)")

  for (coder in names(batch_ids_per_coder)) {
    message("\n══ Step 3: batch for ", coder, " ══")
    batch_settings$coder_id <- coder
    batch_settings$batch_ids <- batch_ids_per_coder[[coder]]
    source("pipeline/3_Batch_Generation.R", local = new.env(parent = globalenv()), echo = FALSE)
  }
  message("\nDone: ", length(batch_ids_per_coder), " package(s) in ", normalizePath(batches_dir),
          ". Send each coder the .zip with their name.")
}, finally = rm(batch_settings, envir = globalenv()))
