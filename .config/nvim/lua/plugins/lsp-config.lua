return {
  -- 1. Mason (Manages external tools like pyright, gopls)
  {
    "williamboman/mason.nvim",
    lazy = false,
    config = function()
      require("mason").setup()
    end,
  },
  {
    "williamboman/mason-lspconfig.nvim",
    lazy = false,
    opts = {
      automatic_enable = false, -- servers are enabled explicitly in the nvim-lspconfig spec below
      ensure_installed = {
        "lua_ls",
        "gopls",
        "pyright",
        "rust_analyzer",
        "bashls",
        "ts_ls", -- JavaScript/TypeScript
      },
    },
  },

  -- 2. Blink.cmp (The new, faster completion engine)
  -- Replaces nvim-cmp, LuaSnip, cmp-buffer, etc.
  -- 3. LSP Config (Connects servers to Neovim)
  -- return 
{
  "saghen/blink.cmp",
    dependencies = {
      "rafamadriz/friendly-snippets",
      "echasnovski/mini.icons",
      "onsails/lspkind-nvim",
    },
    event = "VeryLazy",
    version = "*",
    opts = {
      enabled = function()
        return not vim.tbl_contains({ "oil" }, vim.bo.filetype)
      end,
      keymap = {
        preset = "enter",
        ["<C-h>"] = {
          function(cmp)
            cmp.show_documentation()
          end,
        },
        ["<tab>"] = {},
      },
      signature = { enabled = false },
      appearance = {
        -- use_nvim_cmp_as_default = true,
        nerd_font_variant = "mono",
      },
      sources = {
        default = { "lsp", "path", "snippets", "buffer" },
      },

      cmdline = {
        keymap = {
          ["<Tab>"] = { "show", "select_next" },
          ["<S-Tab>"] = { "select_prev" },
          ["<cr>"] = { "select_and_accept", "fallback" },
          ["<space>"] = { "select_and_accept", "fallback" },
          ["<right>"] = { "select_and_accept", "fallback" },
          ["<down>"] = { "select_next", "fallback" },
          ["<up>"] = { "select_prev", "fallback" },
          ["<esc>"] = {
            "cancel",
            function()
              vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<C-c>", true, false, true), "n", true)
            end,
          },
        },

        sources = function()
          local type = vim.fn.getcmdtype()
          -- Search forward and backward
          if type == "/" or type == "?" then
            return {}
          end
          -- Commands
          if type == ":" or type == "@" then
            return { "cmdline", "path" }
          end
          return {}
        end,
        completion = { ghost_text = { enabled = false } },
      },

      completion = {
        trigger = {
          show_on_trigger_character = true,
        },
        documentation = {
          auto_show = true,
          auto_show_delay_ms = 200,
          window = {
            border = "rounded",
            winhighlight = "Normal:Normal,FloatBorder:FloatBorder,CursorLine:BlinkCmpDocCursorLine,Search:None",
          },
        },
        list = {
          selection = {
            auto_insert = false,
          },
        },
        menu = {
          border = "rounded",
          draw = {
            gap = 2,
            components = {
              kind_icon = {
                ellipsis = false,
                highlight = function(ctx)
                  local _, hl, _ = require("mini.icons").get("lsp", ctx.kind)
                  return hl
                end,
                text = function(ctx)
                  local icon = require("lspkind").symbolic(ctx.kind, { mode = "symbol" })
                  return icon .. ctx.icon_gap
                end,
              },
            },
          },
          winhighlight = "Normal:Normal,FloatBorder:FloatBorder,CursorLine:BlinkCmpMenuSelection,Search:None",
        },
      },
    },
    opts_extend = { "sources.default" },
  },
  {
    "neovim/nvim-lspconfig",
    dependencies = { "saghen/blink.cmp" },
    config = function()
      -- Neovim 0.11+ native LSP config; nvim-lspconfig supplies the per-server defaults.
      vim.lsp.config("*", {
        capabilities = require("blink.cmp").get_lsp_capabilities(),
      })

      vim.lsp.config("lua_ls", {
        settings = {
          Lua = {
            runtime = { version = "LuaJIT" },
            diagnostics = { globals = { "vim" } },
            -- Give lua_ls the Neovim runtime so hover/completion know vim.api, vim.fn, ...
            workspace = {
              checkThirdParty = false,
              library = { vim.env.VIMRUNTIME, "${3rd}/luv/library" },
            },
          },
        },
      })

      -- Rust: lint with clippy instead of plain `cargo check`
      vim.lsp.config("rust_analyzer", {
        settings = {
          ["rust-analyzer"] = {
            check = { command = "clippy" },
          },
        },
      })

      -- Swift: sourcekit-lsp from the active Xcode toolchain. Keep nvim-lspconfig's
      -- root detection, but fall back to the file's directory for loose files.
      local sourcekit = vim.lsp.config.sourcekit or {}
      local default_root_dir = sourcekit.root_dir
      vim.lsp.config("sourcekit", {
        cmd = { vim.trim(vim.fn.system("xcrun -f sourcekit-lsp")) },
        root_dir = function(bufnr, on_dir)
          local resolved
          if default_root_dir then
            default_root_dir(bufnr, function(root) resolved = root end)
          end
          on_dir(resolved or vim.fs.dirname(vim.api.nvim_buf_get_name(bufnr)))
        end,
      })

      vim.lsp.enable({ "lua_ls", "gopls", "pyright", "rust_analyzer", "ts_ls", "bashls", "sourcekit" })

      -- Keymaps, set per buffer when a server attaches
      vim.api.nvim_create_autocmd("LspAttach", {
        group = vim.api.nvim_create_augroup("UserLspKeymaps", { clear = true }),
        callback = function(args)
          local function map(mode, lhs, rhs, desc)
            vim.keymap.set(mode, lhs, rhs, { buffer = args.buf, silent = true, desc = desc })
          end
          map("n", "<leader>d", vim.diagnostic.open_float, "Show line diagnostics")
          map("n", "K", vim.lsp.buf.hover, "Show documentation (Hover)")
          -- Compact docs window; press <leader>k again to jump into it (scroll, copy), q/<Esc> closes it
          map("n", "<leader>k", function()
            vim.lsp.buf.hover({ max_width = 110, max_height = 30, border = "rounded" })
          end, "Show documentation (small window)")
          map("n", "gd", "<cmd>Telescope lsp_definitions trim_text=true<cr>", "Go to Definition")
          map({ "n", "v" }, "<leader>ca", vim.lsp.buf.code_action, "Code Actions")
          map("n", "<leader>rn", vim.lsp.buf.rename, "Rename")
        end,
      })
    end,
  },
}
