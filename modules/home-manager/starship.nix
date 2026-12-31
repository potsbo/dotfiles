{ lib, palette, accentColor, accentFgColor, ... }:

{
  programs.starship.settings = {
    format = lib.concatStrings [
      "[ ](bg:accent)"
      "$os"
      "[ ](bg:accent)"
      "\${custom.git_worktree}"
      "\${custom.git_repo_name}"
      "([](fg:accent bg:green)"
      "$git_branch"
      "$git_status"
      "[](bg:red fg:green))"
      "\${custom.directory}"
      "([](fg:accent bg:red)\${custom.directory_no_git})"
      "[ ](fg:red)"
      "$cmd_duration"
      # 色付きのものは 1 行目に揃え、入力行 (right_format) には色なしの使用量だけを置く。
      "$fill"
      "[](fg:accent)"
      "$time"
      "$line_break"
      "$jobs"
      "$character"
    ];

    right_format = "\${custom.ai_usage}";

    palette = "monokai";

    os = {
      disabled = false;
      style = "bg:accent fg:on_accent";
    };

    os.symbols = {
      Ubuntu = "󰕈";
      Macos = "󰀵";
      NixOS = "";
    };

    # custom モジュールの shell は STARSHIP_SHELL (= zsh) が既定で、コマンドごとに zsh を起動して
    # .zshenv を読む。.zshenv は ssh-agent のソケットを探して生死を確かめる (応答しないものは
    # 1 秒待つ) ので、agent が死んでいる環境 (長寿命のマルチプレクサの pane など) では毎回 500ms の
    # command_timeout を超えてモジュールが空になる。コマンドは全部 POSIX なので sh で走らせる。
    # 全部同じ理由。
    custom = {
      # アイコンは format に直書きする。sh の echo は \uXXXX を解釈しないので、command で
      # 出そうとするとエスケープがそのまま prompt に出る。当てにできるのは when だけ。
      git_worktree = {
        shell = [ "sh" ];
        command = "true";
        when = "git rev-parse --git-dir 2>/dev/null | grep -q worktrees";
        format = "[ ]($style)";
        style = "bg:accent fg:on_accent";
      };

      git_repo_name = {
        shell = [ "sh" ];
        style = "bg:accent fg:on_accent";
        command = "git remote get-url origin 2>/dev/null | sed -E 's#.*/([^/]+)(\\.git)?$#\\1#' | sed 's#\\.git$##'";
        when = "git rev-parse --is-inside-work-tree 2>/dev/null";
        format = "[$output ]($style)";
      };

      directory = {
        shell = [ "sh" ];
        style = "bold bg:red fg:white";
        command = "git rev-parse --show-prefix 2>/dev/null | sed 's#/$##'";
        when = "git rev-parse --is-inside-work-tree 2>/dev/null";
        format = "[ /$output ]($style)";
      };

      directory_no_git = {
        shell = [ "sh" ];
        style = "bold bg:red fg:white";
        command = ''pwd | sed "s#^$HOME#~#"'';
        when = "! git rev-parse --is-inside-work-tree 2>/dev/null";
        format = "[ $output ]($style)";
      };

      ai_usage = {
        shell = [ "sh" ];
        command = "ai-usage";
        when = true;
        format = "$output";
      };
    };

    fill.symbol = " ";

    git_branch = {
      symbol = "";
      style = "bg:green";
      format = "[[ $symbol $branch ](fg:black bg:green)]($style)";
    };

    git_status = {
      style = "bg:green";
      format = "[[($all_status$ahead_behind )](fg:black bg:green)]($style)";
    };

    time = {
      disabled = false;
      time_format = "%R";
      style = "bg:accent";
      format = "[[  $time ](fg:on_accent bg:accent)]($style)";
    };

    jobs = {
      symbol = "+";
      number_threshold = 2;
      symbol_threshold = 1;
      style = "fg:accent";
    };

    cmd_duration = {
      show_milliseconds = true;
      format = " in $duration ";
      style = "bg:accent";
      disabled = false;
    };

    # 役割名 → パレット。accent はホストごとの色 (flake.nix の hosts)。
    palettes.monokai = {
      inherit (palette) black white red green;
      accent = accentColor;
      on_accent = accentFgColor;
    };
  };
}
