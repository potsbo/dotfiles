local function checked(value, err)
  assert(value, err)
  return value
end

local function terminal(cwd)
  return rex.layout.block({
    flavor = "com.superlogical.terminal.shell",
    options = { cwd = cwd },
  })
end

local function current_dir()
  local reported = checked(rex.block.call("com.superlogical.terminal", "pwd", {}))
  local cwd = reported.pwd
  if cwd and cwd:match("^file://") then
    cwd = cwd:match("^file://[^/]*(/.*)$")
    if cwd then
      cwd = cwd:gsub("%%(%x%x)", function(hex)
        return string.char(tonumber(hex, 16))
      end)
    end
  end
  if cwd and cwd:sub(1, 1) == "/" then
    return cwd
  end
  -- OSC 7 未対応のシェルでも、起動時の dir に戻らず現在の cwd を引き継ぐ。
  local process = checked(rex.block.call("com.superlogical.terminal", "process", {}))
  cwd = (process.foreground or {}).cwd or (process.child or {}).cwd
  assert(cwd and cwd:sub(1, 1) == "/", "Cannot determine the current pane directory")
  return cwd
end

rex.action({
  name = "cwd_split",
  title = "Split Pane in Current Directory",
  args = { direction = "string" },
  run = function(ctx, args)
    assert(args.direction == "right" or args.direction == "down", "Invalid split direction")
    return checked(rex.session.new_split({
      anchor_id = ctx.block_id,
      direction = args.direction == "right" and "horizontal" or "vertical",
      side = "after",
      focus = true,
      layout = terminal(current_dir()),
    }))
  end,
})

-- 起動中のアプリ (Claude Code など) を止めずに、手元の dir でシェルを重ねたい。
rex.action({
  name = "cwd_float",
  title = "New Floating Pane in Current Directory",
  run = function()
    return checked(rex.session.new_layer({
      bounds = { 0.05, 0.05, 0.9, 0.9 },
      focus = true,
      layout = terminal(current_dir()),
    }))
  end,
})

-- 入力を待っている pane を巡る (docs/keymap.md A11)。状態は Claude Code などが
-- OSC 7501 で報告したもの。blocked (許可・質問待ち) を done (返答を読む番) より先に、
-- 同じ状態の中では新しく待ち始めた順 (stack) に並べ、今の pane の次 (または前) へ移る。
local waiting_rank = { blocked = 1, done = 2 }

local function waiting_panes()
  local panes = {}
  for _, session in ipairs(checked(rex.call("session.list", {})).sessions or {}) do
    local blocks = checked(rex.call("session.list_blocks", { session_id = session.session_id }))
    for _, block in ipairs(blocks.blocks or {}) do
      if block.placement == "placed" and block.creator_name == "com.superlogical.terminal" then
        local status = rex.call("block.method", {
          session_id = session.session_id,
          block_id = block.block_id,
          method = "program_status",
        })
        local best
        for _, record in ipairs((status or {}).records or {}) do
          local rank = waiting_rank[record.state]
          if rank and (not best or rank < best.rank) then
            best = { rank = rank, updated_at = record.updated_at }
          end
        end
        if best then
          panes[#panes + 1] = {
            session_id = session.session_id,
            window_id = block.window_id,
            block_id = block.block_id,
            rank = best.rank,
            updated_at = best.updated_at,
          }
        end
      end
    end
  end
  table.sort(panes, function(a, b)
    if a.rank ~= b.rank then
      return a.rank < b.rank
    end
    if a.updated_at ~= b.updated_at then
      return a.updated_at > b.updated_at
    end
    return a.block_id < b.block_id
  end)
  return panes
end

rex.action({
  name = "move_session_to_end",
  title = "Move Session to End",
  run = function(ctx)
    -- before_session_id を省略すると、件数に関係なく末尾に移る。
    return checked(rex.call("session.move", { session_id = ctx.session_id }))
  end,
})

