---@module "lsp-file-operations._meta"

local MAX_SIZE = 1048576 -- 1MiB
local OUTPUT = vim.fs.joinpath(vim.fn.stdpath("cache"), "lsp-file-operations", "log")
local uv = vim.uv or vim.loop

---@enum LFO.LogLevelEnum
local levels = {
  debug = vim.log.levels.DEBUG,
  error = vim.log.levels.ERROR,
  info = vim.log.levels.INFO,
  warn = vim.log.levels.WARN,
}

local timer = nil ---@type uv.uv_timer_t|nil|?
local log_tab = nil ---@type integer|nil|?
local log_bufnr = nil ---@type integer|nil|?
local log_win = nil ---@type integer|nil|?

---@generic T: table, F
---@param t T
---@param k any
---@param fallback F
---@return F fallback
local function get(t, k, fallback)
  local Util = require("lsp-file-operations.util")
  return Util.get(t, k, function()
    return Util.rawset(t, k, fallback)
  end, true)
end

---@param msg string
local function write_output(msg)
  local Util = require("lsp-file-operations.util")
  Util.validate({ msg = { msg, { "string" } } })

  local stat = uv.fs_stat(OUTPUT)
  if stat then
    assert(stat.type ~= "directory", ("Log file is a directory: `%s`"):format(OUTPUT))
  end

  local fd ---@type integer|nil|?
  if not stat then
    local parent = Util.strip_slash(OUTPUT, ":h")
    if vim.fs and vim.fs.mkdir then
      vim.fs.mkdir(parent, { mode = Util.fmode("755"), parents = true })
    else
      assert(
        vim.fn.mkdir(parent, "p") == 1,
        ("Unable to create parent directories for log file: `%s`"):format(parent)
      )
    end

    fd = assert(uv.fs_open(OUTPUT, "w", Util.fmode("644")), "Unable to create log file")
    assert(uv.fs_close(fd), "Unable to close file descriptor for log file")
  end

  fd = assert(uv.fs_open(OUTPUT, "r", Util.fmode("644")), "Unable to open log file for reading")
  stat = uv.fs_stat(OUTPUT)
  local data = nil ---@type string|nil|?
  if stat then
    data = assert(uv.fs_read(fd, stat.size), "Unable to read data from log file")
  end
  assert(uv.fs_close(fd), "Unable to close file descriptor for log file")

  if data then
    fd = assert(uv.fs_open(OUTPUT, "w", Util.fmode("664")), "Unable to open log file for writing")
    assert(
      uv.fs_write(fd, ("%s%s%s"):format(data, data ~= "" and "\n" or "", msg)),
      "Unable to write data to log file"
    )
    assert(uv.fs_close(fd), "Unable to close file descriptor for log file")
  end
end

local level = "error" ---@type LFO.Log.LogLevels

---@class LFO.Log
local M = {}

setmetatable(M, {
  __index = function(self, k)
    local Util = require("lsp-file-operations.util")
    local raw = Util.get(self, k)
    if raw ~= nil then
      return raw
    end

    if type(k) ~= "string" then
      return
    end

    ---@cast k string
    if k == "log_bufnr" then
      return log_bufnr
    end
    if k == "log_tab" then
      return log_tab
    end
    if k == "log_win" then
      return log_win
    end
  end,
})

local function timer_cb()
  local stat = uv.fs_stat(OUTPUT)
  if stat and stat.size > MAX_SIZE then -- NOTE: Logfile is only created on first write
    assert(stat.type == "file", "Log file is not a file")
    local fd = assert(
      uv.fs_open(OUTPUT, "w", require("lsp-file-operations.util").fmode("644")),
      "Unable to open log file"
    )
    assert(uv.fs_ftruncate(fd, 0), "Logfile could not be cleared")
    assert(uv.fs_close(fd), "Unable to close file descriptor for log file")
  end
end

function M.open()
  if log_tab and log_win and log_bufnr then
    return
  end

  if log_tab then
    log_tab = nil
  end
  if log_bufnr then
    if vim.api.nvim_buf_is_valid(log_bufnr) then
      vim.api.nvim_buf_delete(log_bufnr, { force = true })
    end
    log_bufnr = nil
  end
  if log_win then
    if vim.api.nvim_win_is_valid(log_win) then
      vim.api.nvim_win_close(log_win, true)
    end
    log_win = nil
  end

  local stat = assert(uv.fs_stat(OUTPUT), "Unable to find log file")
  local fd = assert(
    uv.fs_open(OUTPUT, "r", require("lsp-file-operations.util").fmode("644")),
    "Unable to open log file"
  )
  local data = assert(uv.fs_read(fd, stat.size), "Unable to read contents from log file")
  assert(uv.fs_close(fd), "Unable to close file descriptor for log file")

  log_bufnr = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_lines(log_bufnr, 0, -1, true, vim.split(data, "\n", { trimempty = false }))
  vim.api.nvim_buf_set_name(log_bufnr, "LFO Log")

  vim.bo[log_bufnr].ft = "log"
  vim.bo[log_bufnr].bt = "nofile"
  vim.bo[log_bufnr].modified = false
  vim.bo[log_bufnr].modifiable = false

  log_tab = vim.api.nvim_open_tabpage(log_bufnr, true, { after = -1 })
  log_win = vim.api.nvim_get_current_win()

  vim.wo[log_win].wrap = false
  vim.wo[log_win].list = false
  vim.wo[log_win].nu = false
  vim.wo[log_win].colorcolumn = ""
  vim.wo[log_win].foldenable = false
  vim.wo[log_win].signcolumn = "no"

  vim.keymap.set("n", "q", M.close, { noremap = true })
