// Package resume builds one ATS-proof PDF per job. The title, the two-line
// summary, the skill order and the choice and wording of the bullets of
// master_cv.yaml follow the job; a reworded bullet that states more than the
// original is replaced by the original. The PDF is compiled with the typst CLI
// from config/templates/ats_resume.typ (single column, no tables, icons or
// images) and validated with pdftotext: all text must be extractable and the
// file must stay under 2.5 MB.
package resume
