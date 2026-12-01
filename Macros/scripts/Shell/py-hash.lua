-- Started:                 <= 2016-01-19
-- Minimal Far version:     3.0.3300
-- First published:         2016-01-19 (https://forum.farmanager.com/viewtopic.php?f=15&t=10017)
-- luacheck: globals python
-- Cross-platform (Far 3 + far2m) file hash macro using Macros/modules/pyrunner.lua

local py = require("far2.pyrunner")
local F = far.Flags

local Config = {
  key          = "CtrlShiftF1"; -- key for calling this macro
  python       = nil;           -- nil = auto-detect; or "python3", "C:\\Python312\\python.exe", {"py", "-3.12"}
  shake128_len = 16;            -- output length in bytes for shake_128 (16 = 128-bit)
  shake256_len = 32;            -- output length in bytes for shake_256 (32 = 256-bit)
}

local PY_LIST_ALGOS = [=[
import hashlib

seen = {}
for name in sorted(hashlib.algorithms_available):
    low = name.lower()
    if low in seen:
        continue
    try:
        hashlib.new(low)
        seen[low] = low
    except ValueError:
        try:
            hashlib.new(name)
            seen[low] = name
        except ValueError:
            pass

for name in sorted(seen.values()):
    print(name)
]=]

local PY_CALC_HASHES = [=[
import hashlib, os, sys, time

filename = sys.argv[1]
shake128_len = int(sys.argv[2])
shake256_len = int(sys.argv[3])
algos = sys.argv[4:]

try:
    total = os.path.getsize(filename)
    hashers = [hashlib.new(name) for name in algos]
    chunk_size = 256 * 1024
    done = 0
    last_report = time.monotonic()

    with open(filename, "rb") as f:
        while True:
            buf = f.read(chunk_size)
            if not buf:
                break
            for h in hashers:
                h.update(buf)
            done += len(buf)
            now = time.monotonic()
            if now - last_report >= 0.1:
                print(f"P\t{done}\t{total}", flush=True)
                last_report = now

    for name, h in zip(algos, hashers):
        low = name.lower()
        if low == "shake_128":
            digest = h.hexdigest(shake128_len)
        elif low == "shake_256" or low.startswith("shake"):
            digest = h.hexdigest(shake256_len)
        else:
            digest = h.hexdigest()
        print(f"R\t{name}\t{digest}", flush=True)
    print("DONE", flush=True)
except BrokenPipeError:
    os._exit(0)
except OSError as exc:
    print(f"E\t{exc}", flush=True)
]=]

local cached_algos

local function get_available_algos()
  if cached_algos then
    return cached_algos
  end

  local lines, err = py.run(PY_LIST_ALGOS, nil, { python = Config.python })
  if not lines then
    far.Message(err, "Hashes", "OK", "w")
    return nil
  end

  local algos = {}
  for _, line in ipairs(lines) do
    if line:match("^[%w_%-]+$") then
      algos[#algos + 1] = line
    end
  end
  if #algos == 0 then
    far.Message("No usable hash algorithms reported by Python.", "Hashes", "OK", "w")
    return nil
  end

  cached_algos = algos
  return algos
end

local function display_progress(fullname, done_str, total_str)
  if py.check_escape("Break the operation?", "Hashes") then
    return true
  end

  local WID = 60
  local done = tonumber(done_str) or 0
  local total = tonumber(total_str) or 0
  local ratio = total > 0 and (done / total) or 1.0

  local msg = ("%s\n%s\nProcessed: %s / %s"):format(
    py.truncate_path(fullname, WID),
    py.progress_bar(WID - 5, ratio),
    py.format_num(done_str),
    py.format_num(total_str)
  )
  far.Message(msg, "Calculating file hashes...", "")
  py.set_taskbar_progress(done, total)
  return false
end

local function select_hash_types(arr)
  local sDialog = require("far2.simpledialog")
  local rect = far.AdvControl("ACTL_GETFARRECT")
  local term_w = rect.Right - rect.Left + 1
  local term_h = rect.Bottom - rect.Top + 1

  local max_name = 0
  for _, v in ipairs(arr) do
    max_name = math.max(max_name, v:len())
  end

  local max_rows = math.max(6, term_h - 9)
  local cols = math.max(1, math.min(3, math.ceil(#arr / max_rows)))
  local rows = math.ceil(#arr / cols)
  local col_w = max_name + 6
  local dlg_w = math.min(term_w, math.max(40, 10 + cols * col_w))

  local Items = {
    width = dlg_w;
    {tp="dbox"; text="Select hashes"; },
  }
  for r = 1, rows do
    for c = 1, cols do
      local idx = (c - 1) * rows + r
      if idx <= #arr then
        local item = { tp="chbox"; text=arr[idx]; name=idx; x1=5 + (c - 1) * col_w; }
        if c > 1 then item.ystep = 0 end
        Items[#Items + 1] = item
      end
    end
  end
  Items[#Items + 1] = {tp="sep"; }
  Items[#Items + 1] = {tp="butt"; text="&Run", default=1; centergroup=1; }
  Items[#Items + 1] = {tp="butt"; text="&Clear"; name="clear"; centergroup=1; btnnoclose=1; }
  Items[#Items + 1] = {tp="butt"; text="&Set";   name="set"; centergroup=1; btnnoclose=1; }

  local Dlg = sDialog.New(Items)
  local Pos = Dlg:Indexes()

  Items.proc = function(hDlg, msg, par1, par2)
    if msg == F.DN_BTNCLICK then
      if par1 == Pos.clear or par1 == Pos.set then
        for i,v in ipairs(Items) do
          if v.tp == "chbox" then
            far.SendDlgMessage(hDlg, F.DM_SETCHECK, i, par1 == Pos.clear and 0 or 1)
          end
        end
      end
    end
  end

  local out = Dlg:Run()
  if out then
    local selected = {}
    for i = 1, #arr do
      if out[i] then selected[#selected + 1] = arr[i] end
    end
    if #selected > 0 then
      return selected
    end
  end
end

local function calc_hashes(fullname, algos)
  local args = { fullname, Config.shake128_len, Config.shake256_len }
  for _, a in ipairs(algos) do
    args[#args + 1] = a
  end

  local hScreen = far.SaveScreen()
  local results, err_lines = {}, {}
  local completed, showed_progress = false, false

  local ok, reason = py.stream(PY_CALC_HASHES, args, function(line)
    if line == "DONE" then
      completed = true
      return
    end
    local tag, rest = line:match("^([^\t]+)\t(.*)$")
    if tag == "P" then
      local done_s, total_s = rest:match("^(%d+)\t(%d+)$")
      if done_s then
        showed_progress = true
        if display_progress(fullname, done_s, total_s) then
          return false -- abort & terminate Python
        end
      end
    elseif tag == "R" then
      local name, digest = rest:match("^([^\t]+)\t(.*)$")
      if name then
        results[#results + 1] = { name = name, hash = digest }
      end
    elseif tag == "E" then
      err_lines[#err_lines + 1] = rest
    else
      err_lines[#err_lines + 1] = line
    end
  end, { python = Config.python })

  if showed_progress then
    py.clear_taskbar_progress()
  end
  far.RestoreScreen(hScreen)
  if showed_progress or reason == "cancelled" then
    far.AdvControl("ACTL_REDRAWALL")
  end

  if reason == "cancelled" then
    return nil
  end
  if ok == nil then
    far.Message(reason, "Hashes", "OK", "w")
    return nil
  end
  if #err_lines > 0 or not ok or not completed then
    local msg = #err_lines > 0 and table.concat(err_lines, "\n") or "Hash calculation terminated unexpectedly."
    far.Message(msg, "Hashes", "OK", "w")
    return nil
  end
  return results
end

local function GetHashes()
  local fullname, fname = py.get_current_file()
  if not fullname then return end

  local algos = get_available_algos()
  if not algos then return end

  local selected = select_hash_types(algos)
  if not selected then return end

  local results = calc_hashes(fullname, selected)
  if not results or #results == 0 then return end

  table.sort(results, function(a, b)
    return far.LStricmp(a.name, b.name) < 0
  end)

  local maxlen, maxhash = 0, 0
  for _, r in ipairs(results) do
    maxlen = math.max(maxlen, r.name:len())
    maxhash = math.max(maxhash, r.hash:len())
  end

  local sDialog = require("far2.simpledialog")
  local rect = far.AdvControl("ACTL_GETFARRECT")
  local term_w = rect.Right - rect.Left + 1
  local items = {
    guid = "3417EE88-021E-4BEC-9F46-E3EF8FE8CBE9";
    width = math.min(term_w, math.max(50, maxlen + maxhash + 12));
    {tp="dbox"; text=fname};
  }
  for i, r in ipairs(results) do
    items[2 * i]     = {tp="text"; val=r.name}
    items[2 * i + 1] = {tp="edit"; val=r.hash; ystep=0; x1=6 + maxlen; readonly=1; selectonentry=1}
  end
  items[#items + 1] = {tp="sep"}
  items[#items + 1] = {tp="butt"; default=1; centergroup=1; text="OK"}
  sDialog.New(items):Run()
end

Macro {
  id="EEAA0BC3-3567-43D5-A0C7-64E41ED917C3";
  description="Python3 - HASHES";
  area="Shell"; key=Config.key;
  flags="NoFolders";
  action=GetHashes;
}
