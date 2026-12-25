#!/bin/bash
# Two-direction test for check_create_word_doc.py, built on its own scratch
# fixture (practice: fixture-owns-its-state) rather than assuming a
# particular repo has or lacks the script:
#   1. no tools/create_word_doc.py at all -- require SKIPPED (exit 2), not
#      a pass and not a violation;
#   2. a truncated stand-in (too small, no practice citation) -- require
#      the check to fire and name the specific findings;
#   3. the real script run end to end on a small manuscript -- require a
#      .docx. The script installs python-docx itself when it is missing, so
#      this step never skips for want of the package: a skip would hide the
#      very gap (a shipped script whose package nothing installed) that the
#      self-install exists to close.
set -euo pipefail
cd "$(dirname "$0")/../../.."
SET_ROOT="$(pwd)"
SCRATCH="$(mktemp -d)"
trap 'rm -rf "$SCRATCH"' EXIT

export PRECEDENT_CHECK_ROOT="$SCRATCH"

set +e
OUT="$(python3 "$SET_ROOT/tools/checks/check_create_word_doc.py")"
CODE=$?
set -e
if [[ $CODE -ne 2 ]] || [[ "$OUT" != SKIPPED:* ]]; then
  echo "FAIL: expected SKIPPED (exit 2) when the script isn't vendored, got exit $CODE: $OUT" >&2
  exit 1
fi
echo "ok: SKIPPED when tools/create_word_doc.py isn't vendored here"

mkdir -p "$SCRATCH/tools"
printf '# not a real script\n' > "$SCRATCH/tools/create_word_doc.py"

OUT="$(python3 "$SET_ROOT/tools/checks/check_create_word_doc.py" || true)"
if ! grep -q "looks truncated" <<<"$OUT"; then
  echo "FAIL: check_create_word_doc.py did not flag the undersized stand-in" >&2
  echo "$OUT" >&2
  exit 1
fi
if ! grep -q "does not cite this practice" <<<"$OUT"; then
  echo "FAIL: check_create_word_doc.py did not flag the missing practice citation" >&2
  echo "$OUT" >&2
  exit 1
fi
echo "ok: fires on an undersized, uncited stand-in script"

cp "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/tools/create_word_doc.py"
if ! python3 "$SET_ROOT/tools/checks/check_create_word_doc.py" > /dev/null; then
  echo "FAIL: check_create_word_doc.py is not clean on this set's own real script" >&2
  python3 "$SET_ROOT/tools/checks/check_create_word_doc.py" >&2 || true
  exit 1
fi
echo "ok: clean on this set's own real, current tools/create_word_doc.py"

mkdir -p "$SCRATCH/book-sample"
printf '# Sample\n\n## Part I\n### One\nSome **bold** text.\n\n- a\n- b\n' \
  > "$SCRATCH/book-sample/MANUSCRIPT.md"
if ! python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/book-sample/MANUSCRIPT.md" \
    --out "$SCRATCH/out/Sample.docx" --date 2026-01-01 > /dev/null \
    || [[ ! -s "$SCRATCH/out/Sample.docx" ]]; then
  echo "FAIL: tools/create_word_doc.py did not write a .docx from a small manuscript" >&2
  exit 1
fi
echo "ok: tools/create_word_doc.py writes a .docx end to end (installing python-docx if missing)"

# A "> " block is a block quotation: Word's Quote style, indented, and no
# ">" left anywhere in the text (Morgan, 2026-10-04: the markers were
# printing as literal text in the Joseph manuscript's Word file).
printf '# Sample\n\n## Part I\nBody.\n\n> One *verse*.\n>\n> Two.\n\nAfter.\n' \
  > "$SCRATCH/book-sample/MANUSCRIPT.md"
python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/book-sample/MANUSCRIPT.md" \
  --out "$SCRATCH/out/Quote.docx" --date 2026-01-01 > /dev/null
if ! OUT="$(python3 - "$SCRATCH/out/Quote.docx" <<'PY'
import sys
from docx import Document
d = Document(sys.argv[1])
quotes = [p for p in d.paragraphs if p.style.name == "Quote"]
assert [p.text for p in quotes] == ["One verse.", "Two."], [p.text for p in quotes]
assert not any(">" in p.text for p in d.paragraphs), "a > marker reached the text"
style = d.styles["Quote"]
assert style.paragraph_format.left_indent and style.paragraph_format.right_indent
assert style.font.italic is False
PY
)"; then
  echo "FAIL: a > block did not become an indented Quote-style block quotation" >&2
  exit 1
fi
echo "ok: a > block becomes an indented, upright Quote-style block quotation"

# 4. --contents: Word's own table of contents on a page of its own before the
#    first Heading 1 -- a "Contents" paragraph in "TOC Heading", a TOC field
#    whose cached result lists the Heading 1, 2 and 3 texts as links to
#    bookmarks on the headings -- Heading 3 in "TOC 3", indented a step past
#    "TOC 2" (Morgan, 2026-11-20: "including sub-sections") -- and the page
#    break in a paragraph of its own after the field. --contents-levels N
#    lists N levels instead. Never w:updateFields: that setting makes Word ask
#    "Do you want to update the fields in this document?" on opening
#    (Morgan, 2026-10-05). And the default build carries none of it.
printf '# Sample\n\nA preface.\n\n## Part I\n### One\nText.\n\n#### Sub\nMore.\n\n##### Deep\nDeeper.\n\n## Part II\n### Two\nMore.\n' \
  > "$SCRATCH/book-sample/MANUSCRIPT.md"
python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/book-sample/MANUSCRIPT.md" \
  --out "$SCRATCH/out/Contents.docx" --date 2026-01-01 --contents > /dev/null
python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/book-sample/MANUSCRIPT.md" \
  --out "$SCRATCH/out/Contents2.docx" --date 2026-01-01 --contents --contents-levels 2 > /dev/null
python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/book-sample/MANUSCRIPT.md" \
  --out "$SCRATCH/out/Contents4.docx" --date 2026-01-01 --contents --contents-levels 4 > /dev/null
python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/book-sample/MANUSCRIPT.md" \
  --out "$SCRATCH/out/Plain.docx" --date 2026-01-01 > /dev/null
if ! OUT="$(python3 - "$SCRATCH/out/Contents.docx" "$SCRATCH/out/Plain.docx" \
    "$SCRATCH/out/Contents2.docx" "$SCRATCH/out/Contents4.docx" <<'PY' 2>&1
import re, sys, zipfile
import docx

def body(path):
    return [(p.style.name, p.text, p._p.xml) for p in docx.Document(path).paragraphs]

paras = body(sys.argv[1])
names = [(s, t) for s, t, _ in paras]
first_h1 = next(i for i, (s, _t) in enumerate(names) if s == "Heading 1")
head = names.index(("TOC Heading", "Contents"))
assert head < first_h1, "Contents is not before the first Heading 1"
def contents(paras):
    names = [(s, t) for s, t, _ in paras]
    first_h1 = next(i for i, (s, _t) in enumerate(names) if s == "Heading 1")
    head = names.index(("TOC Heading", "Contents"))
    return [(s, t) for s, t, _x in paras[head + 1:first_h1 - 1]], paras[head + 1][2]

