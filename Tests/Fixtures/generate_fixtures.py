#!/usr/bin/env python3
"""Generates realistic Office fixtures used by the visual regression tests.

Requires python-docx, openpyxl, python-pptx and Pillow. Run:
    python3 Tests/Fixtures/generate_fixtures.py
"""
import os

from PIL import Image, ImageDraw

OUT = os.path.dirname(os.path.abspath(__file__))

# --- Embedded image -------------------------------------------------------
img = Image.new("RGB", (320, 140), (31, 58, 95))
draw = ImageDraw.Draw(img)
draw.rectangle([8, 8, 311, 131], outline=(255, 255, 255), width=4)
draw.rectangle([40, 50, 120, 90], fill=(90, 170, 255))
draw.text((140, 60), "QuickCast", fill=(255, 255, 255))
embed = os.path.join(OUT, "embed.png")
img.save(embed)

# --- Rich CV (DOCX) -------------------------------------------------------
from docx import Document
from docx.shared import Pt, Inches, RGBColor
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.oxml.ns import qn
from docx.oxml import OxmlElement

doc = Document()
section = doc.sections[0]
section.left_margin = section.right_margin = Inches(0.7)
section.top_margin = section.bottom_margin = Inches(0.6)

header = section.header.paragraphs[0]
header.text = "John Doe — Curriculum Vitae"
header.alignment = WD_ALIGN_PARAGRAPH.RIGHT
section.footer.paragraphs[0].text = "Confidential CV"

p = doc.add_paragraph()
p.alignment = WD_ALIGN_PARAGRAPH.CENTER
r = p.add_run("JOHN DOE")
r.bold = True
r.font.size = Pt(30)
r.font.color.rgb = RGBColor(0x1F, 0x3A, 0x5F)

p = doc.add_paragraph()
p.alignment = WD_ALIGN_PARAGRAPH.CENTER
r = p.add_run("Senior Software Engineer")
r.italic = True
r.font.size = Pt(14)

# Horizontal rule
rule = doc.add_paragraph()
pPr = rule._p.get_or_add_pPr()
pbdr = OxmlElement("w:pBdr")
bottom = OxmlElement("w:bottom")
bottom.set(qn("w:val"), "single")
bottom.set(qn("w:sz"), "12")
bottom.set(qn("w:space"), "1")
bottom.set(qn("w:color"), "1F3A5F")
pbdr.append(bottom)
pPr.append(pbdr)

# Two-column table with shaded header
table = doc.add_table(rows=2, cols=2)
table.style = "Table Grid"
table.rows[0].cells[0].text = "Skills"
table.rows[0].cells[1].text = "Experience"
for cell in table.rows[0].cells:
    tcPr = cell._tc.get_or_add_tcPr()
    shd = OxmlElement("w:shd")
    shd.set(qn("w:val"), "clear")
    shd.set(qn("w:color"), "auto")
    shd.set(qn("w:fill"), "1F3A5F")
    tcPr.append(shd)
    for para in cell.paragraphs:
        for run in para.runs:
            run.bold = True
            run.font.color.rgb = RGBColor(0xFF, 0xFF, 0xFF)

table.rows[1].cells[0].text = "Swift · SwiftUI · AppKit · Vision · AVFoundation"
table.rows[1].cells[1].text = "2020–Present: Staff Engineer at Example Corp."

doc.add_paragraph("Built a native radial-menu utility", style="List Bullet")
doc.add_paragraph("On-device image, PDF, video and audio processing", style="List Bullet")
doc.add_paragraph("First numbered achievement", style="List Number")
doc.add_paragraph("Second numbered achievement", style="List Number")

# Colored callout
callout = doc.add_table(rows=1, cols=1)
callout.style = "Table Grid"
c = callout.rows[0].cells[0]
c.text = "Note: colored callout with border and fill."
tcPr = c._tc.get_or_add_tcPr()
shd = OxmlElement("w:shd")
shd.set(qn("w:val"), "clear")
shd.set(qn("w:color"), "auto")
shd.set(qn("w:fill"), "E8F1FF")
tcPr.append(shd)

doc.add_picture(embed, width=Inches(3.2))

doc.add_page_break()
p = doc.add_paragraph()
p.alignment = WD_ALIGN_PARAGRAPH.CENTER
p.add_run("References available upon request.").italic = True

doc.save(os.path.join(OUT, "rich_cv.docx"))

# --- Formatted spreadsheet (XLSX) ----------------------------------------
from openpyxl import Workbook
from openpyxl.styles import Font, PatternFill, Border, Side, Alignment

