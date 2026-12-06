---@module "lsp-file-operations._meta"

---@diagnostic disable-next-line:deprecated
local uri_from_fname = (vim.uri and vim.uri.from_fname) and vim.uri.from_fname or vim.uri_from_fname

---@class LFO.Util
local M = {}

---Checks whether nvim is running on Windows.
--- ---
---@return boolean win32
---@nodiscard
function M.is_windows()
  return M.vim_has("win32")
end

---@param mod string
---@nodiscard
function M.mod_exists(mod)
  M.validate({ mod = { mod, { "string" } } })

  return (pcall(require, mod))
end

---@param feature string
---@return boolean has
---@nodiscard
function M.vim_has(feature)
  M.validate({ feature = { feature, { "string" } } })

  return vim.fn.has(feature) == 1
end

---@param mode string
---@return integer fmode
---@nodiscard
function M.fmode(mode)
  M.validate({ mode = { mode, { "string" } } })

  return tonumber(mode, 8)
end

---Get rid of all duplicates in input table.
---
---If table is empty, it'll just return it as-is.
---
---If the data passed to the function is not a table,
---an error will be raised.
--- ---
---@generic T: table
---@param T T
---@param key any
---@return T NT
---@overload fun(T: T): NT: T
---@nodiscard
function M.dedup(T, key)
  M.validate({
    T = { T, { "table" } },
  })
  if vim.tbl_isempty(T) then
    return T
  end

  local names, NT = {}, {}
  for k, v in pairs(T) do
    local not_dup = false
    if (type(v) == "table" and key == nil) or type(v) ~= "table" then
      not_dup = not vim.tbl_contains(NT, function(val)
        return vim.deep_equal(val, v)
      end, { predicate = true })
    elseif type(v) == "table" and key ~= nil then
      not_dup = not vim.tbl_contains(names, function(val)
        return vim.deep_equal(val, v[key])
      end, { predicate = true })
      if not_dup then
        table.insert(names, v[key])
      end
    end
    if not_dup and vim.islist(T) then
      table.insert(NT, v)
    elseif not_dup then
      NT[k] = v
    end
  end
  return NT
end

