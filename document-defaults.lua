-- A custom template can omit these commands to use its own table style.
local function shade_cells(row, command)
  local shade = pandoc.RawInline('latex', '\\csname ' .. command .. '\\endcsname{}')
  for _, cell in ipairs(row.cells) do
    local first = cell.contents[1]
    if first and (first.t == 'Plain' or first.t == 'Para') then
      first.content:insert(1, shade)
    else
      cell.contents:insert(1, pandoc.Plain({shade}))
    end
  end
end

function Table(tbl)
  if FORMAT ~= 'latex' and FORMAT ~= 'beamer' then return end
  for _, row in ipairs(tbl.head.rows) do
    shade_cells(row, 'DocBuilderTableHeaderCell')
  end

  local banded = true
  for _, body in ipairs(tbl.bodies) do
    for _, row in ipairs(body.head) do
      shade_cells(row, 'DocBuilderTableHeaderCell')
    end
    for _, row in ipairs(body.body) do
      if banded then shade_cells(row, 'DocBuilderTableBandCell') end
      banded = not banded
    end
  end
  -- Keep the PDF layout local to this Pandoc table, including its repeated head.
  return {
    pandoc.RawBlock('latex', '\\begingroup\\csname DocBuilderPandocTabletrue\\endcsname'),
    tbl,
    pandoc.RawBlock('latex', '\\endgroup')
  }
end

function Pandoc(doc)
  local hidden = doc.meta['doc-builder-nocite']
  if hidden then
    -- --metadata-file is merged after the reader runs. Keep its nocite values.
    local existing = doc.meta.nocite
    doc.meta.nocite = existing and pandoc.MetaList({existing, hidden}) or hidden
    doc.meta['doc-builder-nocite'] = nil
  end

  -- Explicit placement lets us keep the author's heading and numbering.
  -- Citeproc otherwise marks a final Markdown heading as unnumbered.
  local has_refs = false
  doc:walk({Div = function(div)
    if div.identifier == 'refs' then has_refs = true end
  end})
  if not has_refs then
    doc.blocks:insert(pandoc.Div({}, pandoc.Attr('refs', {'doc-builder-auto-refs'})))
  end
  return doc
end
