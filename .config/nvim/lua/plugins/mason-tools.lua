-- Installs formatters/linters through Mason so a fresh machine gets the same tools.
-- (LSP servers are handled by mason-lspconfig in lsp-config.lua. swiftformat/swiftlint,
-- rustfmt/clippy and rubocop/erb_lint come from brew/rustup/gem, not Mason.)
return {
  "WhoIsSethDaniel/mason-tool-installer.nvim",
  dependencies = { "williamboman/mason.nvim" },
  lazy = false, -- its start-up check hooks VimEnter, so it must not be lazy-loaded
  opts = {
    ensure_installed = {
      "stylua",
      "prettier",
      "eslint_d",
      "ruff",
      "gofumpt",
      "goimports-reviser",
      "golangci-lint",
    },
    auto_update = false,
    run_on_start = true,
  },
}
