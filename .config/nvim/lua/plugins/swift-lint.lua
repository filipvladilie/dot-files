return {
  "mfussenegger/nvim-lint",
  event = { "BufReadPre", "BufNewFile" },
  config = function()
    local lint = require("lint")

    lint.linters_by_ft = {
      swift = { "swiftlint" },
      go = { "golangcilint" },
      python = { "ruff" },
      javascript = { "eslint_d" },
      javascriptreact = { "eslint_d" },
      typescript = { "eslint_d" },
      typescriptreact = { "eslint_d" },
    }

    -- eslint_d errors out when a project has no ESLint setup, so only lint JS/TS when a config exists
    local eslint_filetypes = { javascript = true, javascriptreact = true, typescript = true, typescriptreact = true }
    local eslint_configs = {
      "eslint.config.js", "eslint.config.mjs", "eslint.config.cjs",
      "eslint.config.ts", "eslint.config.mts", "eslint.config.cts",
      ".eslintrc", ".eslintrc.js", ".eslintrc.cjs", ".eslintrc.json", ".eslintrc.yaml", ".eslintrc.yml",
    }
    local function has_eslint_config(bufnr)
      local dir = vim.fs.dirname(vim.api.nvim_buf_get_name(bufnr))
      return vim.fs.find(eslint_configs, { upward = true, path = dir })[1] ~= nil
    end

    local lint_augroup = vim.api.nvim_create_augroup("lint", { clear = true })

    vim.api.nvim_create_autocmd({ "BufWritePost", "BufReadPost", "InsertLeave", "TextChanged" }, {
      group = lint_augroup,
      callback = function(args)
        -- golangci-lint is slow: only run it when the file is saved
        if vim.bo[args.buf].filetype == "go" and args.event ~= "BufWritePost" then
          return
        end
        if eslint_filetypes[vim.bo[args.buf].filetype] and not has_eslint_config(args.buf) then
          return
        end
        if not vim.endswith(vim.fn.bufname(), "swiftinterface") then
          require("lint").try_lint()
        end
      end,
    })

    vim.keymap.set("n", "<leader>ml", function()
      require("lint").try_lint()
    end, { desc = "Lint file" })
  end,
}
