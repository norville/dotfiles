-- chezlight.nvim — filetype detection and highlighting for chezmoi source files.
-- Works in any dir with a .chezmoiroot (the chezmoi clone and other checkouts alike):
-- resolves each source file to its target name (dot_zshrc.tmpl → .zshrc → zsh) and gives
-- templates the compound filetype `<base>.chezmoitmpl`, which bashls, conform and
-- indent-audit rely on. Templates are highlighted with the gotmpl treesitter parser, with
-- the base language injected into the text around the directives (parsers in lang.lua).
--
-- Installed over ssh from Codeberg. Terminals have no key of their own: accept Codeberg's
-- host key once (`ssh -T git@codeberg.org`, agent forwarded), and lazy.nvim can update it
-- only while an agent is forwarded.
return {
  {
    "norville/chezlight.nvim",
    url = "ssh://git@codeberg.org/norville/chezlight.nvim.git",
    lazy = false, -- must be set up before the first file is detected
    init = function()
      -- Target names Neovim doesn't know (chezlight resolves templates by target path)
      vim.filetype.add({
        filename = { brewfile = "ruby" }, -- Homebrew bundle (dot_config/homebrew/brewfile.tmpl)
        pattern = { [".*/%.config/zed/.*%.json"] = "jsonc" }, -- Zed settings/keymap have comments
      })
    end,
    opts = { palette = "tokyonight" },
  },
}
