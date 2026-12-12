return {
  "folke/which-key.nvim",
  event = "VeryLazy",
  opts = {
    preset = "modern",
    spec = {
      { "<leader>d", group = "debug / diagnostics" },
      { "<leader>x", group = "xcodebuild" },
      { "<leader>f", group = "find" },
      { "<leader>g", group = "go / format" },
      { "<leader>c", group = "code" },
      { "<leader>r", group = "refactor" },
    },
  },
  keys = {
    {
      "<leader>?",
      function() require("which-key").show({ global = false }) end,
      desc = "Buffer keymaps (which-key)",
    },
  },
}