wb = Workbook()
ws = wb.active
ws.title = "Report"
ws["A1"] = "Quarterly Report"
ws["A1"].font = Font(size=18, bold=True, color="FFFFFF")
ws["A1"].fill = PatternFill("solid", fgColor="1F3A5F")
ws.merge_cells("A1:D1")
ws["A3"] = "Product"
ws["B3"] = "Q1"
ws["C3"] = "Q2"
ws["D3"] = "Total"
for col in ["A3", "B3", "C3", "D3"]:
    ws[col].font = Font(bold=True)
for i, (name, q1, q2) in enumerate([("Widgets", 120, 150), ("Gadgets", 80, 95)], start=4):
    ws[f"A{i}"] = name
    ws[f"B{i}"] = q1
    ws[f"C{i}"] = q2
    ws[f"D{i}"] = q1 + q2
thin = Side(style="thin", color="999999")
for row in ws.iter_rows(min_row=3, max_row=5, min_col=1, max_col=4):
    for cell in row:
        cell.border = Border(left=thin, right=thin, top=thin, bottom=thin)
        cell.alignment = Alignment(horizontal="center")
ws["A7"] = "Total"
ws["B7"] = 200
ws["C7"] = 245
ws["D7"] = 445
ws["D7"].font = Font(bold=True)
ws.column_dimensions["A"].width = 20
wb.save(os.path.join(OUT, "rich_sheet.xlsx"))

# --- Presentation (PPTX) --------------------------------------------------
from pptx import Presentation
from pptx.util import Inches as PInches, Pt as PPt
from pptx.dml.color import RGBColor as PRGB
from pptx.enum.shapes import MSO_SHAPE

prs = Presentation()
slide = prs.slides.add_slide(prs.slide_layouts[6])
tb = slide.shapes.add_textbox(PInches(0.6), PInches(0.4), PInches(9), PInches(0.8))
tb.text_frame.text = "QuickCast — Local Tools"
tb.text_frame.paragraphs[0].runs[0].font.size = PPt(32)
tb.text_frame.paragraphs[0].runs[0].font.bold = True
shape = slide.shapes.add_shape(MSO_SHAPE.RECTANGLE, PInches(0.8), PInches(1.6), PInches(4), PInches(1.2))
shape.fill.solid()
shape.fill.fore_color.rgb = PRGB(0x1F, 0x3A, 0x5F)
shape.text = "Layout preserved"
slide.shapes.add_picture(embed, PInches(5.5), PInches(1.4), width=PInches(3.5))

slide2 = prs.slides.add_slide(prs.slide_layouts[6])
tb2 = slide2.shapes.add_textbox(PInches(0.8), PInches(1.0), PInches(8), PInches(1.5))
tb2.text_frame.text = "Second slide content"
prs.save(os.path.join(OUT, "rich_slides.pptx"))

print("Fixtures written to", OUT)

# --- Font showcase DOCX ---------------------------------------------------
from docx import Document
from docx.shared import Pt, Inches, RGBColor
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.enum.section import WD_SECTION
from docx.oxml.ns import qn
from docx.oxml import OxmlElement


def _set_font(run, name):
    run.font.name = name
    rPr = run._element.get_or_add_rPr()
    rFonts = rPr.get_or_add_rFonts()
    for attr in ("w:ascii", "w:hAnsi", "w:eastAsia", "w:cs"):
        rFonts.set(qn(attr), name)


def _set_columns(section, number):
    sectPr = section._sectPr
    cols = sectPr.find(qn("w:cols"))
    if cols is None:
        cols = OxmlElement("w:cols")
        sectPr.append(cols)
    cols.set(qn("w:num"), str(number))
    cols.set(qn("w:space"), "720")


fdoc = Document()
fs = fdoc.sections[0]
fs.top_margin = fs.bottom_margin = Inches(0.6)
fs.left_margin = fs.right_margin = Inches(0.7)

header = fs.header.paragraphs[0]
header.text = ""
hr = header.add_run("Alexey Sharunov — Font Fidelity Showcase")
_set_font(hr, "Aptos Display")
hr.font.size = Pt(9)
header.alignment = WD_ALIGN_PARAGRAPH.RIGHT

footer = fs.footer.paragraphs[0]
footer.text = ""
fr = footer.add_run("Confidential — QuickCast visual fidelity fixture")
_set_font(fr, "Calibri")
fr.font.size = Pt(8)
footer.alignment = WD_ALIGN_PARAGRAPH.CENTER

p = fdoc.add_paragraph()
p.alignment = WD_ALIGN_PARAGRAPH.CENTER
r = p.add_run("FONT FIDELITY SHOWCASE")
_set_font(r, "Aptos Display")
r.bold = True
r.font.size = Pt(26)

p = fdoc.add_paragraph()
p.alignment = WD_ALIGN_PARAGRAPH.CENTER
r = p.add_run("Aptos Display · Aptos · Calibri · Arial · Times New Roman")
_set_font(r, "Aptos")
r.italic = True
r.font.size = Pt(12)

