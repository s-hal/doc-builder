-- Partition citeproc's finished entries so labels and citation targets stay intact.
function Pandoc(doc)
  local normative = {}
  for _, key in ipairs(doc.meta['doc-builder-normative'] or {}) do
    normative[pandoc.utils.stringify(key)] = true
  end
  doc.meta['doc-builder-normative'] = nil
  local title = doc.meta['reference-section-title']
  if pandoc.utils.type(title) == 'Blocks' then
    title = pandoc.utils.blocks_to_inlines(title)
  end

  -- Generated heading IDs share the namespace of authored anchors.
  local used_ids = {}
  local function record_id(element)
    local id = element.identifier
    if id and id ~= '' then used_ids[id] = true end
  end
  doc:walk({Block = record_id, Inline = record_id})

  local function heading_id(base)
    local id, suffix = base, 0
    while used_ids[id] do
      suffix = suffix + 1
      id = base .. '-' .. suffix
    end
    used_ids[id] = true
    return id
  end

  local function split(refs, result)
    local _, automatic = refs.classes:find('doc-builder-auto-refs')
    if not refs.classes:includes('csl-bib-body') then
      if not automatic then result:insert(refs) end
      return
    end
    if automatic then refs.classes:remove(automatic) end

    local required, informative, introduction = {}, {}, {}
    for _, block in ipairs(refs.content) do
      if block.t == 'Div' and block.classes:includes('csl-entry') then
        local key = block.identifier:match('^ref%-(.*)$')
        table.insert(normative[key] and required or informative, block)
      else
        table.insert(introduction, block)
      end
    end

    local heading = result[#result]
    if not heading or heading.t ~= 'Header' or (automatic and title) then
      heading = pandoc.Header(1, title or 'References', pandoc.Attr(heading_id('bibliography')))
      result:insert(heading)
    end
    result:extend(introduction)

    local function add_group(entries, name, id)
      if #entries == 0 then return end
      local classes = heading.classes:includes('unnumbered') and {'unnumbered'} or {}
      result:insert(pandoc.Header(heading.level + 1, name, pandoc.Attr(heading_id(id), classes)))
      result:insert(pandoc.Div(entries, refs.attr))
      refs.identifier = '' -- Retain the original #refs anchor exactly once.
    end
    add_group(required, 'Normative References', 'normative-references')
    add_group(informative, 'Informative References', 'informative-references')
  end

  return doc:walk({Blocks = function(blocks)
    local result = pandoc.Blocks{}
    for _, block in ipairs(blocks) do
      if block.t == 'Div' and block.identifier == 'refs' then
        split(block, result)
      else
        result:insert(block)
      end
    end
    return result
  end})
end
