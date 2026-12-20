-- Options are automatically loaded before lazy.nvim startup
-- Default options that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/options.lua

-- Cursor 的な AI 補完は LazyVim の extras で組んでいる (lazyvim.json):
--   ai.copilot-native: Neovim 組み込みの inline completion で Copilot のゴーストテキストを出し、Tab で確定する
--   ai.sidekick: 編集後に Tab で次の修正箇所へ飛ぶ (Copilot の Next Edit Suggestions) のと、
--                Claude Code / Codex などの CLI を nvim 内で開いて選択範囲やファイルを渡す (<leader>a)

-- lang.python extra の型チェック LSP。既定の pyright ではなく ty にする。lint と format は
-- 同じ Astral の ruff が担っていて、ty は 1.0 (2026-12) で安定版になり、型の検査も
-- pyright より速い。extra は読み込み時にこの値を読むので、plugin の spec ではなくここに置く。
vim.g.lazyvim_python_lsp = "ty"

vim.api.nvim_create_user_command("CommandShiftF", function()
  require("conform").format({ async = true, lsp_format = "fallback" })
end, { range = true })
-- OSC 52 の copy(書き込み)は端末に一方的に送るだけなので動くが、
-- paste(読み出し)は端末にクリップボード内容を問い合わせて応答を待つ。
-- 多くのターミナル/マルチプレクサは OSC 52 の読み出し応答に
-- 対応しておらず、`unnamedplus` 経由の p が
--   "Waiting for OSC 52 response from the terminal..."
-- で固まる。そこで paste は端末に問い合わせず nvim 内部レジスタから返す。
-- (yank 内容は nvim 内で保持されるので nvim 内コピペは問題なし。
--  外部からの貼り付けはターミナル自身の Cmd+V を使う。)
local function paste_from_register()
  return {
    vim.fn.split(vim.fn.getreg(""), "\n"),
    vim.fn.getregtype(""),
  }
end
vim.g.clipboard = {
  name = "OSC52",
  copy = {
    ["+"] = require("vim.ui.clipboard.osc52").copy("+"),
    ["*"] = require("vim.ui.clipboard.osc52").copy("+"),
  },
  paste = {
    ["+"] = paste_from_register,
    ["*"] = paste_from_register,
  },
}

vim.opt.clipboard = "unnamedplus"

-- LazyVim は markdown / gitcommit などで spell を on にするが、spelllang が "en" だけだと
-- 日本語の連なりが丸ごと 1 語の誤綴りとして扱われ、ほぼ全行に波線が付く。
-- cjk は東アジアの文字だけを spell check から外すので、英単語の typo 検出は残る。
vim.opt.spelllang = { "en", "cjk" }

-- ステータスライン（一番下の行）を完全に非表示にする
vim.opt.showmode = false
vim.opt.laststatus = 0

-- コマンドラインの高さを0にする（noice.nvim がフローティングで表示する）
vim.opt.cmdheight = 0


-- winbar（ウィンドウ上部のファイル名表示）を非表示にする
vim.opt.winbar = ""

-- tabline（上部のバッファ/タブリスト）を非表示にする
vim.opt.showtabline = 0