p = fdoc.add_paragraph()
for text, style in [("Regular ", "normal"), ("Bold ", "bold"), ("Italic ", "italic"), ("BoldItalic", "bolditalic")]:
    r = p.add_run(text)
    _set_font(r, "Aptos")
    r.font.size = Pt(11)
    if "bold" in style:
        r.bold = True
    if "italic" in style:
        r.italic = True
p.paragraph_format.space_after = Pt(6)

for font, size in [("Calibri", 11), ("Arial", 11), ("Times New Roman", 12)]:
    p = fdoc.add_paragraph()
    r = p.add_run(f"{font} sample text with bold, italic and bold-italic runs. ")
    _set_font(r, font)
    r.font.size = Pt(size)
    for suffix, bold, italic in [("Bold", True, False), (" / ", False, False), ("Italic", False, True), (" / ", False, False), ("Bold Italic", True, True)]:
        r = p.add_run(suffix)
        _set_font(r, font)
        r.bold = bold or None
        r.italic = italic or None
        r.font.size = Pt(size)
    p.paragraph_format.space_after = Pt(6)

for size in [9, 11, 14, 18]:
    p = fdoc.add_paragraph()
    r = p.add_run(f"Aptos {size} pt — The quick brown fox jumps over the lazy dog. 0123456789")
    _set_font(r, "Aptos")
    r.font.size = Pt(size)
    p.paragraph_format.space_after = Pt(4)

p = fdoc.add_paragraph()
r = p.add_run("Special characters: ü é ñ ç — © ✓ «» 中文 العربية Ω ≈ ±")
_set_font(r, "Times New Roman")
r.font.size = Pt(11)
p.paragraph_format.line_spacing = 1.5
p.paragraph_format.space_after = Pt(12)

sec2 = fdoc.add_section(WD_SECTION.CONTINUOUS)
_set_columns(sec2, 2)
p = fdoc.add_paragraph()
r = p.add_run("Two-Column Section")
_set_font(r, "Aptos Display")
r.bold = True
r.font.size = Pt(14)
for bullet in ["Swift · SwiftUI · AppKit", "Vision · AVFoundation", "Fontconfig · LibreOffice", "PDFKit · ImageIO"]:
    p = fdoc.add_paragraph(bullet, style="List Bullet")
    for run in p.runs:
        _set_font(run, "Aptos")
        run.font.size = Pt(9)

sec3 = fdoc.add_section(WD_SECTION.CONTINUOUS)
_set_columns(sec3, 1)

table = fdoc.add_table(rows=3, cols=3)
table.style = "Table Grid"
cell_data = [
    [("Font", "Aptos", True), ("Weight", "Calibri", True), ("Style", "Times New Roman", True)],
    [("Aptos", "Aptos", False), ("Calibri", "Calibri", False), ("Arial", "Arial", False)],
    [("Times New Roman", "Times New Roman", False), ("Aptos Display", "Aptos Display", False), ("Bold Italic", "Aptos", False)],
]
for row_idx, row in enumerate(cell_data):
    for col_idx, (text, font, bold) in enumerate(row):
        cell = table.rows[row_idx].cells[col_idx]
        cell.text = ""
        p = cell.paragraphs[0]
        r = p.add_run(text)
        _set_font(r, font)
        r.font.size = Pt(10)
        r.bold = bold
        if row_idx == 2 and col_idx == 2:
            r.italic = True
for cell in table.rows[0].cells:
    tcPr = cell._tc.get_or_add_tcPr()
    shd = OxmlElement("w:shd")
    shd.set(qn("w:val"), "clear")
    shd.set(qn("w:color"), "auto")
    shd.set(qn("w:fill"), "1F3A5F")
    tcPr.append(shd)
    for para in cell.paragraphs:
        for run in para.runs:
            run.font.color.rgb = RGBColor(0xFF, 0xFF, 0xFF)

for bullet in ["Consistent line spacing", "Bold and italic combinations", "Special characters and symbols"]:
    p = fdoc.add_paragraph(bullet, style="List Bullet")
    for run in p.runs:
        _set_font(run, "Calibri")
        run.font.size = Pt(11)
for item in ["First numbered item", "Second numbered item"]:
    p = fdoc.add_paragraph(item, style="List Number")
    for run in p.runs:
        _set_font(run, "Arial")
        run.font.size = Pt(11)

fdoc.add_page_break()
p = fdoc.add_paragraph()
p.alignment = WD_ALIGN_PARAGRAPH.CENTER
r = p.add_run("Second page — Times New Roman 12 pt italic")
_set_font(r, "Times New Roman")
r.italic = True
r.font.size = Pt(12)
fdoc.save(os.path.join(OUT, "font_showcase.docx"))
print("Font showcase fixture written")
