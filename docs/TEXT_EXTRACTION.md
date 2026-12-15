# Extract Text — supported formats and limits

QuickCast's **Extract Text** action runs locally. It opens a result window with the
extracted text, source/format/engine metadata, warnings and failures. The text can be
copied to the clipboard or saved from **Save TXT…**, and a `.txt` copy is written next to
the source automatically. Batch extraction reports each failed file individually. Empty
results are treated as errors rather than as a successful silent extraction. Originals are
never modified.

## Format matrix

| Format | Method | What is preserved |
| --- | --- | --- |
| TXT, Markdown, source code, JSON, YAML, TOML, SQL, INI, log | Read as UTF-8 text | Exact text and line breaks |
| HTML | Markup stripping + entity decoding | Paragraphs, table cell separators, headings (`# Heading`) and list items (`- item`) |
| XML | Markup stripping + entity decoding | Text nodes, element order |
| DOCX / DOCM | OOXML parser | Paragraphs, tables, headers, footers, footnotes/endnotes, comments, shapes, multiple passes |
| DOC | LibreOffice headless → DOCX → OOXML parser | Document content; engines must be installed |
| RTF | `textutil`, with LibreOffice fallback | Plain text with paragraph breaks |
| ODT | ODF `content.xml` parser | Paragraphs, headings, tables, lists, notes |
| XLSX / XLSM | OOXML spreadsheet parser | Sheet names, rows and cells |
| XLS | LibreOffice headless → XLSX → OOXML parser | Rows/cells; formatting may be simplified |
| ODS | ODF parser | Sheet names (`Sheet: …`), rows, cells |
| CSV | Read as text | Original delimiters and quoting |
| PPTX / PPTM | OOXML presentation parser | Slides in order and their text, including tables/shapes; notes where present |
| PPT | LibreOffice headless → PPTX → OOXML parser | Slide text in order |
| ODP | ODF presentation parser | Slide text and notes |
| PDF (with text) | PDFKit, page by page | Page order |
| PDF (scanned / mixed) | PDFKit for pages with text, Vision OCR only for pages with no text layer | Reading order; warnings report the OCR'd page count |
| PNG, JPEG, HEIC, TIFF, BMP, GIF, WebP, AVIF and other ImageIO-decodable images | Vision OCR with automatic language detection | Recognized text in reading order |
| EPUB | EPUB container + XHTML parsing | Chapter order; headings/list markers as above |
| MOBI (uncompressed / PalmDOC) | Palmdoc decompression + HTML stripping | Book text |
| Pages (legacy XML package) | Package XML parser | Text from legacy documents |
| Pages (modern `.iwa`) | Local Pages export → DOCX → OOXML | Text; requires Pages and Automation permission |
| Numbers (legacy XML) | Package XML parser | Text from legacy documents |
| Numbers (modern `.iwa`) | Local Numbers export → XLSX → OOXML | Sheet text; requires Numbers and Automation permission |
| Keynote (legacy XML/APXL) | Package XML parser | Text from legacy documents |
| Keynote (modern `.iwa`) | Local Keynote export → PPTX → OOXML | Slide text; requires Keynote and Automation permission |
| ZIP, TAR, GZ, BZ2, XZ, ZST, 7Z, RAR | Unpack and recursively extract supported members | Members' text; requires 7-Zip/unar for 7Z/RAR |
| Audio (MP3, M4A, WAV, …) | whisper.cpp | Transcript; requires whisper.cpp/model |
| Video | whisper.cpp transcript + Vision OCR of sampled frames | Transcript and on-screen text |

### Apple iWork limitations

Modern Pages/Numbers/Keynote documents store their content in compressed `.iwa` streams,
not XML. QuickCast opens a **private temporary copy** and asks the installed Apple app to
export it as OOXML (Word/Excel/PowerPoint), then parses that locally. The original file is
never modified. The first use requires macOS Automation permission for QuickCast to control
the relevant app (System Settings → Privacy & Security → Automation). The app may open
during extraction and the export has a 90-second timeout. If the app is not installed, the
document is a legacy XML package that cannot be parsed, or Automation is denied, the action
fails with a specific explanation rather than claiming success.

### PDF limitations

- Password-protected PDFs are rejected with a request to unlock them first. PDFKit cannot
  read the content while locked.
- OCR runs only on pages without an embedded text layer. A scanned page with a small
  unrelated text layer (for example a page number) is read as text; OCR is not run on it.
- OCR quality depends on scan resolution, language and Vision's language detection.
  Automatic language detection covers Cyrillic and Latin in the test suite, but no
  guarantee is made for every language.
- Text in images embedded inside otherwise digital documents is not OCR'd; only image
  files and PDF pages without text are sent to Vision.

### Other limitations

- Legacy DOC/XLS/PPT extraction requires LibreOffice. 7Z/RAR extraction requires 7-Zip or
  unar. Audio/video transcription requires whisper.cpp; the model is downloaded on first
  use. If an engine is missing, the error names it.
- DRM-protected ebooks are not supported. KF8/AZW3 MOBI variants are not fully supported;
  EPUB/MOBI are the reliably supported ebook formats.
- Charts, SmartArt, equations and embedded objects may expose only their textual labels,
  if any.
- WebP decoding uses ImageIO when available and otherwise decodes one frame through
  FFmpeg before OCR. Without either decoder, extraction reports a decode failure.
- iWork legacy packages were legacy XML formats; their text layout may be flattened.
- Archive recursion is limited to two levels and 250 MB per extracted file.

The unit test matrix covers all listed Office/ODF/legacy formats, PDF text, scanned and
mixed PDFs, encrypted/corrupt inputs, image OCR across PNG/JPEG/TIFF/BMP/GIF/HEIC/WebP,
Cyrillic/Latin OCR, Unicode (Cyrillic, Chinese, Arabic), empty documents and batch errors.
