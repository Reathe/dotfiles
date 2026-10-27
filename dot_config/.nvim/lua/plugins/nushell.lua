return {
  {
    "stevearc/conform.nvim",
    dependencies = { "mason.nvim" },
    event = "VeryLazy",
    opts = {
      formatters_by_ft = {
        nu = { "nufmt" },
      },
      formatters = {
        nufmt = {
          -- nufmt looks for nufmt.nuon from nvim's cwd upward, which can be anywhere
          prepend_args = { "--config", vim.fn.expand("~/.config/nufmt/nufmt.nuon") },
        },
      },
    },
  },
}
