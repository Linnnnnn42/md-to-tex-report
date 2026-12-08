#!/usr/bin/env bash
# Print a word count of the report: each chapter, the body (numbered chapters),
# unnumbered chapters such as the bibliography, and the appendices.
# Needs only pandoc, not LaTeX. On Windows PowerShell, use wordcount.ps1.
#
# Usage: scripts/wordcount.sh [-d DIR] [-o FILE]
#
#   -d, --dir DIR    report directory (default: markdown)
#   -o, --out FILE   also write the table to FILE (Markdown)
#   -h, --help       show this help
#
# What is counted is explained under the table and in report/wordcount.lua.

set -euo pipefail

usage() {
  sed -n '2,/^$/s/^# \{0,1\}//p' "${BASH_SOURCE[0]}"
}

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
report_dir="markdown"
out_file=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    -d|--dir) report_dir="$2"; shift 2 ;;
    -o|--out) out_file="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "error: unknown argument $1 (see --help)" >&2; exit 2 ;;
  esac
done

if ! command -v pandoc >/dev/null 2>&1; then
  echo "error: pandoc not found. Install pandoc 3.x." >&2
  exit 1
fi

# Report directory: relative to the current folder, else to the repository.
if [[ ! -d "$report_dir" && -d "$repo_root/$report_dir" ]]; then
  report_dir="$repo_root/$report_dir"
fi
if [[ ! -d "$report_dir" ]]; then
  echo "error: report directory not found: $report_dir" >&2
  exit 1
fi

writer="$repo_root/report/wordcount.lua"
if command -v cygpath >/dev/null 2>&1; then
  writer="$(cygpath -m "$writer")"
fi
if [[ -n "$out_file" ]]; then
  mkdir -p "$(dirname "$out_file")"
  out_file="$(cd "$(dirname "$out_file")" && pwd)/$(basename "$out_file")"
fi

cd "$report_dir"
shopt -s nullglob
files=([0-9]*.md)
shopt -u nullglob
if [[ ${#files[@]} -eq 0 ]]; then
  echo "error: no numbered Markdown files in $report_dir" >&2
  exit 1
fi
mapfile -t files < <(printf '%s\n' "${files[@]}" | LC_ALL=C sort)

if [[ -n "$out_file" ]]; then
  pandoc -f markdown "${files[@]}" -t "$writer" -o "$out_file"
  cat "$out_file"
else
  pandoc -f markdown "${files[@]}" -t "$writer"
fi
