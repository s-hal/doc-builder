-- Delegate Markdown parsing, including code, links, escapes, and citation
-- locators, to Pandoc. Only modify source positions it recognizes as citations.
Extensions = pandoc.format.extensions('markdown')

local function unused_prefix(source, prefix)
  while source:find(prefix, 1, true) do prefix = prefix .. prefix end
  return prefix
end

local function find_modifiers(source, read)
  local tag = unused_prefix(source, 'DocBuilderCite')
  -- A unique citation key per occurrence distinguishes real citations from
  -- identical text inside a code block, a link destination, or a comment.
  local probe = source:gsub('()@([!?%-])({?)', function(pos, _, brace)
    return '@' .. brace .. tag .. pos .. 'X'
  end)
  local matches = {}
  read(probe):walk({Cite = function(group)
    for _, citation in ipairs(group.citations) do
      local byte, key = citation.id:match('^' .. tag .. '(%d+)X(.+)$')
      if byte and citation.mode ~= 'AuthorInText' then
        local pos = tonumber(byte)
        local braced = source:sub(pos + 2, pos + 2) == '{'
        local start = pos + (braced and 3 or 2)
        -- A tag must not turn a leading punctuation character into a valid
        -- unbraced key. Braced keys use Pandoc's full citation-key grammar.
        if (braced or key:match('^[%w_\128-\255]'))
            and source:sub(start, start + #key - 1) == key then
          matches[pos] = {key = key, last = start + #key - (braced and 0 or 1)}
        end
      end
    end
  end})
  return matches
end

local function is_space(inline)
  return inline and (inline.t == 'Space' or inline.t == 'SoftBreak')
end

local function hide_citations(inlines, hidden)
  local result = pandoc.Inlines({})
  local removed, changed = false, false
  for _, inline in ipairs(inlines) do
    if inline.t == 'Cite' then
      local visible = inline.citations:filter(function(c) return not hidden[c.id] end)
      if #visible < #inline.citations then
        changed = true
        if #visible == 0 then
          removed = true
          inline = nil
        else
          inline.citations = visible
        end
      end
    end
    if inline then
      if removed and (is_space(inline) or
          (inline.t == 'Str' and inline.text:match('^[,.;:!?%)%]]'))) then
        if is_space(result[#result]) then result:remove() end
      end
      -- A hidden citation at the start of a line can leave a leading space.
      if not (removed and #result == 0 and is_space(inline)) then
        result:insert(inline)
      end
      removed = false
    end
  end
  if removed and is_space(result[#result]) then result:remove() end
  if changed then return result end
end

function Reader(input, options)
  local source = tostring(input)
  local format = {format = 'markdown', extensions = options.extensions}
  local function read(markdown) return pandoc.read(markdown, format, options) end
  if not source:find('@[!?%-]') then return read(source) end

  local matches = find_modifiers(source, read)
  if not next(matches) then return read(source) end

  local pieces, start = {}, 1
  local normative, hidden = {}, {}
  local normative_keys, nocite = pandoc.List(), pandoc.List()
  -- Pandoc drops exclamation marks when generating heading identifiers. A
  -- braced temporary key keeps hidden and visible uses of the same key distinct.
  local hidden_prefix = unused_prefix(source, '!!')
  for pos, modifier in source:gmatch('()@([!?%-])') do
    local match = matches[pos]
    if match then
      pieces[#pieces + 1] = source:sub(start, pos - 1)
      if modifier == '-' then
        local id = hidden_prefix .. match.key
        pieces[#pieces + 1] = '@{' .. id .. '}'
        start = match.last + 1
        if not hidden[id] then
          hidden[id] = true
          nocite:insert(pandoc.Citation(match.key, 'NormalCitation'))
        end
      else
        pieces[#pieces + 1] = '@'
        start = pos + 2
        if modifier == '!' and not normative[match.key] then
          normative[match.key] = true
          normative_keys:insert(pandoc.MetaString(match.key))
        end
      end
    end
  end
  pieces[#pieces + 1] = source:sub(start)
  local doc = read(table.concat(pieces))
  if #nocite > 0 then
    doc = doc:walk({
      Inlines = function(xs) return hide_citations(xs, hidden) end,
      Para = function(p) if #p.content == 0 then return {} end end
    })
    -- The pre-citeproc filter merges these after --metadata-file is loaded.
    doc.meta['doc-builder-nocite'] = pandoc.MetaInlines({pandoc.Cite({}, nocite)})
  end
  if #normative_keys > 0 then
    doc.meta['doc-builder-normative'] = pandoc.MetaList(normative_keys)
  end
  return doc
end
