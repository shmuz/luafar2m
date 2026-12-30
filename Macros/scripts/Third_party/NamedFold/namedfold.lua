-- Author           : Sergey Oblomov (hoopoe)
-- Published        : https://forum.farmanager.com/viewtopic.php?t=9445
-- Modifications by : Shmuel Zeigerman
-- Portable         : far3 and far2m

local dbKey = "named folders"
local dbEntries = "entries"
local dbShowDir = "showdir"
local MacroKey = "CtrlD"

local osWindows = package.config:sub(1,1) == "\\"
local F = far.Flags
local OpInsert, OpDelete, OpEdit, OpShowDir, OpSetDir = 1,2,3,4,5
local FarManId = osWindows and ("\0"):rep(16) or 0
local ThisDir = (...):match(osWindows and ".+\\" or ".+/")
local Msg

local bShowDir = mf.mload(dbKey, dbShowDir)
bShowDir = bShowDir == nil or bShowDir -- true by default

local Eng = {
  AppTitle         = "Named folders";
  BtnCancel        = "Cancel";
  BtnOK            = "Ok";
  BtnYesNo         = "&Yes;&No";
  ConfirmCaption   = "Confirm";
  EDialogCaption   = "Named Folder";
  EDialogData      = "&Data:";
  EDialogFile      = "&File:";
  EDialogPath      = "&Path:";
  EDialogTitle     = "&Title:";
  EmptyFields      = "Empty fields are not allowed";
  GetPanelDirFail  = "Failed to get panel directory data";
  MenuBottom       = "Ins, Del, F4, Ctrl+L, Enter";
  OverwriteQuery   = "The alias \"%s\" is already in use. Overwrite?";
--PluginNotFound   = "Plugin not found.";
  RemoveQuery      = "Remove named folder '%s'\n%s ?";
}

local Rus = {
  AppTitle         = "Именованные папки";
  BtnCancel        = "Отмена";
  BtnOK            = "Ok";
  BtnYesNo         = "&Да;&Нет";
  ConfirmCaption   = "Подтверждение";
  EDialogCaption   = "Именованная папка";
  EDialogData      = "&Данные:";
  EDialogFile      = "&Файл:";
  EDialogPath      = "&Путь:";
  EDialogTitle     = "&Заголовок:";
  EmptyFields      = "Пустые поля не разрешены";
  GetPanelDirFail  = "Неудача получения данных папки панели";
  MenuBottom       = "Ins, Del, F4, Ctrl+L, Enter";
  OverwriteQuery   = "Алиас \"%s\" уже используется. Перезаписать?";
--PluginNotFound   = "Плагин не найден.";
  RemoveQuery      = "Удалить именованную папку '%s'\n%s ?";
}

local function ErrorMsg(str)
  far.Message(str, Msg.AppTitle, ";Ok", "w")
end

local function ExtractFileName(path)
  return path:match(osWindows and "([^\\]+)\\?$" or "([^/]+)/?$") or ""
end

local function GetPluginTitle(PluginId)
  local hnd = far.FindPlugin(osWindows and "PFM_GUID" or "PFM_SYSID", PluginId)
  if hnd then
    local info = far.GetPluginInformation(hnd)
    return info.GInfo.Title
  else
    return osWindows and win.Uuid(PluginId) or ("0x%08X"):format(PluginId)
  end
end

local ExpandEnv = not osWindows and win.ExpandEnv or -- luacheck: ignore
  function(s)
    return (s:gsub("%%(.-)%%", win.GetEnv))
  end

local function LoadEntries()
  local v = mf.mload(dbKey, dbEntries)
  return type(v) == "table" and v or {}
end

local function SaveEntries(ent)
  mf.msave(dbKey, dbEntries, ent)
end

local function Filter(items, pattern)
  local ent = {}
  pattern = pattern:lower()
  for _, v in ipairs(items) do -- filter items by pattern
    if v.alias:lower():find(pattern,1,true) == 1 then
      table.insert(ent, v)
    end
  end
  return ent
end

local function DoMenu(readonly, entries, selindex, alias)
  local space = 0 -- calculate max width alias
  for _, v in ipairs(entries) do space = math.max(space, v.alias:len()) end

  local menuitems = {}
  for _, v in ipairs(entries) do
    local text = bShowDir
        and v.alias .. (" "):rep(space - v.alias:len()) .. " │ " .. v.path
        or v.alias
    table.insert(menuitems, {text=text; entry=v})
  end

  table.sort(menuitems, function(a,b)
    return win.CompareString(a.entry.alias, b.entry.alias, nil, "c") < 0; end)

  if alias then
    for i,v in ipairs(menuitems) do
      if v.entry.alias == alias then
        selindex = i
        break
      end
    end
  end

  local props = {
      Flags       = F.FMENU_SHOWAMPERSAND + F.FMENU_WRAPMODE;
      Title       = Msg.AppTitle;
      Bottom      = readonly and "" or Msg.MenuBottom;
      HelpTopic   = "<"..ThisDir..">Menu";
      SelectIndex = selindex;
    }

  local brkeys = not readonly and {
      { BreakKey = "Ins";     Op = OpInsert;  },
      { BreakKey = "Del";     Op = OpDelete;  },
      { BreakKey = "F4";      Op = OpEdit;    },
      { BreakKey = "CtrlL";   Op = OpShowDir; },
    }

  local item, pos = far.Menu(props, menuitems, brkeys)
  local Op = item and (item.Op or OpSetDir)
  local entry = menuitems[pos] and menuitems[pos].entry
  return Op, entry, pos
end