entries = [t for _s, t, _x in paras[head + 1:first_h1 - 1]]
assert entries == ["Part I", "One", "Sub", "Part II", "Two"], f"cached entries: {entries}"
# Word's own contents styles: id "TOC1", internal name "toc 1".
assert [s.lower() for s, _t, _x in paras[head + 1:first_h1 - 1]] == \
    ["toc 1", "toc 2", "toc 3", "toc 1", "toc 2"], "entries not in TOC 1/2/3"
assert 'w:fldCharType="begin"' in paras[head + 1][2], "field does not open in the first entry"
assert 'TOC \\o "1-3" \\h \\z \\u' in paras[head + 1][2], "TOC instruction missing"
styles = docx.Document(sys.argv[1]).styles
by_id = {st.style_id: st for st in styles}
indents = [by_id[f"TOC{n}"].paragraph_format.left_indent or 0 for n in (1, 2, 3)]
assert indents[0] < indents[1] < indents[2], f"each level is not indented further: {indents}"
two, instr2 = contents(body(sys.argv[3]))
assert [t for _s, t in two] == ["Part I", "One", "Part II", "Two"], f"--contents-levels 2: {two}"
assert 'TOC \\o "1-2"' in instr2, "--contents-levels 2: TOC instruction"
four, instr4 = contents(body(sys.argv[4]))
assert ("deep", "toc 4") in [(t.lower(), s.lower()) for s, t in four] and 'TOC \\o "1-4"' in instr4, f"--contents-levels 4: {four}"
assert 'w:fldCharType="end"' in paras[first_h1 - 2][2], "field does not close in the last entry"
brk = paras[first_h1 - 1]
assert brk[1] == "" and 'w:type="page"' in brk[2] and "fldChar" not in brk[2], \
    "the page break is not a paragraph of its own after the field"
for path in sys.argv[1:]:
    assert "updateFields" not in zipfile.ZipFile(path).read("word/settings.xml").decode(), \
        f"{path} asks Word to update its fields on opening"
xml = "".join(x for _s, _t, x in paras)
anchors = re.findall(r'w:hyperlink [^>]*w:anchor="([^"]+)"', xml)
marks = re.findall(r'w:bookmarkStart [^>]*w:name="([^"]+)"', xml)
assert len(anchors) == 5 and sorted(anchors) == sorted(marks), (anchors, marks)
plain = body(sys.argv[2])
assert not any(s == "TOC Heading" for s, _t, _x in plain), "the default build has a contents page"
PY
)"; then
  echo "FAIL: --contents did not build Word's contents page as specified: $OUT" >&2
  exit 1
fi
echo "ok: --contents puts Word's own TOC, three levels deep and indented, linked to the headings, on its own page; no update-fields prompt"

# 4b. With --contents, a contents list written by hand -- a "Contents"
#     heading over nothing but in-page links, and the "---" after it -- is
#     dropped, so the reader gets one contents list, not two, and Word's
#     never lists "Contents" itself (the AM guide, 2026-11-11). Without
#     --contents it stays: then it is the only contents list there is.
printf '# Sample\n\nA preface.\n\n## Contents\n\n- [Part I](#part-i)\n  - [One](#one)\n\n---\n\n## Part I\n### One\nText.\n' \
  > "$SCRATCH/book-sample/HANDMADE.md"
python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/book-sample/HANDMADE.md" \
  --out "$SCRATCH/out/Handmade.docx" --date 2026-01-01 --contents > /dev/null
python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/book-sample/HANDMADE.md" \
  --out "$SCRATCH/out/HandmadePlain.docx" --date 2026-01-01 > /dev/null
if ! OUT="$(python3 - "$SCRATCH/out/Handmade.docx" "$SCRATCH/out/HandmadePlain.docx" <<'PY' 2>&1
import sys
import docx
paras = [(p.style.name, p.text) for p in docx.Document(sys.argv[1]).paragraphs]
assert [t for _s, t in paras].count("Contents") == 1, f"two contents lists: {paras}"
assert ("TOC Heading", "Contents") in paras, "Word's own contents page is missing"
assert not any(s.startswith("Heading") and t == "Contents" for s, t in paras), \
    "the hand-made Contents heading survived"
plain = [(p.style.name, p.text) for p in docx.Document(sys.argv[2]).paragraphs]
assert any(s.startswith("Heading") and t == "Contents" for s, t in plain), \
    "without --contents the hand-made list was dropped"
PY
)"; then
  echo "FAIL: --contents kept a hand-made contents list beside Word's own: $OUT" >&2
  exit 1
fi
echo "ok: --contents drops a hand-made contents list; without it, the list stays"

# 4c. --page-numbers gives each contents entry the page its heading starts
#     on, read off a LibreOffice render, behind the TOC style's dotted tab,
#     in a PAGEREF field Word can update (Morgan, 2026-11-20: "add the page
#     numbers (and keep it updated)"). "One" is also a line of text on page
#     5; the entry must still say 3. Still no update-fields prompt.
if command -v soffice > /dev/null && command -v pdftotext > /dev/null; then
  printf '# Sample\n\nA preface.\n\n## Part I\n### One\nText that says One in a sentence.\n\n### Two\nMore.\n\n## Part II\n### Three\nOne\n' \
    > "$SCRATCH/book-sample/NUMBERED.md"
  python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/book-sample/NUMBERED.md" \
    --out "$SCRATCH/out/Numbered.docx" --date 2026-01-01 --contents --page-numbers > /dev/null
  if ! OUT="$(python3 - "$SCRATCH/out/Numbered.docx" <<'PY' 2>&1
import re, sys, zipfile
import docx
d = docx.Document(sys.argv[1])
rows = [(p.text, p._p.xml) for p in d.paragraphs if p.style.style_id[:3] == "TOC"
        and p.style.style_id != "TOCHeading"]
got = [t for t, _x in rows]
assert got == ["Part I\t3", "One\t3", "Two\t4", "Part II\t5", "Three\t5"], got
for _t, x in rows:
    assert re.search(r"PAGEREF _Toc\d+ \\h", x), "no PAGEREF field in an entry"
assert "updateFields" not in zipfile.ZipFile(sys.argv[1]).read("word/settings.xml").decode()
PY
)"; then
    echo "FAIL: --page-numbers did not number the contents entries right: $OUT" >&2
    exit 1
  fi
  echo "ok: --page-numbers numbers each contents entry with its heading's page"
else
  echo "skip: --page-numbers test (no LibreOffice or pdftotext here)"
fi

