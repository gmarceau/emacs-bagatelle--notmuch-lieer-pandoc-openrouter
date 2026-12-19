-- Lua filter for pandoc, used when a message you write is sent with an
-- HTML part (see bagatelle--notmuch-lieer-pandoc-openrouter-pandoc.el).
--
-- Raw HTML in your text shows as text, as it does in the text/plain
-- part: <b> stays "<b>" and makes nothing bold.  pandoc's gfm reader
-- keeps raw HTML even with -raw_html, so this filter does it.
--
-- It also takes out the <!--endquote--> lines that Emacs inserts where
-- a quote ends (gm/bagatelle-notmuch-pandoc--end-quotes): pandoc read
-- them as an HTML comment, or as code inside a code block.

-- An image stops the send, with an error.  A remote image would be
-- fetched by the reader (a tracker), and a local path would be read
-- and attached by mml.el (mml-expand-html-into-multipart-related).
-- Neither should happen without you seeing it.
function Image(el)
  error("an image in a message you send is refused: ![...](" .. el.src
        .. ").  Remove it, attach the file with C-c C-a, or send as plain"
        .. " text with C-c C-x h.", 0)
end

local function strip(s)
  return (s:gsub("[> \t]*<!%-%-endquote%-%->\n?", ""))
end

function CodeBlock(el)
  el.text = strip(el.text)
  return el
end

local function lines(text)
  local inlines = {}
  for line in (text .. "\n"):gmatch("(.-)\n") do
    if #inlines > 0 then
      table.insert(inlines, pandoc.LineBreak())
    end
    table.insert(inlines, pandoc.Str(line))
  end
  return inlines
end

function RawInline(el)
  if el.format == "html" then
    local text = strip(el.text)
    if text == "" then
      return {}
    end
    return pandoc.Str(text)
  end
end

function RawBlock(el)
  if el.format == "html" then
    local text = strip(el.text):gsub("\n$", "")
    if text == "" then
      return {}
    end
    return pandoc.Para(lines(text))
  end
end
