--- `:checkhealth config` — reports external binaries, skipped language stacks,
--- and active LSP choices.

local env = require("config.env")

local M = {}

local CATEGORIES = {
  { id = "core", title = "Core CLI Tools", missing_level = "warn" },
  { id = "tool", title = "Optional CLI Integrations", missing_level = "info" },
  { id = "lang", title = "Language Toolchains & Binaries", missing_level = "info" },
}

local function sorted_entries(category)
  local list = {}
  for name, entry in pairs(env.ENTRIES) do
    if entry.category == category then
      list[#list + 1] = { name = name, entry = entry }
    end
  end
  table.sort(list, function(a, b)
    return a.name < b.name
  end)
  return list
end

function M.check()
  env.clear_cache()

  for _, cat in ipairs(CATEGORIES) do
    vim.health.start(cat.title)
    for _, item in ipairs(sorted_entries(cat.id)) do
      local ok, missing = env.check(item.name)
      local entry = item.entry
      if ok then
        local path = env.bin(item.name)
        vim.health.ok(("%s%s"):format(entry.label, path and (" (" .. path .. ")") or ""))
      else
        local msg = ("%s missing (%s) — %s"):format(entry.label, table.concat(missing, ", "), entry.effect)
        if cat.missing_level == "warn" then
          vim.health.warn(msg, entry.hint)
        else
          vim.health.info(msg .. (entry.hint and (". " .. entry.hint) or ""))
        end
      end
    end
  end

  vim.health.start("Active LSP Selections")
  vim.health.info("Lua LSP: " .. (vim.g.lua_lsp or "emmylua_ls") .. " (override with vim.g.lua_lsp)")
  vim.health.info("Python LSP: " .. (vim.g.python_lsp or "ty") .. " (override with vim.g.python_lsp)")
  vim.health.info("TypeScript LSP: " .. (vim.g.ts_lsp or "vtsls") .. " (override with vim.g.ts_lsp)")
  vim.health.info("Ruby LSP: " .. (vim.g.ruby_lsp or "ruby_lsp") .. " (override with vim.g.ruby_lsp)")
end

return M