# 5. A heading straight after the title shares the title's page (Morgan,
#    2026-10-05: a blurbs file's cover held only the logo and the title);
#    later headings still break. --no-section-breaks drops every break.
#    Links print as their text, a "- " item may wrap onto an indented line,
#    a trailing "\" hard break leaves no backslash, and an HTML comment is
#    never text.
printf '<!-- header -->\n# Sample\n\n## First\nSee [the notes](OTHER.md).\\\nNext line.\n\n- one item that\n  wraps\n- two\n\n## Second\nMore.\n' \
  > "$SCRATCH/book-sample/MANUSCRIPT.md"
python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/book-sample/MANUSCRIPT.md" \
  --out "$SCRATCH/out/Flow.docx" --date 2026-01-01 > /dev/null
python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/book-sample/MANUSCRIPT.md" \
  --out "$SCRATCH/out/NoBreaks.docx" --date 2026-01-01 --no-section-breaks --breaks-off-because "test: flowing sections" > /dev/null
if ! OUT="$(python3 - "$SCRATCH/out/Flow.docx" "$SCRATCH/out/NoBreaks.docx" <<'PY' 2>&1
import sys
import docx

def breaks(path):
    return [p.text for p in docx.Document(path).paragraphs if 'w:type="page"' in p._p.xml]

d = docx.Document(sys.argv[1])
texts = [p.text for p in d.paragraphs]
assert not any("<!--" in t for t in texts), "an HTML comment reached the text"
assert texts[0] == "Sample", texts
assert breaks(sys.argv[1]) == ["two"], f"page breaks after: {breaks(sys.argv[1])}"
assert "See the notes.\nNext line." in texts, texts
bullets = [p.text for p in d.paragraphs if p.style.name == "List Bullet"]
assert bullets == ["one item that wraps", "two"], bullets
# A bullet sits a quarter inch in, its text a quarter inch past it (Morgan,
# 2026-10-05: the stock List Bullet put the bullets flush with the margin;
# 2026-10-13: half an inch was "far too much"),
# in the style and in the numbering level Word draws the bullet from.
pf = d.styles["List Bullet"].paragraph_format
assert (round(pf.left_indent.inches, 2), round(pf.first_line_indent.inches, 2)) == (0.5, -0.25), \
    (pf.left_indent, pf.first_line_indent)
num_xml = d.part.numbering_part.element.xml
assert 'w:left="720" w:hanging="360"' in num_xml, "the bullet's numbering level is still at the margin"
assert breaks(sys.argv[2]) == [], f"--no-section-breaks still broke after: {breaks(sys.argv[2])}"
PY
)"; then
  echo "FAIL: title page, links, wrapped bullets or --no-section-breaks: $OUT" >&2
  exit 1
fi
echo "ok: a heading after the title shares its page; links, wrapped and indented bullets, comments, --no-section-breaks"

# 5b. --no-section-breaks without the person's words is refused, and
#     builds nothing (Morgan, 2026-11-12: a session turned a guide's breaks
#     off on its own judgment).
python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/book-sample/MANUSCRIPT.md" \
  --out "$SCRATCH/out/Refused.docx" --date 2026-01-01 --no-section-breaks \
  > /dev/null 2>"$SCRATCH/refused.err" || true
if [ -f "$SCRATCH/out/Refused.docx" ] || ! grep -q -- "--breaks-off-because" "$SCRATCH/refused.err"; then
  echo "FAIL: --no-section-breaks without --breaks-off-because was not refused: $(cat "$SCRATCH/refused.err")" >&2
  exit 1
fi
echo "ok: --no-section-breaks is refused without the person's words"

# 6. --header-image: the image in the header of every page but the first,
#    whose own header stays empty and whose footer still carries Page X of Y.
python3 - "$SCRATCH/logo.png" <<'PY'
import struct, sys, zlib
def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
# a 2x2 PNG in the logo purple, written by hand so the test needs no image library
png = (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 2, 2, 8, 2, 0, 0, 0))
       + chunk(b"IDAT", zlib.compress((b"\x00" + b"\x40\x24\x54" * 2) * 2))
       + chunk(b"IEND", b""))
open(sys.argv[1], "wb").write(png)
PY
python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/book-sample/MANUSCRIPT.md" \
  --out "$SCRATCH/out/Header.docx" --date 2026-01-01 --header-image "$SCRATCH/logo.png" > /dev/null
if ! OUT="$(python3 - "$SCRATCH/out/Header.docx" "$SCRATCH/out/Flow.docx" <<'PY' 2>&1
import sys
import docx

s = docx.Document(sys.argv[1]).sections[0]
assert s.different_first_page_header_footer, "first page is not different"
assert "graphicData" in s.header._element.xml, "no image in the running header"
assert "graphicData" not in s.first_page_header._element.xml, "the first page's header has the image"
first_footer = s.first_page_footer._element.xml
assert "PAGE" in first_footer and "NUMPAGES" in first_footer, "page one lost its Page X of Y"
plain = docx.Document(sys.argv[2]).sections[0]
assert not plain.different_first_page_header_footer, "the default build changed the first page"
assert "graphicData" not in plain.header._element.xml, "the default build has a header image"
PY
)"; then
  echo "FAIL: --header-image did not put the image on every page but the first: $OUT" >&2
  exit 1
fi
echo "ok: --header-image on every page but the first; page one keeps its footer"

# 7. --soft-wraps: a paragraph's lines join with a space; a trailing "\"
#    still breaks. Without it, every source line is a line break (verse).
printf '# Sample\n\nOne wrapped\nparagraph.\n\nKept\\\nbreak.\n' > "$SCRATCH/book-sample/MANUSCRIPT.md"
python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/book-sample/MANUSCRIPT.md" \
  --out "$SCRATCH/out/Soft.docx" --date 2026-01-01 --soft-wraps > /dev/null
python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/book-sample/MANUSCRIPT.md" \
  --out "$SCRATCH/out/Hard.docx" --date 2026-01-01 > /dev/null
if ! OUT="$(python3 - "$SCRATCH/out/Soft.docx" "$SCRATCH/out/Hard.docx" <<'PY' 2>&1
import sys
import docx
soft = [p.text for p in docx.Document(sys.argv[1]).paragraphs]
hard = [p.text for p in docx.Document(sys.argv[2]).paragraphs]
assert soft[1:] == ["One wrapped paragraph.", "Kept\nbreak."], soft
assert hard[1:] == ["One wrapped\nparagraph.", "Kept\nbreak."], hard
PY
)"; then
  echo "FAIL: --soft-wraps did not join wrapped lines, or the default did: $OUT" >&2
  exit 1
fi
echo "ok: --soft-wraps joins a wrapped paragraph; a backslash still breaks; the default keeps every line"

# 8. The check fails on any script under tools/ that writes Word's
#    updateFields setting, the shared script or a hand-built one-off.
mkdir -p "$SCRATCH/tools"
cp "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/tools/create_word_doc.py"
printf 'el = OxmlElement("w:updateFields")\n' > "$SCRATCH/tools/one_off_docx.py"
OUT="$(python3 "$SET_ROOT/tools/checks/check_create_word_doc.py" || true)"
if ! grep -q "one_off_docx.py writes Word's updateFields" <<<"$OUT"; then
  echo "FAIL: the check did not flag a script that writes updateFields: $OUT" >&2
  exit 1
