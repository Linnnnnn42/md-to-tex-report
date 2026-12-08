-- Pandoc custom writer: a Markdown word count table of a report.
--
-- Usage: pandoc -f markdown NN-*.md -t report/wordcount.lua
--        (scripts/wordcount.sh and scripts/wordcount.ps1 do this for you)
--
-- What counts as a word: a run of non-space characters with at least one
-- letter or digit, in paragraphs, lists, block quotes, footnotes and tables
-- (cells and caption).
-- Not counted: headings, code, math, raw LaTeX, image alt text and numeric
-- citations such as [3] or [1, 4].
-- The words in tables are also shown on their own ("of which tables"), as a
-- part of the text. Figure captions are counted in their own column, so you
-- can leave them out of the text total or add them, whichever your rules say.
--
-- Chapters are grouped the same way as in the PDF:
--   numbered chapters  -> "Body"
--   # Title {-}        -> "Unnumbered" (e.g. Bibliography)
--   # Title {.appendix} and every chapter after it -> "Appendices"

local function is_word_char(cp)
  if cp < 128 then
    return (cp >= 48 and cp <= 57) or (cp >= 65 and cp <= 90) or (cp >= 97 and cp <= 122)
  end
  -- Unicode punctuation and symbol blocks: dashes, quotes, bullets, CJK punctuation, ...
  if (cp >= 0x2000 and cp <= 0x2BFF) or (cp >= 0x3000 and cp <= 0x303F)
      or (cp >= 0xFE30 and cp <= 0xFE4F) or (cp >= 0xFF00 and cp <= 0xFF0F)
      or (cp >= 0x00A0 and cp <= 0x00BF) or cp == 0x00D7 or cp == 0x00F7 then
    return false
  end
  return true
end

local function count_text(text)
  -- Numeric citations: [3], [1, 4], [2-5], [2–5]
  text = text:gsub("%[[%d%s,%-\u{2013}]+%]", " ")
  local n = 0
  for token in text:gmatch("%S+") do
    local ok, found = pcall(function()
      for _, cp in utf8.codes(token) do
        if is_word_char(cp) then return true end
      end
      return false
    end)
    if not ok or found then n = n + 1 end
  end
  return n
end

-- Count every paragraph-like block, wherever it sits (list items, quotes,
-- table cells, captions, footnotes). A footnote is counted once, on its own.
local no_notes = { Note = function() return {} end }
local function count_blocks(blocks)
  local n = 0
  local function add(el)
    n = n + count_text(pandoc.utils.stringify(el:walk(no_notes)))
  end
  pandoc.Pandoc(blocks):walk({ Para = add, Plain = add, LineBlock = add })
  return n
end

-- Drop what is never counted.
local strip = {
  Math = function() return {} end,
  Code = function() return {} end,
  Image = function() return {} end,
  RawInline = function() return {} end,
  RawBlock = function() return {} end,
  CodeBlock = function() return {} end,
}

-- Split a chapter's blocks into running text, tables and figures.
local function split(blocks, parts)
  for _, b in ipairs(blocks) do
    local t = b.t
    if t == "Table" then
      parts.tables:insert(b)
    elseif t == "Figure" then
      parts.figures:insert(b)
    elseif t == "Div" then
      split(b.content, parts)
    elseif t ~= "Header" and t ~= "HorizontalRule" then
      parts.text:insert(b)
    end
  end
end

local function pad(s, width, right)
  local gap = string.rep(" ", width - utf8.len(s))
  return right and (gap .. s) or (s .. gap)
end

