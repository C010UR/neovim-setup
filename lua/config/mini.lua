local M = {}

function M.ai_buffer(ai_type)
  local start_line, end_line = 1, vim.fn.line("$")
  if ai_type == "i" then
    local first_nonblank = vim.fn.nextnonblank(start_line)
    local last_nonblank = vim.fn.prevnonblank(end_line)
    if first_nonblank == 0 or last_nonblank == 0 then
      return { from = { line = start_line, col = 1 } }
    end
    start_line, end_line = first_nonblank, last_nonblank
  end

  local to_col = math.max(vim.fn.getline(end_line):len(), 1)
  return { from = { line = start_line, col = 1 }, to = { line = end_line, col = to_col } }
end

function M.ai_whichkey(opts)
  local objects = {
    { " ", desc = "Whitespace" },
    { '"', desc = '" String' },
    { "'", desc = "' String" },
    { "(", desc = "() Block" },
    { ")", desc = "() Block (with ws)" },
    { "<", desc = "<> Block" },
    { ">", desc = "<> Block (with ws)" },
    { "?", desc = "User Prompt" },
    { "U", desc = "Call (no dot)" },
    { "[", desc = "[] Block" },
    { "]", desc = "[] Block (with ws)" },
    { "_", desc = "Underscore" },
    { "`", desc = "` String" },
    { "a", desc = "Argument" },
    { "b", desc = "Block" },
    { "c", desc = "Class" },
    { "d", desc = "Digits" },
    { "e", desc = "Word (CamelCase / snake_case)" },
    { "f", desc = "Function" },
    { "g", desc = "Entire File" },
    { "i", desc = "Indent" },
    { "o", desc = "Block / Condition / Loop" },
    { "q", desc = "Quote" },
    { "t", desc = "Tag" },
    { "u", desc = "Call" },
    { "{", desc = "{} Block" },
    { "}", desc = "{} Block (with ws)" },
  }

  local ret = { mode = { "o", "x" } }
  local mappings = vim.tbl_extend("force", {}, {
    around = "a",
    inside = "i",
    around_next = "an",
    inside_next = "in",
    around_last = "al",
    inside_last = "il",
  }, opts.mappings or {})
  mappings.goto_left = nil
  mappings.goto_right = nil

  for name, prefix in pairs(mappings) do
    name = name:gsub("^around_", ""):gsub("^inside_", "")
    ret[#ret + 1] = { prefix, group = name }
    for _, obj in ipairs(objects) do
      ret[#ret + 1] = { prefix .. obj[1], desc = obj.desc }
    end
  end

  require("which-key").add(ret, { notify = false })
end

function M.pairs(opts)
  if package.loaded["snacks"] then
    Snacks.toggle({
      name = "Auto Pairs",
      get = function()
        return not vim.g.minipairs_disable
      end,
      set = function(state)
        vim.g.minipairs_disable = not state
      end,
    }):map("<leader>up")
  end

  local pairs = require("mini.pairs")
  pairs.setup(opts)
  local open = pairs.open
  pairs.open = function(pair, neigh_pattern)
    if vim.fn.getcmdline() ~= "" then
      return open(pair, neigh_pattern)
    end
    local left = pair:sub(1, 1)
    local right = pair:sub(2, 2)
    local line = vim.api.nvim_get_current_line()
    local cursor = vim.api.nvim_win_get_cursor(0)
    local next_char = line:sub(cursor[2] + 1, cursor[2] + 1)
    local before = line:sub(1, cursor[2])

    if opts.markdown and left == "`" and vim.bo.filetype == "markdown" and before:match("^%s*``") then
      return "`\n```" .. vim.api.nvim_replace_termcodes("<up>", true, true, true)
    end
    if opts.skip_next and next_char ~= "" and next_char:match(opts.skip_next) then
      return left
    end
    if opts.skip_ts and #opts.skip_ts > 0 then
      local ok, captures = pcall(vim.treesitter.get_captures, 0, {
        cursor[1] - 1,
        math.max(cursor[2] - 1, 0),
      })
      for _, capture in ipairs(ok and captures or {}) do
        if vim.tbl_contains(opts.skip_ts, capture.capture) then
          return left
        end
      end
    end
    if opts.skip_unbalanced and next_char == right and right ~= left then
      local _, count_open = line:gsub(vim.pesc(left), "")
      local _, count_close = line:gsub(vim.pesc(right), "")
      if count_close > count_open then
        return left
      end
    end
    return open(pair, neigh_pattern)
  end
end

return M