fi
rm "$SCRATCH/tools/one_off_docx.py"
echo "ok: the check fails on a script that makes a document ask to update its fields"

# 9. Emphasis nests and spans lines the way Markdown reads it, and no
#    asterisk that marks emphasis ever reaches the text (Morgan, 2026-10-05:
#    "**... a *deeply realistic* view ...**" printed as italic text wrapped
#    in literal asterisks). Italic inside bold, bold inside italic, ***both***,
#    an italic phrase wrapped over two lines, in a bullet and a quotation;
#    an escaped \* and a lone "5 * 3" stay plain characters; a stray
#    asterisk is reported on stderr, never passed silently.
cat > "$SCRATCH/book-sample/MANUSCRIPT.md" <<'MD'
# Sample

**Bold with a *nested italic* inside.**

*Italic with **nested bold** inside.* And ***both*** at once.

A title *wrapped over
two lines*, then more.

- **Item with *italic* in bold**

> **Quoted *nested* emphasis.**

Escaped \*stars\* and 5 * 3 stay.
MD
python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/book-sample/MANUSCRIPT.md" \
  --out "$SCRATCH/out/Nested.docx" --date 2026-01-01 --soft-wraps > /dev/null 2>"$SCRATCH/nested.err"
if ! OUT="$(python3 - "$SCRATCH/out/Nested.docx" <<'PY' 2>&1
import sys
import docx
paras = docx.Document(sys.argv[1]).paragraphs[1:]
def runs(p):
    return [(r.text, bool(r.bold), bool(r.italic)) for r in p.runs if r.text]
assert runs(paras[0]) == [("Bold with a ", True, False), ("nested italic", True, True),
                          (" inside.", True, False)], runs(paras[0])
assert runs(paras[1]) == [("Italic with ", False, True), ("nested bold", True, True),
                          (" inside.", False, True), (" And ", False, False),
                          ("both", True, True), (" at once.", False, False)], runs(paras[1])
assert runs(paras[2]) == [("A title ", False, False), ("wrapped over two lines", False, True),
                          (", then more.", False, False)], runs(paras[2])
assert runs(paras[3]) == [("Item with ", True, False), ("italic", True, True),
                          (" in bold", True, False)], runs(paras[3])
assert runs(paras[4]) == [("Quoted ", True, False), ("nested", True, True),
                          (" emphasis.", True, False)], runs(paras[4])
assert paras[5].text == "Escaped *stars* and 5 * 3 stay.", paras[5].text
assert not any("*" in p.text for p in paras[:5]), "an emphasis asterisk reached the text"
PY
)"; then
  echo "FAIL: nested or wrapped emphasis did not render as Markdown reads it: $OUT" >&2
  exit 1
fi
printf '# Sample\n\nA *stray asterisk.\n' > "$SCRATCH/book-sample/MANUSCRIPT.md"
python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/book-sample/MANUSCRIPT.md" \
  --out "$SCRATCH/out/Stray.docx" --date 2026-01-01 > /dev/null 2>"$SCRATCH/stray.err"
if ! grep -q "asterisk" "$SCRATCH/stray.err" || ! grep -q "stray asterisk" "$SCRATCH/stray.err"; then
  echo "FAIL: a stray asterisk was not reported on stderr: $(cat "$SCRATCH/stray.err")" >&2
  exit 1
fi
if grep -q "asterisk" "$SCRATCH/nested.err"; then
  echo "FAIL: escaped or spaced asterisks were reported as stray: $(cat "$SCRATCH/nested.err")" >&2
  exit 1
fi
echo "ok: emphasis nests and spans wrapped lines; no emphasis asterisk reaches the text; a stray one is reported"

# 10. When marks cross, the outer one wins (Morgan, 2026-10-05: "it should
#     always take the form of the OUTER one"), and the inner marks' asterisks
#     never reach the text; a stray asterisk is left out and reported.
if ! OUT="$(cd "$SET_ROOT/tools" && python3 - <<'PY' 2>&1
import create_word_doc as c
cases = {
    "**a *b** c*": [("a b", True, False), (" c", False, False)],
    "*a **b* c**": [("a b", False, True), (" c", False, False)],
    "**bold *never closed**": [("bold never closed", True, False)],
    "A *stray asterisk.": [("A stray asterisk.", False, False)],
    "5 * 3 stays": [("5 * 3 stays", False, False)],
}
for text, want in cases.items():
    c.STRAY_ASTERISKS.clear()
    got = c.parse_inline(text)
    assert got == want, (text, got)
    assert bool(c.STRAY_ASTERISKS) == (text != "5 * 3 stays"), (text, c.STRAY_ASTERISKS)
PY
)"; then
  echo "FAIL: crossed emphasis did not take the outer form, or a stray asterisk reached the text: $OUT" >&2
  exit 1
fi
echo "ok: crossed emphasis takes the outer form; a stray asterisk is left out and reported"

# 11. A document that is no manuscript (Morgan, 2026-10-13, a proposal):
#     backslash escapes print as the character, a web link stays a real
#     hyperlink, "####" is a Heading 3, the footer names the document, and
#     --header-on-first-page puts the logo on page one too.
mkdir -p "$SCRATCH/notes"
printf '# Proposal\n\n#### People\n\nCash is \\$15k, item \\[A\\]. See [the original](https://example.com/doc) and [a file](MAP.md).\n' \
  > "$SCRATCH/notes/proposal.md"
# The fixture writes its own image: Pillow is not always installed and this
# set holds no PNG, so the old fallback copied nothing (2026-10-15).
python3 - "$SCRATCH/logo.png" <<'PY'
import base64, sys
open(sys.argv[1], "wb").write(base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="))
PY
python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/notes/proposal.md" \
  --out "$SCRATCH/out/Proposal.docx" --short-name Proposal --date 2026-01-01 \
  --footer-label "CONFIDENTIAL - PROPOSAL" --header-image "$SCRATCH/logo.png" \
  --header-on-first-page --no-section-breaks --breaks-off-because "test: flowing sections" > /dev/null
if ! OUT="$(python3 - "$SCRATCH/out/Proposal.docx" <<'PY' 2>&1
import sys, re, zipfile, docx
path = sys.argv[1]
d = docx.Document(path)
xml = zipfile.ZipFile(path).read("word/document.xml").decode()
text = "".join(re.findall(r"<w:t[^>]*>([^<]*)</w:t>", xml))
assert "$15k" in text and "[A]" in text and "\\" not in text, text
assert "#" not in text, text
assert [p.text for p in d.paragraphs if p.style.name == "Heading 3"] == ["People"]
links = [r.target_ref for r in d.part.rels.values() if r.reltype.endswith("/hyperlink")]
assert links == ["https://example.com/doc"], links
assert xml.count("<w:hyperlink") == 1 and "a file" in text and "MAP.md" not in text
s = d.sections[0]
assert [p.text for p in s.footer.paragraphs][1] == "CONFIDENTIAL - PROPOSAL - 2026-01-01"
assert not s.different_first_page_header_footer
assert s.header._element.xpath(".//pic:pic")
PY
)"; then
  echo "FAIL: a non-manuscript export lost an escape, a web link, a Heading 3, its footer label or its first-page logo: $OUT" >&2
  exit 1