-- A Markdown table; the first column is left-aligned, the others right-aligned.
local function render(rows)
  local w = {}
  for _, r in ipairs(rows) do
    for i, cell in ipairs(r) do w[i] = math.max(w[i] or 3, utf8.len(cell)) end
  end
  local out = {}
  for n, r in ipairs(rows) do
    local cells, rule = {}, {}
    for i, cell in ipairs(r) do
      cells[i] = pad(cell, w[i], i > 1)
      rule[i] = i == 1 and string.rep("-", w[i]) or (string.rep("-", w[i] - 1) .. ":")
    end
    out[#out + 1] = "| " .. table.concat(cells, " | ") .. " |"
    if n == 1 then out[#out + 1] = "| " .. table.concat(rule, " | ") .. " |" end
  end
  return table.concat(out, "\n")
end

local function letter(n)
  local s = ""
  while n > 0 do
    local r = (n - 1) % 26
    s = string.char(65 + r) .. s
    n = (n - 1 - r) // 26
  end
  return s
end

local HEADER = { "Text", "of which tables", "Figure captions" }

-- Numbers of a row; "-" where a part has no tables at all.
local function cells(c, bold)
  local b = bold and "**" or ""
  return {
    b .. c.text .. b,
    c.has_tables and (b .. c.tables .. b) or "-",
    b .. c.figures .. b,
  }
end

local function zero() return { text = 0, tables = 0, figures = 0, has_tables = false } end

local function add(into, c)
  into.text = into.text + c.text
  into.tables = into.tables + c.tables
  into.figures = into.figures + c.figures
  into.has_tables = into.has_tables or c.has_tables
end

function Writer(doc, opts)
  doc = doc:walk(strip)

  -- Group top-level blocks into chapters at each level-1 heading.
  local chapters = {}
  local current = { label = "", title = "(before the first chapter)", kind = "body", blocks = pandoc.List() }
  local number, appendix, in_appendix = 0, 0, false
  for _, b in ipairs(doc.blocks) do
    if b.t == "Header" and b.level == 1 then
      chapters[#chapters + 1] = current
      local title = pandoc.utils.stringify(b.content)
      if b.classes:includes("appendix") then in_appendix = true end
      local kind, label
      if b.classes:includes("unnumbered") then
        kind, label = "unnumbered", ""
      elseif in_appendix then
        appendix = appendix + 1
        kind, label = "appendix", "Appendix " .. letter(appendix) .. " "
      else
        number = number + 1
        kind, label = "body", number .. " "
      end
      current = { label = label, title = title, kind = kind, blocks = pandoc.List() }
    else
      current.blocks:insert(b)
    end
  end
  chapters[#chapters + 1] = current

  local rows = { { "Chapter", table.unpack(HEADER) } }
  local totals = { body = zero(), unnumbered = zero(), appendix = zero() }
  for i, ch in ipairs(chapters) do
    local parts = { text = pandoc.List(), tables = pandoc.List(), figures = pandoc.List() }
    split(ch.blocks, parts)
    local c = {
      tables = count_blocks(parts.tables),
      figures = count_blocks(parts.figures),
      has_tables = #parts.tables > 0,
    }
    c.text = count_blocks(parts.text) + c.tables
    -- Skip an empty preamble (the title page holds only metadata).
    if not (i == 1 and c.text == 0 and c.figures == 0) then
      local row = cells(c)
      table.insert(row, 1, ch.label .. ch.title)
      rows[#rows + 1] = row
      add(totals[ch.kind], c)
    end
  end

  local all = zero()
  for _, k in ipairs({ "body", "unnumbered", "appendix" }) do add(all, totals[k]) end
  local function total_row(name, c)
    local row = cells(c, true)
    table.insert(row, 1, "**" .. name .. "**")
    return row
  end
  local summary = {
    { "Total", table.unpack(HEADER) },
    total_row("Body (numbered chapters)", totals.body),
    total_row("Unnumbered chapters", totals.unnumbered),
    total_row("Appendices", totals.appendix),
    total_row("Whole report", all),
  }

  return table.concat({
    "# Word count",
    "",
    render(summary),
    "",
    "## By chapter",
    "",
    render(rows),
    "",
    "Text: paragraphs, lists, block quotes, footnotes and tables. Not counted: headings, code,",
    "math, raw LaTeX and numeric citations such as [3]. Of which tables: the part of Text that",
    "is in tables (cells and caption); \"-\" means no tables. Figure captions are kept apart",
    "from the text.",
    "",
  }, "\n")
end
