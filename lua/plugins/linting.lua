local env = require("config.env")

return {
  {
    "mfussenegger/nvim-lint",
    event = { "BufReadPre", "BufNewFile" },
    opts = {
      events = { "BufWritePost", "BufReadPost", "InsertLeave" },
      linters_by_ft = env.has("fish") and {
        fish = { "fish" },
      } or {},
    },
    config = function(_, opts)
      local lint = require("lint")
      lint.linters_by_ft = opts.linters_by_ft

      local timer = vim.uv.new_timer()
      local function debounce(ms, fn)
        return function()
          timer:start(ms, 0, function()
            timer:stop()
            vim.schedule(fn)
          end)
        end
      end

      vim.api.nvim_create_autocmd(opts.events, {
        group = vim.api.nvim_create_augroup("config_nvim_lint", { clear = true }),
        callback = debounce(100, function()
          lint.try_lint()
        end),
      })
    end,
  },
}