fi
echo "ok: escapes print as the character, web links stay links, #### is Heading 3, the footer names the document, the logo can head page one"

# 12. Lists a quarter inch in, real numbered lists that restart, curly quotes
#     and dashes (Morgan, 2026-10-13): "--" is always an em dash, and a
#     hyphen between two numbers in a range an en dash; a date keeps its own.
printf '# T\n\nLead-in:\n\n- a "bullet" -- it'"'"'s here, word--word, 1990-2000 on 2026-10-13\n\n1. one\n2. two\n\nText --- between.\n\n3. three\n4. four\n' \
  > "$SCRATCH/notes/lists.md"
python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/notes/lists.md" \
  --out "$SCRATCH/out/Lists.docx" --short-name T --date 2026-01-01 --no-section-breaks --breaks-off-because "test: flowing sections" > /dev/null
if ! OUT="$(python3 - "$SCRATCH/out/Lists.docx" <<'PY' 2>&1
import sys, re, zipfile, docx
from docx.shared import Inches, Pt
path = sys.argv[1]
d = docx.Document(path)
xml = zipfile.ZipFile(path).read("word/document.xml").decode()
text = "".join(re.findall(r"<w:t[^>]*>([^<]*)</w:t>", xml))
assert '"' not in text and "'" not in text and "--" not in text, text
assert "“bullet” — it’s here, word—word, 1990–2000 on 2026-10-13" in text, text
assert "Text — between." in text, text
for name in ("List Bullet", "List Number"):
    pf = d.styles[name].paragraph_format
    assert abs(pf.left_indent - Inches(0.5)) < 100 and abs(pf.first_line_indent + Inches(0.25)) < 100, name
# A list adds no space of its own: none before it, items close together,
# so the gap above a list is whatever its lead-in line leaves (2026-10-13).
for name in ("List Bullet", "List Number"):
    st = d.styles[name]
    assert st.paragraph_format.space_before == 0, (name, st.paragraph_format.space_before)
    assert st.element.pPr.find(docx.oxml.ns.qn("w:contextualSpacing")) is not None, name
    assert st.paragraph_format.space_after is None, (name, st.paragraph_format.space_after)
# A list is set off by half the normal gap above and below (2026-10-14).
paras = d.paragraphs
for i, p in enumerate(paras[1:], 1):
    if p.style.name.startswith("List") and paras[i - 1].style.name == "Normal":
        assert paras[i - 1].paragraph_format.space_after == Pt(5), (paras[i - 1].text, paras[i - 1].paragraph_format.space_after)
        assert paras[i - 1].paragraph_format.keep_with_next, paras[i - 1].text
    if p.style.name == "Normal" and paras[i - 1].style.name.startswith("List"):
        assert paras[i - 1].paragraph_format.space_after == Pt(5), (paras[i - 1].text, paras[i - 1].paragraph_format.space_after)
nums = [p for p in d.paragraphs if p.style.name == "List Number"]
assert [p.text for p in nums] == ["one", "two", "three", "four"], [p.text for p in nums]
ids = [p._p.pPr.numPr.numId.val for p in nums]
assert ids[0] == ids[1] and ids[2] == ids[3] and ids[0] != ids[2], ids
nums_xml = re.findall(r'<w:num w:numId="(\d+)">(.*?)</w:num>',
                      zipfile.ZipFile(path).read("word/numbering.xml").decode(), re.S)
starts = {n: re.findall(r'<w:startOverride w:val="(\d+)"/>', body) for n, body in nums_xml}
assert starts[str(ids[0])] == ["1"] and starts[str(ids[2])] == ["3"], starts
PY
)"; then
  echo "FAIL: lists, numbering or typography wrong: $OUT" >&2
  exit 1
fi
echo "ok: lists sit a quarter inch in, numbered lists are real and restart, quotes curl and dashes become dashes"

# 13. Code is never typography (Morgan, 2026-10-13: "double dashes and
#     dashes have particular meanings in code"): a code span keeps its
#     characters, without backticks, in a fixed-width face; a fenced block
#     is set line for line as typed. The prose around them still converts.
printf '# T\n\nRun `git push --force` -- "carefully", 1990-2000.\n\n```\n$ cmd --flag "x" -- it'"'"'s\n\n  1990-2000 --- end\n```\n\nAfter -- the code.\n' \
  > "$SCRATCH/notes/code.md"
python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/notes/code.md" \
  --out "$SCRATCH/out/Code.docx" --short-name T --date 2026-01-01 --no-section-breaks --breaks-off-because "test: flowing sections" > /dev/null
if ! OUT="$(python3 - "$SCRATCH/out/Code.docx" <<'PY' 2>&1
import sys, docx
d = docx.Document(sys.argv[1])
paras = [p for p in d.paragraphs if p.text]
span = paras[1]
assert span.text == "Run git push --force — “carefully”, 1990–2000.", span.text
code_runs = [r for r in span.runs if r.text == "git push --force"]
assert code_runs and code_runs[0].font.name == "Courier New", [(r.text, r.font.name) for r in span.runs]
block = paras[2]
assert block.text == "$ cmd --flag \"x\" -- it's\n\n  1990-2000 --- end", repr(block.text)
assert all(r.font.name == "Courier New" for r in block.runs if r.text), "a code line left the code face"
assert paras[3].text == "After — the code.", paras[3].text
PY
)"; then
  echo "FAIL: code was converted or not set as code: $OUT" >&2
  exit 1
fi
echo "ok: a code span and a fenced block stay exactly as typed, in a fixed-width face; the prose around them converts"

# 14. The short name is needed only by the default footer line (a consuming
#     repository, 2026-10-15): a document outside book-*/ builds without
#     --short-name when --footer-label or --no-footer makes it unused, and
#     is still refused when the default line would need it.
mkdir -p "$SCRATCH/proposal"
printf '# Proposal\n\n## Why\nBody.\n' > "$SCRATCH/proposal/proposal.md"
if ! python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/proposal/proposal.md" \
    --out "$SCRATCH/out/Label.docx" --date 2026-01-01 \
    --footer-label "CONFIDENTIAL - PROPOSAL" > /dev/null; then
  echo "FAIL: --footer-label outside book-*/ still demanded --short-name" >&2
  exit 1
fi
if ! python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/proposal/proposal.md" \
    --out "$SCRATCH/out/NoFooter.docx" --no-footer > /dev/null; then
  echo "FAIL: --no-footer outside book-*/ still demanded --short-name" >&2
  exit 1