rex.action({
  name = "focus_waiting",
  title = "Focus Pane Waiting for Input",
  args = { direction = "string" },
  run = function(ctx, args)
    assert(args.direction == "next" or args.direction == "previous", "Invalid direction")
    local panes = waiting_panes()
    if #panes == 0 then
      return { focused = false }
    end
    -- 今の pane が並びに入っていればその隣、入っていなければ先頭。押すたびに巡る。
    local target = panes[1]
    for i, pane in ipairs(panes) do
      if pane.block_id == ctx.block_id then
        local step = args.direction == "next" and 1 or -1
        target = panes[(i - 1 + step) % #panes + 1]
        break
      end
    end
    if target.session_id ~= ctx.session_id then
      rex.invoke("session.select", { session_id = target.session_id, window_id = target.window_id })
    end
    checked(rex.call("session.focus_block", { session_id = target.session_id, block_id = target.block_id }))
    return { focused = true, block_id = target.block_id }
  end,
})

-- chief of staff の pane を出す (docs/keymap.md A15)。block ID で決め打ちせず、docket で claude が
-- 前面にいる pane を探す。どの agent になるかは docket の .claude/settings.json が決めるので、
-- 作り直しても docket で claude を起こせば同じ chief of staff になる。
local hq_label = "HQ"
local docket = "src/github.com/potsbo/docket"

local function basename(path)
  return path and path:match("([^/]+)$")
end

local function find_hq(api)
  local sessions = (api.call("session.list", {}) or {}).sessions or {}
  -- HQ を先に見る。たいていそこにいて、全 pane の process を問い合わせずに済む。
  table.sort(sessions, function(a, b)
    return a.label == hq_label and b.label ~= hq_label
  end)
  for _, session in ipairs(sessions) do
    local blocks = (api.call("session.list_blocks", { session_id = session.session_id }) or {}).blocks or {}
    for _, block in ipairs(blocks) do
      if block.placement == "placed" and block.creator_name == "com.superlogical.terminal" then
        local process = api.call("block.method", {
          session_id = session.session_id,
          block_id = block.block_id,
          method = "process",
        }) or {}
        local fg = process.foreground or {}
        -- action を走らせる server (Mac) と pane のホスト (Linux) はホームが違いうるので、HOME でなく
        -- pane のホストが返す home で比べる。
        if
          process.home
          and fg.cwd == process.home .. "/" .. docket
          and (basename(fg.argv0) == "claude" or basename(fg.invoked_path) == "claude")
        then
          return { session_id = session.session_id, window_id = block.window_id, block_id = block.block_id }
        end
      end
    end
  end
end

local function launch_hq()
  -- cwd で渡すと、docket が無いホストでは黙ってホームで開き、chief of staff でない Claude が立つ。
  -- cd に失敗したら止まるようにシェルに打ち込む。claude が終わってもシェルが残り、打ち直せる。
  local layout = rex.layout.block({
    flavor = "com.superlogical.terminal.shell",
    options = { initial_input = "cd ~/" .. docket .. " && claude\r" },
  })
  for _, session in ipairs(checked(rex.call("session.list", {})).sessions or {}) do
    if session.label == hq_label then
      local window = checked(rex.session.new_window({ session_id = session.session_id, layout = layout }))
      return { session_id = session.session_id, window_id = window.window_id, block_id = window.block_ids[1] }
    end
  end
  local created = checked(rex.call("session.create", { label = hq_label, initial_windows = { { layout = layout } } }))
  local window = created.initial_windows[1]
  return { session_id = created.session_id, window_id = window.window_id, block_id = window.block_ids[1] }
end

rex.action({
  name = "show_hq",
  title = "Show Chief of Staff",
  run = function(ctx)
    -- アプリがつながっている server をすべて探す。ただし別ホストの pane で押すと rex.call は
    -- ctx.server に向き、アプリ手元の server は呼べない。chief of staff を手元に置かない限り困らない。
    local servers = {}
    if not ctx.server then
      servers[1] = rex
    end
    for _, name in ipairs(rex.servers()) do
      servers[#servers + 1] = rex.server(name)
    end
    local target
    for _, api in ipairs(servers) do
      target = find_hq(api)
      if target then
        checked(api.call("session.focus_block", { session_id = target.session_id, block_id = target.block_id }))
        break
      end
    end
    -- 見つからなければ、押した pane のホストで起こす。
    if not target then
      target = launch_hq()
      target.launched = true
    end
    -- server 側の focus だけではアプリの表示は移らない。rex.invoke ではアプリの action を呼べない。
    -- CLI から呼んだときはアプリが無いので、見つけた場所を返すだけにする。
    if ctx.client_id then
      rex.client.queue("session.select", { session_id = target.session_id, window_id = target.window_id })
    end
    return target
  end,
})

-- ghq の repo を Rex の picker で選んで移る (docs/keymap.md E14)。
-- ghq は aqua 管理で Rex server の PATH に無いので、.zshenv が PATH を組む zsh 経由で呼ぶ。
local function repo_items()
  local result = checked(rex.exec({ "zsh", "-c", "ghq list --full-path" }))
  assert(result.ok, "ghq list failed: " .. (result.stderr or ""))
  local home = os.getenv("HOME")
  local github = home .. "/src/github.com/"
  local items = {}
  for dir in result.stdout:gmatch("[^\n]+") do
    local title
    if dir:sub(1, #github) == github then
      title = dir:sub(#github + 1)
    elseif dir:sub(1, #home + 1) == home .. "/" then
      title = "~" .. dir:sub(#home + 1)
    else
      title = dir
    end
    -- worktree の .git はファイルなので HEAD が開けない。
    local head = io.open(dir .. "/.git/HEAD")
    if head then
      head:close()
    end
    items[#items + 1] = { id = dir, title = title, icon = head and "folder" or "branch" }
  end
  return items
end

-- 別ホストの pane で押したとき、アプリは手元の server に action を送り、pane のホストを
-- ctx.server で渡す。rex.session / rex.block.call はそちらへ届くが rex.exec は手元で走るので、
-- 一覧はこの action を pane のホストの server で走らせて受け取る。picker はアプリの返答を
-- 待つ間に中継の 10 秒制限を越えるので、向こうでは出さず手元で出す。
rex.action({
  name = "repo_list",
  title = "List Repositories",
  run = function()
    return { items = repo_items() }
  end,
})

local function shell_quote(s)
  return "'" .. s:gsub("'", [['\'']]) .. "'"
end

rex.action({
  name = "cd_repo",
  title = "Go to Repository…",
  run = function(ctx)
    local process = checked(rex.block.call("com.superlogical.terminal", "process", {}))
    local items
    if ctx.server then
      items = checked(rex.server(ctx.server).call("client.action", { action = "repo_list" })).result.items
    else
      items = repo_items()
    end
    local answer, err = rex.ui.pick({ title = "cd", items = items })
    if answer == nil then
      if tostring(err):match("cancel") then
        return { moved = false }
      end
      -- "unsupported" は接続中のどのアプリも prompt (API revision 17) を出せないとき。
      error("repo picker unavailable: " .. tostring(err))
    end
    -- 戻り値の形は文書に無い。ID の文字列か ID の配列を受け、それ以外は形を出して落とす。
    local dir = type(answer) == "string" and answer or (answer.ids or answer)[1]
    assert(type(dir) == "string", "unexpected pick result: " .. rex.json.encode(answer))
    -- 前面がシェルならプロンプトで待っている。cd を打ち込み、precmd (direnv / starship) を
    -- 通常のコマンドと同じく走らせる。ESC q (push-line) で打ちかけの行を次のプロンプトへ退避する。
    if ((process.foreground or {}).name) == "zsh" then
      checked(rex.block.call("com.superlogical.terminal", "write", { data = "\27q" .. "cd " .. shell_quote(dir) .. "\r" }))
      return { moved = true, dir = dir }
    end
    -- それ以外 (nvim、claude、ssh など) に打ち込むとそのプログラムへの入力になるので、右に分割して開く。
    -- focus は移さない。picker を閉じたアプリはキーを押した pane へ focus を戻し、新しい pane に
    -- focus を渡しても (picker の前に開いても、タブにしても) 表示は元の pane に残る。server 側だけ
    -- focus を移すとアプリの表示とずれるので、元の pane に置いたままにする。
    return checked(rex.session.new_split({
      anchor_id = ctx.block_id,
      direction = "horizontal",
      side = "after",
      focus = false,
      layout = terminal(dir),
    }))
  end,
})

-- Linux では Codex の /proc/<pid>/exe が読めず、組み込みルールが絶対パスを
-- program_differs で拒否する。Aqua は作業ディレクトリごとに選ぶ版が違うため、
-- インストール済みの実体だけを許可する。起動後の追加は rex-codex-resume が再読込する。
local codex_root = os.getenv("HOME") .. "/.local/share/aquaproj-aqua/pkgs/github_release/github.com/openai/codex/"
local codex_paths = {}
for _, entry in ipairs(rex.fs.exists(codex_root) and rex.fs.list(codex_root) or {}) do
  if entry.name:match("^rust%-v%d+%.%d+%.%d+$") then
    local path = codex_root .. entry.name .. "/codex-package-x86_64-unknown-linux-musl.tar.gz/bin/codex"
    if rex.fs.exists(path) and rex.fs.realpath(path) == path then
      table.insert(codex_paths, path)
    end
  end
end
if #codex_paths > 0 then
  rex.set("resume.trust.codex-aqua", {
    command = { codex_paths, "resume", rex.match.uuid },
  })
end

-- 再起動で nvim を戻す。nvim が OSC 7577 で報告する session (nvim/lua/config/program_resume.lua) を
-- 起動時に -S で実行する。-S は任意の Vim script を走らせるので、nvim 自身が書く場所に限る。
rex.set("resume.trust.nvim", {
  command = { "nvim", "-S", rex.match.under("~/.local/state/nvim/resume") },
})

-- 報告しない program も、前面で動いていたときのコマンドラインのまま起こし直す (detect)。
-- 起動し直せば元に戻る、状態を持たないものに限る。
-- 引数の有無を 1 つの rule では表せない (command は語ごとに一致が要る) ので、形ごとに rule を分ける。
-- 入れていないもの:
-- - watch / viddy / task / uv run / npx: 渡したコマンドを走らせるので、引数を any で受けると何でも
--   起こし直すことになる。
-- - man / bat: pager を子として開くので、前面の less が親の下で動き、Rex は戻さない。
-- - bandwhich / trip: sudo の下で動かすもので、Rex は戻さない。
local any_path = rex.match.under("/")
local detect_rules = {
  btop = { command = { "btop" } },
  top = { command = { "top" } },
  htop = { command = { "htop" } },
  macmon = { command = { "macmon" } },
  -- 自分で報告するのは当面待てない。maintainer は Rex 以外の端末 (ghostty) が対応するまで入れないと
  -- 言っている: https://github.com/jesseduffield/lazygit/issues/6251
  lazygit = { command = { "lazygit" } },
  -- bubbletea は v2.2.0 で報告に対応したが、使う側が報告するコマンドを渡さないと送らない。
  -- glow も gh-dash も v2.0 のままで、対応の issue も無い: https://github.com/charmbracelet/bubbletea/pull/1908
  glow = { command = { "glow" } },
  ["gh-dash"] = { command = { "gh-dash" } },
  -- opentui の対応は外部からの PR で、review も付いていない。入っても使う側が呼ばないと送らない:
  -- https://github.com/anomalyco/opentui/pull/2213
  ghui = { command = { "ghui" } },
  ["hunk-diff"] = { command = { "hunk", "diff" }, flags = { ["--staged"] = "keep" } },
  ["hunk-diff-target"] = { command = { "hunk", "diff", rex.match.any } },
  ["hunk-show"] = { command = { "hunk", "show" } },
  ["hunk-log"] = { command = { "hunk", "log" } },
  ["hunk-open"] = { command = { "hunk", "open", any_path } },
  tuicr = { command = { "tuicr" } },
  ncdu = { command = { "ncdu" } },
  ["ncdu-path"] = { command = { "ncdu", any_path } },
  yazi = { command = { "yazi" } },
  ["yazi-path"] = { command = { "yazi", any_path } },
  leaf = { command = { "leaf" } },
  ["leaf-path"] = { command = { "leaf", any_path } },
  ["csvlens-path"] = { command = { "csvlens", any_path } },
  ["jnv-path"] = { command = { "jnv", any_path } },
  ["less-path"] = {
    command = { "less", any_path },
    flags = { ["-R"] = "keep", ["-S"] = "keep", ["-N"] = "keep", ["-i"] = "keep" },
  },
  ["tail-path"] = {
    command = { "tail", any_path },
    flags = { ["-f"] = "keep", ["-F"] = "keep", ["-n"] = { "keep", values = 1 } },
  },
  -- -f が無いと pager (less) を子として開くので、戻るのは -f で流しているものだけになる。
  journalctl = {
    command = { "journalctl" },
    flags = {
      ["-f"] = "keep",
      ["--follow"] = "keep",
      ["--user"] = "keep",
      ["-u"] = { "keep", values = 1 },
      ["--unit"] = { "keep", values = 1 },
      ["-n"] = { "keep", values = 1 },
      ["-p"] = { "keep", values = 1 },
      ["-o"] = { "keep", values = 1 },
      ["-b"] = { "keep", values = "optional" },
      ["-k"] = "keep",
    },
  },
  gping = { command = { "gping", rex.match.any } },
  node = { command = { "node" } },
  deno = { command = { "deno" } },
  ["npm-run-dev"] = { command = { "npm run dev" }, run = { "npm", "run", "dev" }, dir = "~/src" },
}
for name, rule in pairs(detect_rules) do
  rule.detect = true
  rex.set("resume.trust." .. name, rule)
end

rex.bind("ctrl+]", "cd_repo")
rex.bind("shift+cmd+n", "cwd_float")
rex.bind("cmd+d", "cwd_split", { direction = "right" })
rex.bind("shift+cmd+d", "cwd_split", { direction = "down" })
rex.bind("cmd+'", "focus_waiting", { direction = "next" })
rex.bind("shift+cmd+'", "focus_waiting", { direction = "previous" })
rex.bind("shift+cmd+h", "show_hq")
-- 既定の cmd+/ も残る。アプリをまたいで cmd+b に揃える (docs/keymap.md A14)。
rex.bind("cmd+b", "client.sidebar.toggle")

-- copy mode を nvim の dvorak マップ (nvim/lua/config/keymaps.lua) に揃える (docs/keymap.md A13)。
-- モード名 "copy" はアプリ組み込みの既定キーと同じ層を指す前提。ドキュメントに明記が無い。
local copy_move = {
  d = "left",
  h = "down",
  t = "up",
  n = "right",
  ["space>d"] = "line_first_non_blank",
  ["space>h"] = "history_bottom",
  ["space>t"] = "history_top",
  ["space>n"] = "line_end",
}
for key, to in pairs(copy_move) do
  rex.bind("copy/" .. key, "pane.copy_mode.move", { to = to })
end
rex.bind("copy/l", "pane.copy_mode.search_again", { direction = "same" })
rex.bind("copy/shift+l", "pane.copy_mode.search_again", { direction = "opposite" })
rex.bind("copy/k", "pane.copy_mode.find", { direction = "forward", till = true })
rex.bind("copy/shift+n", "pane.copy_mode.find_again", { direction = "same" })
rex.bind("copy/shift+d", "pane.copy_mode.find_again", { direction = "opposite" })
-- nvim では j は削除。copy mode に削除は無いので、下移動 (vim の既定) を残さず塞ぐ。
rex.unbind("copy/j")