local function EditEntry(aEntry)
  local sd = require "far2.simpledialog"
  local OldAliasLower = aEntry and aEntry.alias:lower()

  if not aEntry then -- inserting a new record
    local dir = panel.GetPanelDirectory(nil, 1)
    if dir then
      aEntry = {
        File     = dir.File;
        Param    = dir.Param;
        PluginId = dir.PluginId;
        alias    = ExtractFileName(dir.Name);
        path     = dir.Name;
      }
    else
      ErrorMsg(Msg.GetPanelDirFail)
      return
    end
  end

  local IsPlugin = aEntry.PluginId and aEntry.PluginId ~= FarManId
  local Items = {
    guid="8B0EE808-C5E3-44D8-9429-AAFD8FA04067";
    help=function() far.ShowHelp(ThisDir, "Edit", F.FHELP_CUSTOMPATH) end;
  }
  local function AddItem(t) Items[#Items+1] = t; end

  AddItem {tp="dbox"; text=Msg.EDialogCaption}
  AddItem {tp="text"; text=Msg.EDialogTitle}
  AddItem {tp="edit"; text=aEntry.alias; name="alias"}
  AddItem {tp="text"; text=Msg.EDialogPath}
  AddItem {tp="edit"; text=aEntry.path; name="path"}
  if IsPlugin then
    AddItem {tp="sep";  text=GetPluginTitle(aEntry.PluginId) }
    AddItem {tp="text"; text=Msg.EDialogFile}
    AddItem {tp="edit"; text=aEntry.File; name="File"}
    AddItem {tp="text"; text=Msg.EDialogData}
    AddItem {tp="edit"; text=aEntry.Param; name="Param"}
  end
  AddItem {tp="sep"}
  AddItem {tp="butt"; text=Msg.BtnOK; centergroup=1; default=1}
  AddItem {tp="butt"; text=Msg.BtnCancel; centergroup=1; cancel=1}

  local Entries
  local function insert_item(out)
    Entries = Entries or LoadEntries()
    out.alias = out.alias:gsub("^%s*(.-)%s*$", "%1") -- trim user's input
    local NewAliasLower = out.alias:lower()
    local this_index, other_index

    for i,v in ipairs(Entries) do
      local Cur = v.alias:lower()
      if Cur == OldAliasLower then this_index  = i end
      if Cur == NewAliasLower then other_index = i end
    end
    if other_index and other_index ~= this_index then
      local text = Msg.OverwriteQuery:format(Entries[other_index].alias)
      if 1 ~= far.Message(text, Msg.AppTitle, Msg.BtnYesNo, "w") then
        return false
      end
    end

    local entry = {
        File     = out.File;
        Param    = out.Param;
        PluginId = aEntry.PluginId;
        alias    = out.alias;
        path     = out.path;
      }

    if this_index then Entries[this_index] = entry
    else table.insert(Entries, entry)
    end

    if other_index and other_index ~= this_index then
      table.remove(Entries, other_index)
    end

    SaveEntries(Entries)
    return entry.alias
  end

  local NewAlias
  Items.proc = function(hDlg, msg, par1, par2)
    if msg == F.DN_CLOSE then
      if par2.alias:match("%S") == nil or (not IsPlugin and par2.path:match("%S") == nil) then
        ErrorMsg(Msg.EmptyFields)
        return 0 -- don't close
      end
      NewAlias = insert_item(par2)
      if not NewAlias then
        return 0 -- don't close
      end
    end
  end

  sd.New(Items):Run()
  return NewAlias
end

local function RemoveEntry(entry)
  if entry and entry.alias and entry.path then
    local msg = Msg.RemoveQuery:format(entry.alias, entry.path)
    local res = far.Message(msg, Msg.ConfirmCaption, Msg.BtnYesNo, "w")
    if res == 1 then
      local entries = LoadEntries()
      for i, v in ipairs(entries) do
        if v.alias == entry.alias then
          table.remove(entries, i)
          SaveEntries(entries)
          break
        end
      end
    end
  end
end

local function SetPanelDir(entry)
  local dir = {
    File     = entry.File;
    Param    = entry.Param;
    PluginId = entry.PluginId;
    Name     = ExpandEnv(entry.path);
  }
  panel.SetPanelDirectory(nil, 1, dir)
end

local function Main(text)
  Msg = win.GetEnv("FARLANG") == "Russian" and Rus or Eng

  local use_filter = (text and text ~= "")
  local entries = LoadEntries()

  if use_filter then
    local filtered = Filter(entries, text)
    local num = #filtered
    if num == 1 then
      SetPanelDir(filtered[1])
      return
    elseif num == 0 or num == #entries then
      use_filter = false
    else
      entries = filtered
    end
  end

  -- The values for handling position in the menu during multiple Menu() calls.
  -- 'alias' has higher priority than 'position'.
  local position, alias

  while true do
    local Op, entry
    Op, entry, position = DoMenu(use_filter, entries, position, alias)
    alias = nil

    if not Op then
      break
    elseif Op == OpInsert then
      alias = EditEntry(nil)
    elseif entry then
      if Op == OpSetDir then
        SetPanelDir(entry)
        break
      elseif Op == OpDelete then
        RemoveEntry(entry)
      elseif Op == OpEdit then
        alias = EditEntry(entry)
      elseif Op == OpShowDir then
        bShowDir = not bShowDir
        mf.msave(dbKey, dbShowDir, bShowDir)
      end
    end

    if not use_filter then
      entries = LoadEntries()
    end
  end
end

CommandLine {
  description = "Named Folders Lua Edition";
  prefixes = "cd";
  action = function(prefix, text) Main(text); end;
}

Macro {
  id="D812F8E8-4CDC-48AD-8C52-9B905263BAEC";
  description = "Named Folders";
  area="Shell"; key=MacroKey;
  action=function() Main(); end;
}
