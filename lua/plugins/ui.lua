local buffers = require("config.buffers")
local icons = require("config.icons")

-- bufferline 4.9.1 still calls the deprecated vim.F.if_nil while setting
-- highlights. Route those calls through vim.nonnil until upstream drops it.
local function shim_bufferline_if_nil()
  if not vim.nonnil then
    return
  end
  local ok, highlights = pcall(require, "bufferline.highlights")
  if not ok or not highlights or highlights._config_if_nil_shim then
    return
  end
  local set = highlights.set
  highlights.set = function(name, opts)
    local if_nil = vim.F.if_nil
    vim.F.if_nil = vim.nonnil
    local set_ok, result = pcall(set, name, opts)
    vim.F.if_nil = if_nil
    if not set_ok then
      error(result)
    end
    return result
  end
  highlights._config_if_nil_shim = true
end

return {
  {
    "akinsho/bufferline.nvim",
    lazy = false,
    keys = {
      { "<leader>bp", "<Cmd>BufferLineTogglePin<CR>", desc = "Toggle Buffer Pin" },
      { "<leader>bP", "<Cmd>BufferLineGroupClose ungrouped<CR>", desc = "Close Non-Pinned Buffers" },
      { "<leader>br", "<Cmd>BufferLineCloseRight<CR>", desc = "Close Buffers to the Right" },
      { "<leader>bl", "<Cmd>BufferLineCloseLeft<CR>", desc = "Close Buffers to the Left" },
      { "[B", "<cmd>BufferLineMovePrev<cr>", desc = "Move Buffer Left" },
      { "]B", "<cmd>BufferLineMoveNext<cr>", desc = "Move Buffer Right" },
      { "<leader>bj", "<cmd>BufferLinePick<cr>", desc = "Pick Buffer" },
    },
    opts = {
      options = {
        close_command = function(n)
          buffers.close(n)
        end,
        right_mouse_command = function(n)
          buffers.close(n)
        end,
        diagnostics = "nvim_lsp",
        always_show_bufferline = false,
        name_formatter = function(buf)
          return require("config.tmp").bufferline_name(buf)
        end,
        diagnostics_indicator = function(_, _, diag)
          local ret = (diag.error and icons.diagnostics.Error .. diag.error .. " " or "")
            .. (diag.warning and icons.diagnostics.Warn .. diag.warning or "")
          return vim.trim(ret)
        end,
        offsets = {
          { filetype = "neo-tree", text = "Neo-tree", highlight = "Directory", text_align = "left" },
          { filetype = "snacks_layout_box" },
        },
        get_element_icon = function(opts)
          return icons.ft[opts.filetype]
        end,
      },
    },
    config = function(_, opts)
      shim_bufferline_if_nil()
      require("bufferline").setup(opts)
      vim.api.nvim_create_autocmd({ "BufAdd", "BufDelete" }, {
        callback = function()
          vim.schedule(function()
            if type(_G.nvim_bufferline) == "function" then
              pcall(_G.nvim_bufferline)
            end
          end)
        end,
      })
    end,
  },
  {
    "SmiteshP/nvim-navic",
    init = function()
      vim.g.statusline_laststatus = vim.o.laststatus
      if vim.fn.argc(-1) > 0 then
        vim.o.statusline = " "
      else
        vim.o.laststatus = 0
      end
    end,
    config = function()
      vim.o.laststatus = vim.g.statusline_laststatus
      require("config.statusline").setup()
    end,
  },
  {
    "nvim-mini/mini.icons",
    opts = {
      file = {
        [".keep"] = { glyph = "󰊢", hl = "MiniIconsGrey" },
        ["devcontainer.json"] = { glyph = "", hl = "MiniIconsAzure" },
      },
      filetype = {
        dotenv = { glyph = "", hl = "MiniIconsYellow" },
      },
    },
    init = function()
      package.preload["nvim-web-devicons"] = function()
        require("mini.icons").mock_nvim_web_devicons()
        return package.loaded["nvim-web-devicons"]
      end
    end,
  },
  {
    "nvim-mini/mini.indentscope",
    version = false,
    opts = function()
      return {
        symbol = "│",
        options = { try_as_border = true },
        draw = {
          animation = require("mini.indentscope").gen_animation.none(),
        },
      }
    end,
    init = function()
      vim.api.nvim_create_autocmd("FileType", {
        pattern = {
          "alpha",
          "dashboard",
          "fzf",
          "help",
          "lazy",
          "mason",
          "neo-tree",
          "notify",
          "sidekick_terminal",
          "snacks_dashboard",
          "snacks_notif",
          "snacks_terminal",
          "snacks_win",
          "toggleterm",
        },
        callback = function()
          vim.b.miniindentscope_disable = true
        end,
      })
      vim.api.nvim_create_autocmd("User", {
        pattern = "SnacksDashboardOpened",
        callback = function(data)
          vim.b[data.buf].miniindentscope_disable = true
        end,
      })
    end,
  },
  {
    "snacks.nvim",
    opts = {
      indent = {
        scope = { enabled = false },
      },
    },
  },
}
