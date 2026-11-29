-- Program Resume (OSC 7577): Rex などの端末が再起動したとき、この nvim を同じ buffer / window の
-- 状態で起こし直してもらう。端末には `nvim -S <この instance の session>` を報告し、端末側は
-- home/.config/rex/init.lua の resume.trust.nvim で、このディレクトリの session だけを信用する
-- (-S は Vim script を実行するので、どこの file でも通すわけにはいかない)。
-- 仕様: https://www.superlogical.com/rex/docs/build/program-resume
--
-- session は persistence.nvim (LazyVim 既定) のものを使わず、instance ごとに別に書く。
-- - persistence は終了時にしか書かないので、動いている途中で端末ごと落ちると戻す先が無い。
-- - persistence の file は cwd (+ branch) ごとに 1 つで、同じ repo を開いた pane 同士が同じ状態に戻る。
--
-- 仕様は報告する program に、子プロセスの環境から token を外すよう勧めているが、外さない。
-- nvim の server は自分の session で動き、pane を制御端末に持たない。そのため子 (job、:! や
-- :terminal の中のもの) は pane に書けず、この record を上書きできない。一方で :restart の
-- 新しい server はこの process の子として起きるので、token が無いと報告し直せない。
local token = vim.env.OSC7577_TOKEN
-- $NVIM があるのは別の nvim の :terminal の中から起きたとき。pane にいるのは外側の nvim なので報告しない。
-- git commit などの editor として起きた nvim はここでは分けない。shell 以外の下で動く program は
-- Rex が wrapped として信用せず、戻さない。
if not token or vim.env.NVIM then
  return
end

-- resume.trust.nvim の rex.match.under と同じ場所。
local dir = vim.fn.stdpath("state") .. "/resume"
-- 起動した shell の cwd。session の :cd で nvim の cwd が変わっても、端末が戻すのは起動した場所。
local launch_cwd = vim.uv.cwd()
local file
local tui_pid

local function save()
  -- mksession は v:this_session を書き換える。persistence で読み込んだ session を指したままにする。
  local this_session = vim.v.this_session
  local ok = pcall(vim.cmd.mksession, { file, bang = true })
  vim.v.this_session = this_session
  return ok
end

local function report()
  local argv = vim.tbl_map(vim.base64.encode, { "nvim", "-S", file })
  local body = ("pid=%d:time=%d:argv=%s:cwd=%s"):format(
    tui_pid,
    os.time(),
    table.concat(argv, ","),
    vim.base64.encode(launch_cwd)
  )
  -- server の stderr に書くと、別 process の TUI が書いている描画と混ざりうる。TUI に書かせる。
  vim.api.nvim_ui_send(("\27]7577;%s:mac=%s\27\\"):format(body, vim.fn.sha256(body .. ":" .. token)))
end

-- VimEnter では足りない。:restart で起きた server には、UI がまだ付いていない。
vim.api.nvim_create_autocmd("UIEnter", {
  callback = function()
    -- 端末の pty で動いているのは、nvim の server ではなく TUI の process。普段は server の親だが、
    -- :restart の後の server は親から外れている (systemd などに付け替わる) ので、TUI が client info に
    -- 載せる pid を使う。TUI 以外 (headless、GUI) は端末の pty にいないので報告しない。
    local client = vim.api.nvim_get_chan_info(vim.v.event.chan).client or {}
    if client.name ~= "nvim-tui" then
      return
    end
    tui_pid = client.attributes.pid
    vim.fn.mkdir(dir, "p")
    -- 端末が `nvim -S` で起こし直した instance は、同じ file を書き続ける。
    if vim.startswith(vim.v.this_session, dir .. "/") then
      file = vim.v.this_session
    else
      file = ("%s/%d-%d.vim"):format(dir, os.time(), vim.fn.getpid())
    end
    if not save() then
      return true
    end
    report()

    local group = vim.api.nvim_create_augroup("program_resume", {})
    -- 操作の切れ目ごとに書く。端末が SIGKILL などで落ちても、直前の切れ目までは戻る。
    vim.api.nvim_create_autocmd({ "CursorHold", "FocusLost" }, {
      group = group,
      callback = function()
        save()
      end,
    })
    vim.api.nvim_create_autocmd("VimLeavePre", {
      group = group,
      callback = function()
        -- :quit / :restart で本人が閉じたなら戻す必要は無い (:restart の新しい server は自分で報告する)。
        -- 端末が消えたときも v:exitreason は "quit" になるので、それでは分けられない。そのときは
        -- TUI が先に外れていて UI が残っていない。signal では v:dying が立つ。
        if vim.v.dying == 0 and #vim.api.nvim_list_uis() > 0 then
          os.remove(file)
        else
          save()
        end
      end,
    })

    -- pane ごと閉じられた instance の file は誰も消さない。動いている instance は CursorHold で
    -- 書き直すので、長く触られていない file は戻す相手がいないとみなして消す。
    local cutoff = os.time() - 30 * 24 * 60 * 60
    for name in vim.fs.dir(dir) do
      local path = dir .. "/" .. name
      local stat = vim.uv.fs_stat(path)
      if path ~= file and stat and stat.mtime.sec < cutoff then
        os.remove(path)
      end
    end
    return true
  end,
})