end

function M.close()
  if not (log_tab or log_win or log_bufnr) then
    return
  end

  if log_bufnr and vim.api.nvim_buf_is_valid(log_bufnr) then
    vim.api.nvim_buf_delete(log_bufnr, { force = true })
  end
  if log_tab and vim.api.nvim_get_current_tabpage() == log_tab then
    vim.cmd.tabclose({ bang = true })
  end

  log_bufnr, log_tab, log_win = nil, nil, nil
end

function M.toggle()
  ((log_tab and log_bufnr and log_win) and M.close or M.open)()
end

---@param lvl LFO.Log.LogLevels|1|2|3|4
function M.set_level(lvl)
  require("lsp-file-operations.util").validate({ lvl = { lvl, { "string", "number" } } })

  assert(
    vim.list_contains({ "debug", "error", "info", "warn", 1, 2, 3, 4 }, lvl),
    "Level is not valid"
  )

  if vim.list_contains({ 1, 2, 3, 4 }, lvl) then
    for k, v in pairs(levels) do
      if v == lvl then
        lvl = k
        break
      end
    end
  end
  level = lvl --[[@as LFO.Log.LogLevels]]
end

---@param lvl LFO.Log.LogLevels
---@param notify? boolean
---@return fun(...: any) cb
local function gen_log_func(lvl, notify)
  local Util = require("lsp-file-operations.util")
  Util.validate({
    lvl = { lvl, { "string" } },
    notify = { notify, { "boolean", "nil" }, true },
  })
  if notify == nil then
    notify = false
  end

  return function(...)
    local msg = ""
    for i = 1, select("#", ...) do
      local arg = select(i, ...)
      msg = ("%s %s"):format(
        msg,
        arg == nil and "nil"
          or (
            type(arg) == "string" and arg
            or (
              (type(arg) == "boolean" or type(arg) == "number") and tostring(arg)
              or vim.inspect(arg, { newline = " ", indent = "" })
            )
          )
      )
    end

    if msg == "" then -- NOTE: Avoid notifying on empty output
      return
    end

    msg = Util.lstrip(" ", msg)
    vim.schedule(function() -- HACK: Use `vim.schedule()` to avoid mangling the output of tests
      local date = os.date("*t") --[[@as osdate]]
      local txt = notify and ("[nvim-lsp-file-operations]: %s"):format(msg)
        or ("[nvim-lsp-file-operations] [%s %d-%d-%d %02d:%02d:%02d]: %s"):format(
          lvl:upper(),
          date.year,
          date.month,
          date.day,
          date.hour,
          date.min,
          date.sec,
          msg
        )

      write_output(txt)

      if levels[level] <= levels[lvl] or notify then
        vim.notify(txt, levels[lvl])
      end
    end)
  end
end

M.debug = gen_log_func("debug")
M.error = gen_log_func("error")
M.info = gen_log_func("info")
M.notify_debug = gen_log_func("debug", true)
M.notify_error = gen_log_func("error", true)
M.notify_info = gen_log_func("info", true)
M.notify_warn = gen_log_func("warn", true)
M.warn = gen_log_func("warn")

---@param logfile? string
function M.setup(logfile)
  local Util = require("lsp-file-operations.util")
  Util.validate({ logfile = { logfile, { "string", "nil" }, true } })

  OUTPUT = (logfile and logfile ~= "") and logfile or OUTPUT

  local parent = Util.strip_slash(OUTPUT, ":h")
  if vim.fs and vim.fs.mkdir then
    vim.fs.mkdir(parent, { mode = Util.fmode("755"), parents = true })
  else
    assert(
      vim.fn.mkdir(parent, "p") == 1,
      ("Unable to create parent directories for log file: `%s`"):format(parent)
    )
  end

  if not timer then
    timer = assert(uv.new_timer(), "Unable to create new timer")
    timer:start(30000, 30000, timer_cb)

    vim.api.nvim_create_autocmd("VimLeavePre", {
      group = vim.api.nvim_create_augroup("LFOTimer", { clear = true }),
      once = true,
      callback = function()
        if timer then
          if not timer:is_closing() then
            assert(timer:stop(), "Unable to stop log timer")
          end
          timer = nil
        end
      end,
    })

    vim.g.lfo_log_setup = 1
  end
end

return M