fi
if python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/proposal/proposal.md" \
    --out "$SCRATCH/out/Default.docx" > /dev/null 2>&1; then
  echo "FAIL: the default footer outside book-*/ built without a short name" >&2
  exit 1
fi
echo "ok: --short-name is required only when the default footer line uses it"

# 15. A document records how it was built, and --rebuild FILE.docx builds
#     again with exactly those options (a consuming repository, 2026-10-15:
#     a proposal's flags had to be reverse-engineered from the old .docx).
#     Paths are recorded relative to the manuscript's repository, so the
#     rebuild works from another directory; an option given beside
#     --rebuild wins over the recorded one.
mkdir -p "$SCRATCH/repo/.git" "$SCRATCH/repo/prop/output" "$SCRATCH/repo/assets"
printf '# Proposal\n\n## One\nBody.\n\n## Two\nMore.\n' > "$SCRATCH/repo/prop/p.md"
cp "$SCRATCH/logo.png" "$SCRATCH/repo/assets/logo.png"
(cd "$SCRATCH/repo" && python3 "$SET_ROOT/tools/create_word_doc.py" prop/p.md \
  --out prop/output/p-1.docx --no-section-breaks --breaks-off-because "test: flowing sections" \
  --header-image assets/logo.png \
  --header-on-first-page --footer-label "CONFIDENTIAL - PROPOSAL" > /dev/null)
OUT="$(cd "$SCRATCH/repo/prop" && python3 "$SET_ROOT/tools/create_word_doc.py" \
  --rebuild output/p-1.docx --out output/p-2.docx --date 2026-02-02)"
if ! grep -q -- '--header-on-first-page' <<<"$OUT"; then
  echo "FAIL: --rebuild did not say what it ran: $OUT" >&2
  exit 1
fi
if ! OUT="$(python3 - "$SCRATCH/repo/prop/output/p-1.docx" "$SCRATCH/repo/prop/output/p-2.docx" <<'PY' 2>&1
import json, sys, docx
a, b = (docx.Document(p) for p in sys.argv[1:3])
mark = "create_word_doc.py build: "
rec_a = json.loads(a.core_properties.comments[len(mark):])
assert rec_a == {"manuscript": "prop/p.md", "header_image": "assets/logo.png",
                 "no_section_breaks": True, "header_on_first_page": True,
                 "breaks_off_because": "test: flowing sections",
                 "footer_label": "CONFIDENTIAL - PROPOSAL"}, rec_a
rec_b = json.loads(b.core_properties.comments[len(mark):])
assert rec_b == dict(rec_a, date="2026-02-02"), rec_b
foot = [p.text for p in b.sections[0].footer.paragraphs]
assert foot[1] == "CONFIDENTIAL - PROPOSAL - 2026-02-02", foot
assert not b.sections[0].different_first_page_header_footer, "page one lost the logo"
assert "graphicData" in b.sections[0].header._element.xml, "the header image was lost"
breaks = sum('w:br w:type="page"' in p._p.xml for p in b.paragraphs)
assert breaks == 0, f"{breaks} page break(s): --no-section-breaks was lost"
PY
)"; then
  echo "FAIL: the build record or the rebuild was wrong: $OUT" >&2
  exit 1
fi
echo "ok: a document records its build, and --rebuild repeats it, with an override winning"

# 16. A line holding only ![alt](path) puts the picture in, centered, with
#     the alt text as its description, never the text "!alt" (a consuming
#     repository, 2026-11-04). A web image prints as a link to it, and a
#     missing local file stops the build, naming the path.
mkdir -p "$SCRATCH/memo/img"
cp "$SCRATCH/logo.png" "$SCRATCH/memo/img/cartoon.png"
printf '# Memo\n\nBefore.\n\n![A cartoon](img/cartoon.png)\n\n![Web one](https://example.com/x.png)\n\nAfter.\n' \
  > "$SCRATCH/memo/memo.md"
python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/memo/memo.md" \
  --out "$SCRATCH/out/Memo.docx" --no-footer > /dev/null
if ! OUT="$(python3 - "$SCRATCH/out/Memo.docx" <<'PY' 2>&1
import sys, docx
d = docx.Document(sys.argv[1])
texts = [p.text for p in d.paragraphs]
assert not any(t.startswith("!") for t in texts), texts
pics = [p for p in d.paragraphs if "graphicData" in p._p.xml]
assert len(pics) == 1, f"{len(pics)} picture paragraph(s)"
assert pics[0].alignment == 1, pics[0].alignment  # centered
assert 'descr="A cartoon"' in pics[0]._p.xml, "the alt text was not kept"
assert "Web one" in texts, texts
PY
)"; then
  echo "FAIL: an image line did not become a picture: $OUT" >&2
  exit 1
fi
printf '# Memo\n\n![Gone](img/missing.png)\n' > "$SCRATCH/memo/bad.md"
set +e
OUT="$(python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/memo/bad.md" \
  --out "$SCRATCH/out/Bad.docx" --no-footer 2>&1)"
CODE=$?
set -e
if [[ $CODE -eq 0 ]] || ! grep -q "image img/missing.png in .* does not exist" <<<"$OUT"; then
  echo "FAIL: a missing image did not stop the build by name (exit $CODE): $OUT" >&2
  exit 1
fi
echo "ok: an image line becomes a centered picture with its alt text; a web image is a link; a missing one stops the build"

# 17. Ordinary Markdown a consuming repository had to rewrite before every
#     build (2026-11-11, a guide for new account managers). Each case is
#     checked on its own and named when it fails:
#     front matter is never text; a "---" rule is a real rule, not a dash; a
#     pipe table is a real Word table, header row bold and shaded, cells
#     keeping bold and links; a bullet under a numbered item is a nested
#     bullet and the numbering carries on; a "# Part" after the title is a
#     Heading 1, moving "##" down to Heading 2; *italic* in a heading is
#     italic, not asterisks; "[x](#heading)" jumps to that heading.
mkdir -p "$SCRATCH/gaps"
cat > "$SCRATCH/gaps/guide.md" <<'MD'
---
title: A guide
owner: someone
---

# The Guide

