-- Some servers (e.g. the Lean 4 server) send `"kind": null` in their
-- `workspace/didChangeWatchedFiles` registration. Neovim decodes JSON null as
-- `vim.NIL`, which is truthy, so the `w.kind or <default>` fallback in
-- runtime/lua/vim/lsp/_watchfiles.lua never kicks in and `bit.band(w.kind, ...)`
-- errors on every file save. Normalize it back to nil so the default applies.
local register_capability = vim.lsp.handlers["client/registerCapability"]
vim.lsp.handlers["client/registerCapability"] = function(err, res, ctx)
  for _, reg in ipairs(res.registrations or {}) do
    if reg.method == "workspace/didChangeWatchedFiles" then
      local opts = reg.registerOptions
      for _, watcher in ipairs(opts and opts.watchers or {}) do
        if watcher.kind == vim.NIL then
          watcher.kind = nil
        end
      end
    end
  end
  return register_capability(err, res, ctx)
end

local deno_markers = { "deno.json", "deno.jsonc" }

local function is_deno_project(bufnr)
  return vim.fs.root(bufnr, deno_markers) ~= nil
end

return {
  -- lang.rust extra は rustaceanvim が PATH の rust-analyzer (rustup 前提) を使う想定で
  -- mason から入れない。ここは rustup ではなく nix の rustc なので、本体は mason で入れる。
  -- rustaceanvim は lspconfig を通さないため mason-lspconfig ではなく mason 側に書く。
  {
    "mason-org/mason.nvim",
    opts = { ensure_installed = { "rust-analyzer" } },
  },
  {
    "mason-org/mason-lspconfig.nvim",
    opts = {
      ensure_installed = {
        "ruff",
        "tflint",
        "vtsls",
      },
    },
  },
  {
    "neovim/nvim-lspconfig",
    opts = {
      inlay_hints = {
        enabled = false,
      },
      diagnostics = {
        virtual_text = true,
        virtual_lines = false,
      },
      servers = {
        -- nil は flake.lock の input が store に無いと、開くたびに fetch するか聞いてくる。
        -- ホストの closure が参照しない input (Linux での nix-darwin など) は store に
        -- 入らないうえ、Renovate の lock maintenance で毎日 hash が変わるので、実質毎回聞かれる。
        -- true (聞かずに fetch) にしないのは、nil が `nix flake archive path:<root>` を打つから。
        -- path: は git の追跡に関係なく作業ツリーを丸ごと store に入れようとするので、
        -- gitignore で除外している `home/.config` の認証情報が world-readable な
        -- /nix/store に載る (`home/.ssh/agent/` の socket があるホストでは失敗するだけ)。
        -- autoEvalInputs が既定の false なら、input を使うのは NixOS options 補完の nixpkgs
        -- だけで、これは rebuild 後なら system closure 経由で store にある。
        nil_ls = {
          settings = {
            ["nil"] = {
              nix = { flake = { autoArchive = false } },
            },
          },
        },
        -- ty は mason では PyPI から入るので、mason が python3 で venv を作れないと入らない。
        -- NixOS のホストには project の外で使える python3 が無く、`cache` は $HOME で走るので
        -- 失敗する。aqua (aqua.yaml) で入れた単体のバイナリを PATH から使う。
        ty = { mason = false },
        vtsls = {
          root_dir = function(bufnr, on_dir)
            if is_deno_project(bufnr) then
              return
            end
            local root = vim.fs.root(bufnr, { "tsconfig.json", "package.json", "jsconfig.json" })
              or vim.fn.getcwd()
            on_dir(root)
          end,
        },
        denols = {
          root_dir = function(bufnr, on_dir)
            if not is_deno_project(bufnr) then
              return
            end
            local root = vim.fs.root(bufnr, deno_markers)
            if root then
              on_dir(root)
            end
          end,
        },
      },
    },
  },
}
