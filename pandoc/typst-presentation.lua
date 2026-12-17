-- typst-slides.lua
-- Usage:
--   pandoc deck.md -t typst-slides.lua -M header=template.typ -o deck.typ

local stringify = pandoc.utils.stringify

-- Escape quotes and backslashes for Typst string literals
local function esc(s)
  if not s then return "" end
  return tostring(s):gsub("\\", "\\\\"):gsub('"', '\\"')
end

-- Pure-Lua Base64 encoder (no external dependencies)
local b64chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function base64_encode(data)
  return ((data:gsub(".", function(x)
    local r, b = "", x:byte()
    for i = 8, 1, -1 do r = r .. (b % 2 ^ i - b % 2 ^ (i - 1) > 0 and "1" or "0") end
    return r
  end) .. "0000"):gsub("%d%d%d?%d?%d?%d?", function(x)
    if #x < 6 then return "" end
    local c = 0
    for i = 1, 6 do c = c + (x:sub(i, i) == "1" and 2 ^ (6 - i) or 0) end
    return b64chars:sub(c + 1, c + 1)
  end) .. ({ "", "==", "=" })[#data % 3 + 1])
end

-- Pure-Typst Base64 decoder (emitted only when at least one image is embedded)
local TYPST_B64_HELPER = [[
#let _b64_decode(s) = {
  let alpha = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
  let out = ()
  let buf = 0
  let bits = 0
  for ch in s.clusters() {
    if ch == "=" { break }
    let idx = alpha.position(ch)
    if idx != none {
      buf = buf.bit-lshift(6) + idx
      bits += 6
      if bits >= 8 {
        bits -= 8
        out.push(buf.bit-rshift(bits).bit-and(0xff))
      }
    }
  }
  bytes(out)
}
#let embedded_png(b64, width: auto, height: auto) = image(_b64_decode(b64), format: "png", width: width, height: height)
]]

local has_embedded_image = false

-- Check if a Div/block has a specific CSS/Pandoc class
local function has_class(el, target)
  if not el.classes then return false end
  for _, c in ipairs(el.classes) do
    if c == target then return true end
  end
  return false
end

-- Convert a PNG image path to an embedded #embedded_png(...) call
local function render_image(img)
  local src = img.src or ""
  local is_png = src:lower():match("%.png$") ~= nil
  if is_png then
    local f = io.open(src, "rb")
    if f then
      local raw = f:read("*a")
      f:close()
      has_embedded_image = true
      local b64 = base64_encode(raw)
      local args = { '"' .. b64 .. '"' }
      if img.attributes and img.attributes.width then
        table.insert(args, "width: " .. img.attributes.width)
      end
      if img.attributes and img.attributes.height then
        table.insert(args, "height: " .. img.attributes.height)
      end
      return "#embedded_png(" .. table.concat(args, ", ") .. ")"
    end
  end
  -- Fallback to Pandoc's default Typst image output if file isn't a local PNG
  local doc = pandoc.Pandoc({ pandoc.Para({ img }) })
  return (pandoc.write(doc, "typst"):gsub("%s+$", ""))
end

-- Convert a list of Pandoc blocks into clean Typst code
local function to_typst(blocks)
  if not blocks or #blocks == 0 then return "" end
  local parts = {}
  for _, b in ipairs(blocks) do
    if b.t == "CodeBlock" then
      local lang = (b.classes and b.classes[1]) or ""
      table.insert(parts, "```" .. lang .. "\n" .. b.text .. "\n```")
    elseif b.t == "Para" and #b.content == 1 and b.content[1].t == "Image" then
      table.insert(parts, render_image(b.content[1]))
    elseif b.t == "Figure" then
      -- Unwrap figure images so PNGs are still embedded
      local inner = {}
      for _, fb in ipairs(b.content) do
        if fb.t == "Plain" or fb.t == "Para" then
          for _, inl in ipairs(fb.content) do
            if inl.t == "Image" then
              table.insert(inner, render_image(inl))
            else
              local doc = pandoc.Pandoc({ fb })
              table.insert(inner, (pandoc.write(doc, "typst"):gsub("%s+$", "")))
              break
            end
          end
        end
      end
      table.insert(parts, table.concat(inner, "\n"))
    else
      local doc = pandoc.Pandoc({ b })
      table.insert(parts, (pandoc.write(doc, "typst"):gsub("%s+$", "")))
    end
  end
  return table.concat(parts, "\n\n")
end

-- Extract column contents if a slide's blocks contain a `::: columns` Div
local function extract_columns(blocks)
  for _, b in ipairs(blocks) do
    if b.t == "Div" and has_class(b, "columns") then
      local cols = {}
      for _, child in ipairs(b.content) do
        if child.t == "Div" and has_class(child, "column") then
          table.insert(cols, to_typst(child.content))
        end
      end
      if #cols > 0 then
        return cols
      end
    end
  end
  return nil
end

function Writer(doc, opts)
  local meta = doc.meta
  local body_out = {}

  local function meta_str(key, default)
    if meta[key] then
      return esc(stringify(meta[key]))
    end
    return default or ""
  end

  local title        = meta_str("title", "Untitled Presentation")
  local subtitle     = meta_str("subtitle", "")
  local author       = meta_str("author", "")
  local date         = meta_str("date", "")
  local confidential = meta_str("confidential", "")
  local header_path  = meta_str("header", "")
  local toc_enabled  = meta.toc and (meta.toc == true or stringify(meta.toc) == "true")

  -- 1. Build #title_slide from metadata
  local ts_args = {
    'title: "' .. title .. '"',
    'subtitle: "' .. subtitle .. '"',
    'author: "' .. author .. '"',
    'confidential: "' .. confidential .. '"',
  }
  if date ~= "" then
    table.insert(ts_args, 'date: "' .. date .. '"')
  end
  table.insert(body_out, "#title_slide(" .. table.concat(ts_args, ", ") .. ")")
  table.insert(body_out, "")

  -- 2. Group blocks into sections (#) and slides (##)
  local agenda_topics = {}
  local slides = {}
  local current_slide = nil

  local function flush_slide()
    if current_slide then
      table.insert(slides, current_slide)
      current_slide = nil
    end
  end

  for _, block in ipairs(doc.blocks) do
    if block.t == "Header" and block.level == 1 then
      flush_slide()
      local h_text = stringify(block.content)
      table.insert(agenda_topics, h_text)
      current_slide = {
        kind = "divider",
        title = h_text,
        subtitle = block.attributes["subtitle"] or "",
        confidential = block.attributes["confidential"] or confidential,
        blocks = {}
      }
    elseif block.t == "Header" and block.level == 2 then
      flush_slide()
      local h_text = stringify(block.content)
      current_slide = {
        kind = "main",
        title = h_text,
        subtitle = block.attributes["subtitle"] or "",
        confidential = block.attributes["confidential"] or confidential,
        blocks = {}
      }
    else
      if not current_slide then
        current_slide = {
          kind = "main",
          title = "",
          subtitle = "",
          confidential = confidential,
          blocks = {}
        }
      end
      table.insert(current_slide.blocks, block)
    end
  end
  flush_slide()

  -- 3. Auto-generate #agenda_slide if toc: true
  if toc_enabled and #agenda_topics > 0 then
    local topic_items = {}
    for _, t in ipairs(agenda_topics) do
      table.insert(topic_items, '"' .. esc(t) .. '"')
    end
    local topics_str = table.concat(topic_items, ", ")
    if #topic_items == 1 then
      topics_str = topics_str .. ","
    end
    table.insert(body_out, '#agenda_slide(topics: (' .. topics_str .. '), confidential: "' .. confidential .. '")[]')
    table.insert(body_out, "")
  end

  -- 4. Emit divider_slide (#), columns_slide (## with ::: columns), or main_slide (##)
  for _, s in ipairs(slides) do
    if s.kind == "divider" then
      local body = to_typst(s.blocks)
      table.insert(body_out, '#divider_slide(title: "' .. esc(s.title) .. '", subtitle: "' .. esc(s.subtitle) .. '", confidential: "' .. esc(s.confidential) .. '")[')
      if body ~= "" then table.insert(body_out, body) end
      table.insert(body_out, "]")
    else
      local cols = extract_columns(s.blocks)
      if cols then
        table.insert(body_out, '#columns_slide(title: "' .. esc(s.title) .. '", subtitle: "' .. esc(s.subtitle) .. '", confidential: "' .. esc(s.confidential) .. '")')
        -- Attach each column as a positional content block: [col1][col2][col3]...
        local col_blocks = {}
        for _, c in ipairs(cols) do
          table.insert(col_blocks, "[\n" .. c .. "\n]")
        end
        body_out[#body_out] = body_out[#body_out] .. table.concat(col_blocks, "")
      else
        local body = to_typst(s.blocks)
        table.insert(body_out, '#main_slide(title: "' .. esc(s.title) .. '", subtitle: "' .. esc(s.subtitle) .. '", confidential: "' .. esc(s.confidential) .. '")[')
        if body ~= "" then table.insert(body_out, body) end
        table.insert(body_out, "]")
      end
    end
    table.insert(body_out, "")
  end

  -- 5. Always append #thankyou_slide
  local followup_items = {}
  if meta.followup then
    for _, item in ipairs(meta.followup) do
      table.insert(followup_items, '"' .. esc(stringify(item)) .. '"')
    end
  else
    followup_items = { '"Share presentation"', '"Review action items"' }
  end
  local followup_str = table.concat(followup_items, ", ")
  if #followup_items == 1 then
    followup_str = followup_str .. ","
  end
  local contact = meta_str("contact", "")
  table.insert(body_out, '#thankyou_slide(followup: (' .. followup_str .. '), confidential: "' .. confidential .. '")[' .. contact .. ']')

  -- Assemble final output: Header file + (optional) b64 helper + slides
  local final_out = {}
  if header_path ~= "" then
    local f = io.open(header_path, "r")
    if f then
      table.insert(final_out, f:read("*a"))
      table.insert(final_out, "")
      f:close()
    end
  end

  if has_embedded_image then
    table.insert(final_out, TYPST_B64_HELPER)
    table.insert(final_out, "")
  end

  table.insert(final_out, table.concat(body_out, "\n"))
  return table.concat(final_out, "\n") .. "\n"
end