See [the clients part](#from-beloved-by-clients).

---

# Part One

1. First step
   - a detail under it
   - another *detail*
2. Second step

| Who | What |
|---|---|
| **Dina** | [Notes](https://example.com) |
| Andre | *Recordings* |

## From *Beloved by Clients*

Text.

# Part Two

More.
MD
python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/gaps/guide.md" \
  --out "$SCRATCH/out/Gaps.docx" --no-footer > /dev/null
if ! OUT="$(python3 - "$SCRATCH/out/Gaps.docx" <<'PY' 2>&1
import re, sys, docx
from docx.oxml.ns import qn
d = docx.Document(sys.argv[1])
paras = d.paragraphs
texts = [p.text for p in paras]
body = d.element.body.xml
failed = []

def case(name, ok):
    if not ok:
        failed.append(name)

case("front matter: printed as text",
     not any("title: A guide" in t or "owner:" in t for t in texts))
case("rule: printed as a dash, or no rule drawn",
     not any(t.strip() in ("---", "—", "–") for t in texts)
     and any(p._p.pPr is not None and p._p.pPr.find(qn("w:pBdr")) is not None
             for p in paras))
tables = d.tables
cells = [[c.text for c in r.cells] for r in tables[0].rows] if tables else []
case("table: not a real Word table",
     cells == [["Who", "What"], ["Dina", "Notes"], ["Andre", "Recordings"]]
     and not any("|" in t for t in texts))
if tables:
    head, dina, andre = (r.cells for r in tables[0].rows)
    case("table: header row not bold and shaded",
         all(all(r.bold for r in c.paragraphs[0].runs) for c in head)
         and all('w:fill="' in c._tc.xml for c in head))
    case("table: a cell lost its bold, italic or link",
         dina[0].paragraphs[0].runs[0].bold
         and "w:hyperlink" in dina[1]._tc.xml
         and andre[1].paragraphs[0].runs[0].italic)
nested = [p for p in paras if p.style.name == "List Bullet 2"]
numbered = [p for p in paras if p.style.name == "List Number"]
case("nested bullets: run into the numbered item, not a nested list",
     [p.text for p in nested] == ["a detail under it", "another detail"]
     and [p.text for p in numbered] == ["First step", "Second step"])
if len(numbered) == 2:
    ids = [p._p.pPr.numPr.numId.val for p in numbered]
    case("nested bullets: the numbering does not carry on after them",
         ids[0] == ids[1])
levels = [(p.style.name, p.text) for p in paras if p.style.name.startswith(("Heading", "Title"))]
case("second # heading: not a Heading 1, or ## not moved down to Heading 2",
     levels == [("Title", "The Guide"), ("Heading 1", "Part One"),
                ("Heading 2", "From Beloved by Clients"), ("Heading 1", "Part Two")])
h = next((p for p in paras if "Beloved" in p.text), None)
case("heading emphasis: asterisks printed, or not italic",
     h is not None and "*" not in h.text
     and any(r.italic and r.text == "Beloved by Clients" for r in h.runs))
case("heading emphasis: a plain run turned the heading style's bold off",
     h is not None and all(r.bold is not False for r in h.runs))
anchor = re.search(r'w:hyperlink [^>]*w:anchor="([^"]+)"', body)
case("in-page link: not a link that jumps to its heading",
     anchor is not None and h is not None
     and f'w:name="{anchor.group(1)}"' in h._p.xml)
assert not failed, "; ".join(failed)
PY
)"; then
  echo "FAIL: ordinary Markdown came out wrong: $OUT" >&2
  exit 1
fi
echo "ok: front matter, rules, tables, nested bullets, # Parts, heading emphasis and in-page links"

# 17b. A list nested under an item, two spaces in, the way GitHub reads it
#      (2026-11-20: BestPractice's doc_html.py ran such lists into their
#      parent's text). A bullet under a bullet, a third level under that, and
#      a numbered list under a bullet -- which counts from 1 on its own and
#      was being run into the bullet's text -- each sit a level deeper, in
#      Word's own List Bullet / List Number 2 and 3; a numbered list under a
#      numbered item keeps the outer count going past it.
mkdir -p "$SCRATCH/nest"
cat > "$SCRATCH/nest/nest.md" <<'MD'
# Nesting

Intro.

- a
  - b
    - c
- d
  1. d one
  2. d two
- e
  1. e one

1. x
   1. x one
2. y
MD
python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/nest/nest.md" \
  --out "$SCRATCH/out/Nest.docx" --no-footer > /dev/null
if ! OUT="$(python3 - "$SCRATCH/out/Nest.docx" <<'PY' 2>&1
import sys, docx
paras = docx.Document(sys.argv[1]).paragraphs
got = [(p.style.name, p.text) for p in paras if p.style.name.startswith("List")]
want = [("List Bullet", "a"), ("List Bullet 2", "b"), ("List Bullet 3", "c"),
        ("List Bullet", "d"), ("List Number 2", "d one"), ("List Number 2", "d two"),
        ("List Bullet", "e"), ("List Number 2", "e one"),
        ("List Number", "x"), ("List Number 2", "x one"), ("List Number", "y")]
assert got == want, f"nesting: {got}"
ids = {p.text: p._p.pPr.numPr.numId.val for p in paras
       if p.style.name.startswith("List Number")}
assert ids["d one"] == ids["d two"], "a nested numbered list does not share one count"
assert ids["e one"] != ids["d one"], "the second nested numbered list carries on the first's count"
assert ids["x"] == ids["y"], "the outer count does not carry on past its nested list"
styles = docx.Document(sys.argv[1]).styles
ind = [styles[n].paragraph_format.left_indent for n in ("List Bullet", "List Bullet 2", "List Bullet 3")]
assert ind[0] < ind[1] < ind[2], f"each level is not indented further: {ind}"
PY
)"; then
  echo "FAIL: a nested list did not nest the way GitHub reads it: $OUT" >&2
  exit 1
fi
echo "ok: lists nest two spaces in, three levels deep, numbered under bulleted and back"

# 18. Each heading level has its own look (Morgan, 2026-11-11: "Your Header
#     2 and Header 3 are almost identical, including the same color"):
#     sizes step down with Heading 2 halfway between 1 and 3, and no two
#     levels share size and color.
if ! OUT="$(python3 - "$SCRATCH/out/Gaps.docx" <<'PY' 2>&1
import sys, docx
d = docx.Document(sys.argv[1])
looks = []
for n in (1, 2, 3, 4):
    f = d.styles[f"Heading {n}"].font
    looks.append((f.size.pt, str(f.color.rgb)))
sizes = [s for s, _c in looks]
assert sizes == sorted(sizes, reverse=True) and len(set(sizes)) == 4, looks
assert abs(sizes[1] - (sizes[0] + sizes[2]) / 2) <= 1, f"Heading 2 not halfway: {looks}"
assert len({c for _s, c in looks}) == 4, f"two levels share a color: {looks}"
# Heading 2, and only Heading 2, has the title's line under it (Morgan,
# 2026-11-12).
def bottom(name):
    b = d.styles[name].element.find(".//" + docx.oxml.ns.qn("w:bottom"))
    return None if b is None else (b.get(docx.oxml.ns.qn("w:val")), b.get(docx.oxml.ns.qn("w:color")))
assert bottom("Heading 2") == ("single", "4F81BD"), f"Heading 2 line: {bottom('Heading 2')}"
assert bottom("Heading 1") is None and bottom("Heading 3") is None, "a line on Heading 1 or 3"
PY
)"; then
  echo "FAIL: heading levels do not each look different: $OUT" >&2
  exit 1
fi
echo "ok: each heading level has its own size and shade; Heading 2 sits halfway between 1 and 3 and has a line under it"

