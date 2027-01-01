return {
  src = "https://github.com/dmtrKovalenko/fff.nvim",
  lazy = true,
  build = function()
    if vim.fn.executable("curl") == 0 and vim.fn.executable("cargo") == 0 then
      vim.notify(
        "fff.nvim: curl or cargo not found; skipping binary download (finder will fall back to snacks.picker)",
        vim.log.levels.WARN,
        { title = "fff.nvim" }
      )
      return
    end
    require("fff.download").download_or_build_binary()
  end,
  config = function(_, opts)
    require("fff").setup(opts)

    local function setup_fff_highlights()
      -- Match the snacks theming in plugins/theme.lua: follow the editor
      -- background (Normal) instead of NormalFloat's lighter "tool window" bg.
      local normal = vim.api.nvim_get_hl(0, { name = "Normal", link = false })
      local float_bg = normal.bg

      local function copy_hl(name, source, overrides)
        local hl = vim.api.nvim_get_hl(0, { name = source, link = false })
        local def = {
          fg = hl.fg,
          bg = hl.bg,
          bold = hl.bold,
          italic = hl.italic,
          underline = hl.underline,
        }
        vim.api.nvim_set_hl(0, name, vim.tbl_extend("force", def, overrides or {}))
      end

      copy_hl("FffTitle", "Title", { bg = float_bg })
      copy_hl("FffFileInfoSection", "Title", { bg = float_bg })

      local cl = vim.api.nvim_get_hl(0, { name = "CursorLine", link = false })
      local cursor_bg = cl.bg or vim.api.nvim_get_hl(0, { name = "PmenuSel", link = false }).bg
      copy_hl("FffCursor", "CursorLine", { bg = cursor_bg })
      copy_hl("FffSelectedActive", "PmenuSel", { bold = true })
      copy_hl("FffComment", "Comment", { bg = "NONE" })

      for _, suffix in ipairs({ "Staged", "Modified", "Deleted", "Renamed", "Untracked", "Ignored" }) do
        local base = vim.api.nvim_get_hl(0, { name = "FFFGitSign" .. suffix, link = false })
        vim.api.nvim_set_hl(0, "FffGitSign" .. suffix, { fg = base.fg, bg = float_bg })
        local sel = vim.api.nvim_get_hl(0, { name = "FFFGitSign" .. suffix .. "Selected", link = false })
        vim.api.nvim_set_hl(0, "FffGitSign" .. suffix .. "Selected", { fg = sel.fg, bg = cursor_bg })
      end
    end

    setup_fff_highlights()
    vim.api.nvim_create_autocmd("ColorScheme", {
      group = vim.api.nvim_create_augroup("config_fff_highlights", { clear = true }),
      callback = setup_fff_highlights,
    })
  end,
  opts = {
    max_results = 100,
    max_threads = 16,
    -- <a-t> mirrors fff's <C-q>: close the picker, fill the quickfix list and
    -- open the quickfix window. Applies to files and grep.
    keymaps = {
      send_to_quickfix = { "<C-q>", "<A-t>" },
    },
    layout = {
      height = 0.8,
      width = 0.8,
      prompt_position = "top",
      preview_position = "right",
      preview_size = 0.5,
      anchor = "center",
    },
    preview = {
      enabled = true,
      line_numbers = true,
    },
    hl = {
      normal = "Normal",
      title = "FffTitle",
      cursor = "FffCursor",
      selected_active = "FffSelectedActive",
      grep_line_number = "FffComment",
      file_info_section = "FffFileInfoSection",
      file_info_separator = "FloatBorder",
      file_info_label = "FffComment",
      winhl = "Normal:Normal,NormalNC:Normal,FloatBorder:FloatBorder,FloatTitle:FffTitle,SignColumn:Normal",
      git_sign_staged = "FffGitSignStaged",
      git_sign_modified = "FffGitSignModified",
      git_sign_deleted = "FffGitSignDeleted",
      git_sign_renamed = "FffGitSignRenamed",
      git_sign_untracked = "FffGitSignUntracked",
      git_sign_ignored = "FffGitSignIgnored",
      git_sign_staged_selected = "FffGitSignStagedSelected",
      git_sign_modified_selected = "FffGitSignModifiedSelected",
      git_sign_deleted_selected = "FffGitSignDeletedSelected",
      git_sign_renamed_selected = "FffGitSignRenamedSelected",
      git_sign_untracked_selected = "FffGitSignUntrackedSelected",
      git_sign_ignored_selected = "FffGitSignIgnoredSelected",
    },
    grep = {
      smart_case = true,
    },
    frecency = {
      enabled = true,
    },
    history = {
      enabled = true,
    },
  },
}
