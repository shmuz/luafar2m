local F = far.Flags

local function sh_quote(s)
  assert(not s:find("\0", 1, true), "invalid shell argument")
  return "'" .. s:gsub("'", "'\\''") .. "'"
end

local function safe_path(p)
  if p:sub(1, 1) == "-" then
    return "./" .. p
  end
  return p
end

local function exec_ok(cmd)
  local ok = os.execute(cmd)
  return ok == 0 or ok == true -- handles both Lua 5.1/LuaJIT and Lua 5.2+
end

Macro {
  id="FA4A16BA-928D-43AE-B612-7EA9FEA61D45";
  description="git diff from Editor";
  area="Editor"; key="CtrlShiftF2";
  action=function(data)
    local FilePath = editor.GetFileName()
    if not FilePath or FilePath == "" then return end

    -- 1. Verify the file is inside a Git repository (directory or file for submodules/worktrees)
    local path = FilePath
    local repo_path, rel_path
    while true do
      path = path:match("(.+)/")
      if not path then
        far.Message("This file isn't inside a Git repository", data.description, ";Ok", "w")
        return
      end
      if win.GetFileAttr(path .. "/.git") then
        repo_path = path
        rel_path = string.sub(FilePath, #path + 2)
        break
      end
    end

    -- 2. Extract the HEAD version before touching the editor buffer
    local tmpdir = far.InMyTemp("fareditor-diffs")
    win.CreateDir(tmpdir)

    local unique_name = "HEAD__" .. rel_path:gsub("/", "__")
    local head_path = win.JoinPath(tmpdir, unique_name)
    win.DeleteFile(head_path)

    local gitshow = ("git -C %s show %s > %s 2>/dev/null"):format(
      sh_quote(safe_path(repo_path)),
      sh_quote("HEAD:" .. rel_path),
      sh_quote(head_path)
    )

    if not exec_ok(gitshow) then
      win.DeleteFile(head_path)
      far.Message("File does not exist in HEAD:\n" .. rel_path, data.description, ";Ok", "w")
      return
    end

    -- 3. Prompt to save only if the file is diffable and the buffer has unsaved edits
    local info = editor.GetInfo()
    if info and bit64.band(info.CurState, F.ECSTATE_SAVED) == 0 then
      local res = far.Message(
        "File has unsaved changes. Save before diffing?",
        data.description, "&Save;&Diff disk version;&Cancel"
      )
      if res == 1 then
        if not editor.SaveFile() then
          win.DeleteFile(head_path)
          return
        end
      elseif res ~= 2 then
        win.DeleteFile(head_path)
        return
      end
    end

    -- 4. Mark HEAD snapshot read-only and launch Meld
    os.execute("chmod 444 " .. sh_quote(safe_path(head_path)) .. " 2>/dev/null")
    local meldcmd = ("meld %s %s >/dev/null 2>&1 &"):format(
      sh_quote(safe_path(head_path)),
      sh_quote(safe_path(FilePath))
    )
    os.execute(meldcmd)
  end
}
