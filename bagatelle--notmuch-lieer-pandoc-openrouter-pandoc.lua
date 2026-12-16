-- bagatelle--notmuch-lieer-pandoc-openrouter-pandoc.lua: pandoc filter for HTML mail.
--
-- Used by `gm/bagatelle-notmuch-pandoc-html-to-markdown' in
-- bagatelle--notmuch-lieer-pandoc-openrouter-pandoc.el.
--
-- Every table is flattened: its cells' blocks follow one another.
-- Line breaks at the edges of a paragraph are dropped (see below).
-- A linked image becomes a link labelled with the image's alt text,
-- and a link to itself a bare address (see below).
-- Everything else is left to pandoc: links come out as [text](URL),
-- images as ![alt](URL).
--
-- Inspired by jgm's detable.lua, posted in
-- https://github.com/jgm/pandoc/discussions/10899 (layout tables in
-- HTML email). Unlike it, this keeps header and footer rows, and turns
-- each cell's Plain into Para so cells don't run together.
--
-- Not handled: empty-text links, javascript:/data: URLs, tables worth
-- keeping, display:none elements.

local function as_para(block)
  if block.t == 'Plain' then return pandoc.Para(block.content) end
  return block
end

local function unwrap_table(t)
  local blocks = pandoc.Blocks{}
  local function add(rows)
    for _, row in ipairs(rows) do
      for _, cell in ipairs(row.cells) do
        for _, block in ipairs(cell.contents) do
          blocks:insert(as_para(block))
        end
      end
    end
  end
  add(t.head.rows)
  for _, body in ipairs(t.bodies) do
    add(body.head)
    add(body.body)
  end
  add(t.foot.rows)
  return blocks
end

-- Gmail writes blank lines as <div><br></div> and ends lines with <br>.
-- Drop line breaks at the start and end of a paragraph, and paragraphs
-- left empty.
local function is_break(inline)
  return inline.t == 'LineBreak' or inline.t == 'SoftBreak'
    or inline.t == 'Space'
end

local function trim_breaks(block)
  local content = block.content
  while #content > 0 and is_break(content[#content]) do
    content:remove(#content)
  end
  while #content > 0 and is_break(content[1]) do
    content:remove(1)
  end
  if #content == 0 then return {} end
  block.content = content
  return block
end

-- A link around a lone image (a newsletter's linked photo or logo) is
-- labelled with the image's alt text, else its title, else "image":
-- the image is never shown, the link stays.
--
-- A link whose text is its own address is written as the bare address,
-- not pandoc's <URL>.  Raw Markdown, so the writer doesn't escape it.
-- notmuch makes bare URLs and mail addresses clickable.
local function fix_link(link)
  if #link.content == 1 and link.content[1].t == 'Image' then
    local image = link.content[1]
    local label = pandoc.utils.stringify(image.caption)
    if label == '' then label = image.title end
    if label == '' then label = 'image' end
    link.content = pandoc.Inlines(label)
  end
  local text = pandoc.utils.stringify(link.content)
  if text == link.target or 'mailto:' .. text == link.target then
    return pandoc.RawInline('markdown', text)
  end
  return link
end

function Pandoc(doc)
  return doc:walk{Table = unwrap_table}
            :walk{Para = trim_breaks, Plain = trim_breaks, Link = fix_link}
end