---Dynamic `vim.validate()` wrapper. Covers both legacy and newer implementations.
--- ---
---@param T table<string, vim.validate.Spec|LFO.ValidateSpec>
function M.validate(T)
  -- Both APIs accept at most 3 spec elements: value, validator, optional/msg.
  -- On >=0.11 the call is positional: vim.validate(name, value, validator, optional).
  for name, spec in pairs(T) do
    while #spec > 3 do
      table.remove(spec, #spec)
    end
    T[name] = spec
  end

  -- WARN: DO NOT USE `M.vim_has()` HERE, YOU'LL END UP WITH AN INFINITE LOOP
  if vim.fn.has("nvim-0.11") == 1 then
    ---@cast T LFO.ValidateSpec
    for name, spec in pairs(T) do
      table.insert(spec, 1, name)
      vim.validate(unpack(spec))
    end
  else
    ---@cast T vim.validate.Spec
    vim.validate(T)
  end
end

---@return vim.lsp.Client[] clients
---@nodiscard
function M.get_clients()
  return (vim.lsp.get_clients or vim.lsp.get_active_clients)()
end

---@param client vim.lsp.Client
---@param method vim.lsp.protocol.Method
---@param edit lsp.WorkspaceEdit
---@return boolean success
function M.client_apply_workspace_edit(client, method, edit)
  M.validate({
    client = { client, { "table" } },
    method = { method, { "string" } },
    edit = { edit, { "table" } },
  })

  require("lsp-file-operations.log").debug(("Applying %s edit"):format(edit), edit)
  return (pcall(vim.lsp.util.apply_workspace_edit, edit, client.offset_encoding))
end

---@param client vim.lsp.Client
---@param method vim.lsp.protocol.Method
---@param params table
---@overload fun(client: vim.lsp.Client, method: vim.lsp.protocol.Method)
function M.client_notify(client, method, params)
  M.validate({
    client = { client, { "table" } },
    method = { method, { "string" } },
    params = { params, { "table", "nil" }, true },
  })

  pcall(function()
    local args = { client, method, params }
    return client.notify(unpack(args, M.vim_has("nvim-0.11") and 1 or 2, #args))
  end)
end

---@param T table
---@param keys string[]
---@return lsp.FileOperationRegistrationOptions|nil|? nested_path
---@nodiscard
function M.get_nested_path(T, keys)
  if vim.tbl_isempty(keys) then
    return T
  end

  M.validate({
    T = { T, { "table" } },
    keys = { keys, { "table" } },
  })

  return vim.tbl_isempty(keys) and T
    or (T[keys[1]] ~= nil and M.get_nested_path(T[keys[1]], { unpack(keys, 2) }) or nil)
end

-- needed for globs like `**/`
---@param path string
---@param is_dir boolean
---@return string path
---@nodiscard
local function ensure_dir_trailing_slash(path, is_dir)
  M.validate({
    path = { path, { "string" } },
    is_dir = { is_dir, { "boolean" } },
  })

  return path .. ((is_dir and not path:match("/$")) and "/" or "")
end

---@param name string
---@return string absolute_path
---@return boolean is_dir
---@nodiscard
local function get_absolute_path(name)
  M.validate({ name = { name, { "string" } } })

  local is_dir = vim.fn.isdirectory(name) == 1
  return ensure_dir_trailing_slash(vim.fn.fnamemodify(name, ":p"), is_dir), is_dir
end

---@param pattern lsp.FileOperationPattern
---@return string regex
local function get_regex(pattern)
  M.validate({ pattern = { pattern, { "table" } } })

  return ((pattern.options and pattern.options.ignoreCase) and [[\c]] or "")
    .. vim.fn.glob2regpat(pattern.glob)
end

-- filter: FileOperationFilter
---@param filter lsp.FileOperationFilter
---@param name string
---@param is_dir boolean
---@return boolean matched
---@nodiscard
local function match_filter(filter, name, is_dir)
  M.validate({
    filter = { filter, { "table" } },
    name = { name, { "string" } },
    is_dir = { is_dir, { "boolean" } },
  })

  local matched = false
  if
    not filter.pattern.matches
    or (filter.pattern.matches == "folder" and is_dir)
    or (filter.pattern.matches == "file" and not is_dir)
  then
    local regex = get_regex(filter.pattern)
    require("lsp-file-operations.log").debug("Matching name", name, "to pattern", regex)

    local previous_ignorecase = vim.o.ignorecase
    vim.o.ignorecase = false

    matched = vim.fn.match(name, regex) ~= -1
    vim.o.ignorecase = previous_ignorecase
  end
  return matched
end

---@param filters lsp.FileOperationFilter[]
---@param name string
---@return boolean matches
function M.matches_filters(filters, name)
  M.validate({
    filters = { filters, { "table" } },
    name = { name, { "string" } },
  })

  local Log = require("lsp-file-operations.log")
  local absolute_path, is_dir = get_absolute_path(name)
  for _, filter in pairs(filters) do
    if match_filter(filter, absolute_path, is_dir) then
      Log.debug("Path did match the filter", absolute_path, filter)
      return true
    end
  end
  Log.debug("Path didn't match any filters", absolute_path, filters)
  return false
end

---@overload fun(request: "willCreateFiles"|"willDeleteFiles", client: vim.lsp.Client, fname: string): workspace_edit: lsp.WorkspaceEdit|nil|?
---@overload fun(request: "willRenameFiles", client: vim.lsp.Client, old_name: string, new_name: string): workspace_edit: lsp.WorkspaceEdit|nil|?
---@nodiscard
function M.get_workspace_edit(request, client, fname_or_old_name, new_name)
  M.validate({
    request = { request, { "string" } },
    client = { client, { "table" } },
    fname_or_old_name = { fname_or_old_name, { "string" } },
    new_name = { new_name, { "string", "nil" }, true },
  })

  if
    not vim.list_contains({ "willCreateFiles", "willDeleteFiles", "willRenameFiles" }, request)
    or (request == "willRenameFiles" and not new_name)
  then -- Abort on invalid/incomplete parameters
    return
  end

  local Log = require("lsp-file-operations.log")
  local params = {
    files = {
      request == "willRenameFiles"
          and { newUri = uri_from_fname(new_name), oldUri = uri_from_fname(fname_or_old_name) }
        or { uri = uri_from_fname(fname_or_old_name) },
    },
  }
  local method = ("workspace/%s"):format(request)
  Log.debug(("Sending %s request"):format(method), params)

  ---@type boolean, { err?: lsp.ResponseError, result?: lsp.WorkspaceEdit }|nil|?
  local success, resp = pcall(function()
    local args = { client, method, params, require("lsp-file-operations").get_config().timeout_ms }
    return client.request_sync(unpack(args, M.vim_has("nvim-0.11") and 1 or 2, #args))
  end)
  if success and resp and resp.result then
    Log.debug(("Got response for `%s`"):format(method), resp)
    return resp.result
  end

  if not success then
    Log.notify_error(("Error while sending request for `%s`"):format(method), resp)
  elseif not (resp and resp.result) then
    Log.warn(("Got empty response for `%s`"):format(method))
  end
end

---Left strip given a leading string (or list of strings) within a string, if any.
--- ---
---@param char string[]|string
---@param str string
---@return string new_str
---@nodiscard
function M.lstrip(char, str)
  M.validate({
    char = { char, { "string", "table" } },
    str = { str, { "string" } },
  })
  if str == "" then
    return str
  end

  if type(char) == "string" and vim.startswith(str, char) and char:len() <= str:len() then
    local i, len, new_str, other = 1, str:len(), "", false
    while i <= len and i + char:len() - 1 <= len do
      if str:sub(i, i + char:len() - 1) ~= char and not other then
        other = true
      end
      if other then
        new_str = ("%s%s"):format(new_str, str:sub(i, i))
      end
      i = i + 1
    end
    str = new_str ~= "" and new_str or str
  elseif type(char) == "table" then
    for _, c in ipairs(char) do
      if c:len() > str:len() then
        break
      end
      str = M.lstrip(c, str)
    end
  end
  return str
end

---Right strip given a leading string (or list of strings) within a string, if any.
--- ---
---@param char string[]|string
---@param str string
---@return string new_str
---@nodiscard
function M.rstrip(char, str)
  M.validate({
    char = { char, { "string", "table" } },
    str = { str, { "string" } },
  })
  if str == "" then
    return str
  end

  if type(char) == "table" then
    for _, c in ipairs(char) do
      if c:len() > str:len() then
        break
      end
      str = M.rstrip(c, str)
    end
  elseif vim.startswith(str:reverse(), char) and char:len() <= str:len() then
    str = M.lstrip(char, str:reverse()):reverse()
  end
  return str
end

---@param path string
---@param mods string
---@return string stripped_path
---@overload fun(path: string): stripped_path: string
---@nodiscard
function M.strip_slash(path, mods)
  M.validate({
    path = { path, { "string" } },
    mods = { mods, { "string", "nil" }, true },
  })

  local slash = M.is_windows() and "\\" or "/"
  return M.rstrip(
    slash,
    vim.fn.fnamemodify(
      M.rstrip(slash, vim.fn.fnamemodify(path, ":p")),
      (mods and mods ~= "") and mods or ":p"
    )
  )
end

---@generic T: table, V
---@param t T
---@param k string|integer
---@param v V
---@return V v
function M.rawset(t, k, v)
  rawset(t, k, v)
  return v
end

---@generic T: table, F, K, V
---@param t T<K, V>
---@param k K
---@param fallback F|fun(): raw: F
---@param is_rawset boolean
---@return F|V?
---@overload fun(t: T<K, V>, k: K): raw: V?
---@overload fun(t: T<K, V>, k: K, fallback: F): raw: F|V
---@overload fun(t: T<K, V>, k: K, fallback: F, is_rawset: false): raw: F|V
---@overload fun(t: T<K, V>, k: K, fallback: (fun(): raw: F), is_rawset: true): raw: F|V
function M.get(t, k, fallback, is_rawset)
  if is_rawset == nil then
    is_rawset = false
  end

  if k ~= nil then
    local raw = rawget(t, k) or nil --[[@as unknown|nil|?]]
    if raw ~= nil or fallback == nil then
      return raw
    end

    if is_rawset then
      ---@cast fallback fun(): any
      local _, res = pcall(fallback)
      return res
    end
    ---@cast fallback any
    return fallback
  end
end

return M