# A draft-marker note comes out red, arrows included, in a paragraph and in
# a table cell; the text around it keeps its own color (practice:
# draft-marker; Morgan, 2026-11-13).
mkdir -p "$SCRATCH/book-marker"
printf '# Marker\n\nBefore **➡️ LINK THE DECK ⬅️** after.\n\n| A | B |\n|---|---|\n| x | (➡️ WHO RUNS IT ⬅️) |\n' \
  > "$SCRATCH/book-marker/MANUSCRIPT.md"
python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/book-marker/MANUSCRIPT.md" \
  --out "$SCRATCH/out/Marker.docx" --date 2026-01-01 > /dev/null
if ! OUT="$(python3 - "$SCRATCH/out/Marker.docx" <<'PY' 2>&1
import sys
import docx
d = docx.Document(sys.argv[1])
paras = list(d.paragraphs) + [c.paragraphs[0] for t in d.tables for r in t.rows for c in r.cells]
runs = [r for p in paras for r in p.runs if r.text.strip()]
def red(r):
    return r.font.color is not None and r.font.color.type is not None and str(r.font.color.rgb) == "FF0000"
inside = [r for r in runs if any(w in r.text for w in ("➡", "⬅", "LINK THE DECK", "WHO RUNS IT"))]
outside = [r for r in runs if r not in inside]
assert len(inside) == 6, f"expected six marker runs, got {[r.text for r in inside]}"
assert all(red(r) for r in inside), f"a marker run is not red: {[(r.text, r.font.color.rgb) for r in inside]}"
assert not any(red(r) for r in outside), f"text outside a marker is red: {[r.text for r in outside if red(r)]}"
PY
)"; then
  echo "FAIL: draft-marker notes are not set in red: $OUT" >&2
  exit 1
fi
echo "ok: a draft-marker note is red, arrows included, in text and tables; nothing around it is"

# --marker-comments also makes each draft-marker note a Word comment with the
# note's own text, in text and in a table cell; without the flag there are
# none (Morgan, 2026-11-23).
python3 "$SET_ROOT/tools/create_word_doc.py" "$SCRATCH/book-marker/MANUSCRIPT.md" \
  --out "$SCRATCH/out/MarkerComments.docx" --date 2026-01-01 --marker-comments > /dev/null
if ! OUT="$(python3 - "$SCRATCH/out/MarkerComments.docx" "$SCRATCH/out/Marker.docx" <<'PY' 2>&1
import sys
import docx
d = docx.Document(sys.argv[1])
texts = sorted(c.text for c in d.comments)
assert texts == ["LINK THE DECK", "WHO RUNS IT"], f"comments: {texts}"
plain = docx.Document(sys.argv[2])
assert len(list(plain.comments)) == 0, "comments made without --marker-comments"
PY
)"; then
  echo "FAIL: --marker-comments did not make one Word comment per note: $OUT" >&2
  exit 1
fi
echo "ok: --marker-comments makes each draft note a Word comment with its own text, and nothing without the flag"

# --brand builds in the look the manuscript's own repository declares: every
# face and color on the page is that brand's, the flag survives a --rebuild,
# and a repository with no brand is refused (Morgan, 2026-12-25).
BRAND="$SCRATCH/brand"
mkdir -p "$BRAND/.git" "$BRAND/local/practices"
echo '{"sources": [{"level": "repo-local", "name": "local", "path": "local"}]}' > "$BRAND/precedent.json"
cat > "$BRAND/local/practices/visual-type.md" <<'MD'
## Rule
| Role | Face |
|---|---|
| Headings | `Lora` |
| Body | `Brand Sans` |
| Code | `Brand Mono` |
MD
cat > "$BRAND/local/practices/visual-palette.md" <<'MD'
## Rule
| Name | Light | Dark | Use |
|---|---|---|---|
| Ink | `#101112` | `#FFFFFF` | Text |
| Accent | `#202122` | `#FFFFFF` | Links |
| Paper | `#303132` | `#000000` | Background |
| Muted | `#404142` | `#FFFFFF` | Captions |
| Rule | `#505152` | `#FFFFFF` | Lines |
MD
printf '# Title\n\n## Part\n\nA [link](https://example.com) and `code`.\n\n### Chapter\n\n#### Section\n\n> A quotation.\n\n- Item\n\n| A | B |\n|---|---|\n| c | d |\n\n---\n\nEnd.\n' > "$BRAND/DOC.md"
python3 "$SET_ROOT/tools/create_word_doc.py" "$BRAND/DOC.md" --out "$BRAND/Doc.docx" \
  --footer-label "Doc" --contents --brand --date 2026-01-01 > /dev/null
python3 "$SET_ROOT/tools/create_word_doc.py" --rebuild "$BRAND/Doc.docx" --out "$BRAND/Again.docx" > /dev/null
if ! OUT="$(python3 - "$BRAND/Doc.docx" "$BRAND/Again.docx" <<'PY' 2>&1
import re, sys, zipfile
import docx
for path in sys.argv[1:]:
    z = zipfile.ZipFile(path)
    page = z.read("word/document.xml").decode() + "".join(
        z.read(n).decode() for n in z.namelist() if re.fullmatch(r"word/footer\d+\.xml", n))
    colors = set(re.findall(r'(?:w:color w:val|w:color|w:fill)="([0-9A-Fa-f]{6})"', page))
    assert colors == {"202122", "303132", "505152"}, f"{path}: colors on the page: {colors}"
    assert set(re.findall(r'w:ascii="([^"]+)"', page)) == {"Brand Mono"}, f"{path}: faces on the page"
    d = docx.Document(path)
    look = {n: (d.styles[n].font.name, str(d.styles[n].font.color.rgb)) for n in
            ("Normal", "Title", "Heading 1", "Heading 2", "Heading 3")}
    assert look == {"Normal": ("Brand Sans", "101112"), "Title": ("Lora", "101112"),
                    "Heading 1": ("Lora", "101112"), "Heading 2": ("Lora", "101112"),
                    "Heading 3": ("Lora", "404142")}, f"{path}: {look}"
    assert d.styles["Footer"].font.name == "Brand Sans", f"{path}: footer face"
    fonts = z.read("word/fontTable.xml").decode()
    named = dict(re.findall(r'w:name="([^"]+)"><w:altName w:val="([^"]+)"', fonts))
    assert {k: named.get(k) for k in ("Lora", "Brand Sans", "Brand Mono")} == {
        "Lora": "Georgia", "Brand Sans": "Arial", "Brand Mono": "Courier New"}, f"{path}: {named}"
PY
)"; then
  echo "FAIL: --brand did not build in the repository's own look: $OUT" >&2
  exit 1
fi
rm "$BRAND/local/practices/visual-type.md"
if OUT="$(python3 "$SET_ROOT/tools/create_word_doc.py" "$BRAND/DOC.md" --out "$BRAND/No.docx" --no-footer --brand 2>&1)" \
   || ! grep -q "visual-type" <<<"$OUT"; then
  echo "FAIL: --brand built with no type table declared, or did not say so: $OUT" >&2
  exit 1
fi
echo "ok: --brand uses the repository's own faces and colors, survives a rebuild, and refuses without them"
