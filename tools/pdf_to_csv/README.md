# Old Bookkeeper PDF → CSV

> The app can now import PDFs directly (**Backup & restore → Import from a file**).
> This script is kept as a fallback.

Runs with Node.js, no outside packages needed.

```
cd tools/pdf_to_csv
node pdf2csv.js "path/to/Bookkeeper_xxx.pdf" "output.csv"
```

At the end it prints the total income / expense / balance; compare them with the totals
on the last page of the PDF. Checked with a sample PDF (01/07/2026–24/11/2026): 488 rows,
income 131355, expense 142165, balance −10810, an exact match.
The CSV can be imported in the app with "Backup & restore → Import from a file".
