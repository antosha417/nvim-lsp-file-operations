# nvim-lsp-file-operations

`nvim-lsp-file-operations` is a Neovim plugin that adds support for file operations using [built-in LSP support](https://neovim.io/doc/user/lsp/).

This plugin works by subscribing to events emitted by either of these plugins
(other integrations may be added if needed):

- [nvim-neo-tree/neo-tree.nvim](https://github.com/nvim-neo-tree/neo-tree.nvim)
- [nvim-tree/nvim-tree.lua](https://github.com/nvim-tree/nvim-tree.lua)
- [simonmclean/triptych.nvim](https://github.com/simonmclean/triptych.nvim)

<https://user-images.githubusercontent.com/14187674/211327507-39f21a74-0a43-43f0-ba3e-91109125286c.mp4>

---

## Features

Full implementation of all `workspace.fileOperations` for [the current LSP spec](https://microsoft.github.io/language-server-protocol/specifications/lsp/3.18/specification/):

- [`workspace/DidCreate`](https://microsoft.github.io/language-server-protocol/specifications/lsp/3.18/specification/#workspace_didCreateFiles)
- [`workspace/DidDelete`](https://microsoft.github.io/language-server-protocol/specifications/lsp/3.18/specification/#workspace_didDeleteFiles)
- [`workspace/DidRename`](https://microsoft.github.io/language-server-protocol/specifications/lsp/3.18/specification/#workspace_didRenameFiles) - Tested in:
  - [lua-language-server](https://github.com/LuaLS/lua-language-server)
  - [vtsls](https://github.com/yioneko/vtsls)
- [`workspace/WillCreate`](https://microsoft.github.io/language-server-protocol/specifications/lsp/3.18/specification/#workspace_willCreateFiles)
- [`workspace/WillDelete`](https://microsoft.github.io/language-server-protocol/specifications/lsp/3.18/specification/#workspace_willDeleteFiles)
- [`workspace/WillRename`](https://microsoft.github.io/language-server-protocol/specifications/lsp/3.18/specification/#workspace_willRenameFiles) - Tested in:
  - [basedpyright](https://docs.basedpyright.com/latest)
  - [metals](https://scalameta.org/metals/)
  - [rust-analyzer](https://rust-analyzer.github.io/)
  - [typescript-language-server](https://github.com/typescript-language-server/typescript-language-server)

**If you have use cases for any other operations please open an issue.**

---

## Table of Contents

- [Installation](#installation)
- [Setup](#setup)
  - [LSP Capabilities](#lsp-capabilities)
- [User Command](#user-command)
- [API](#api)
  - [`create()`](#create)
  - [`delete()`](#delete)
  - [`rename()`](#rename)
- [Contributing](#contributing)
- [Credits](#credits)
- [License](#license)

---

## Installation

> [!WARNING]
> **The order in which the plugins are loaded matters!**
>
> Avoid installing this plugin as a dependency for either `nvim-tree.lua`, `neo-tree` and/or `triptych`!
>
> For example, `neo-tree.nvim` must already be loaded before `nvim-lsp-file-operations` for this to work,
> so `nvim-lsp-file-operations` depends on `neo-tree.nvim`, not the other way around!

<details>
<summary><a href="https://github.com/lewis6991/pckr.nvim">pckr.nvim</a></summary>

```lua
require("pckr").add({
  "antosha417/nvim-lsp-file-operations",
  -- Uncomment whichever supported plugin(s) you use
  -- requires = {
  --   "nvim-tree/nvim-tree.lua",
  --   "nvim-neo-tree/neo-tree.nvim",
  --   "simonmclean/triptych.nvim"
  -- },
  config = function()
    require("lsp-file-operations").setup()
  end,
})
```

</details>
<details>
<summary><a href="https://github.com/folke.lazy.nvim">lazy.nvim</a></summary>

```lua
return {
  {
    "antosha417/nvim-lsp-file-operations",
    -- cmd = 'LFO', -- Uncomment this if you wish to lazy-load by using the `:LFO` user command

    -- Uncomment whichever supported plugin(s) you use
    -- dependencies = {
    --   "nvim-tree/nvim-tree.lua",
    --   "nvim-neo-tree/neo-tree.nvim",
    --   "simonmclean/triptych.nvim"
    -- },
    config = function()
      require("lsp-file-operations").setup()
    end,
  },
}
```

</details>
<details>
<summary><a href="https://neovim.io/doc/user/pack/#_plugin-manager"><code>vim.pack</code></a></summary>

```lua
vim.pack.add({
  { src = "https://github.com/antosha417/nvim-lsp-file-operations" },

  -- Uncomment whichever supported plugin(s) you use
  -- { src = "https://github.com/nvim-tree/nvim-tree.lua" },
  -- { src = "https://github.com/nvim-neo-tree/neo-tree.nvim" },
  -- { src = "https://github.com/simonmclean/triptych.nvim" },
})

require("lsp-file-operations").setup()
```

</details>

---

## Setup

To configure the plugin, you must call `setup()`:

```lua
require("lsp-file-operations").setup()
```

<details>
<summary><b><ins>Default Options</ins></b></summary>

```lua
{
  -- If `true`, allows the plugin to handle auto-saving after making LSP operations
  auto_save = false,

  -- Used to see debug logs, located at `vim.fn.stdpath("cache") .. "/lsp-file-operations.log"`
  debug = false,

  -- Select which file operations to enable
  operations = {
    didCreateFiles = true,
    didDeleteFiles = true,
    didRenameFiles = true,
    willCreateFiles = true,
    willDeleteFiles = true,
    willRenameFiles = true,
  },

  -- How long to wait (in milliseconds) for file rename information before cancelling
  timeout_ms = 10000,
}
```

</details>

### LSP Capabilities

Some LSP servers also expect to be informed about the extended client capabilities.
Follow any of the instructions below based on your Neovim version:

<details>
<summary>Neovim <code>v0.11</code> or later</summary>

You can use [`vim.lsp.config()`](https://neovim.io/doc/user/lsp/#vim.lsp.config()) to set the global capabilities for every server:

```lua
-- Set global defaults for all servers
vim.lsp.config("*", {
  capabilities = vim.tbl_deep_extend(
    "force",
    vim.lsp.protocol.make_client_capabilities(),
    -- ANY OTHER CAPABILITIES. e.g. for `blink.cmp`, etc.
    require("lsp-file-operations").default_capabilities()
  )
})
```

</details>
<details>
<summary>Neovim older than <code>v0.11</code></summary>

If you use [nvim-lspconfig](https://github.com/neovim/nvim-lspconfig) you can configure the default client capabilities for all servers:

```lua
local lspconfig = require("lspconfig")

-- Set global defaults for all servers
lspconfig.util.default_config = vim.tbl_deep_extend(
  "force",
  lspconfig.util.default_config,
  {
    capabilities = vim.tbl_deep_extend(
      "force",
      vim.lsp.protocol.make_client_capabilities(),
      -- ANY OTHER CAPABILITIES. e.g. for `blink.cmp`, etc.
      require("lsp-file-operations").default_capabilities()
    )
  }
)
```

</details>

---

## User Command

> [!NOTE]
> _The command comes with `<Tab>` completion aswell._

This plugin comes with the `:LFO` user command:

```vim
:LFO create <PATH/TO/FILE>                         " Create a file in the current workspace
:LFO delete <PATH/TO/FILE>                         " Delete a file in the current workspace
:LFO rename <PATH/TO/NEW_FILE>                     " Rename the current buffer's file to the new path
:LFO rename <PATH/TO/OLD_FILE> <PATH/TO/NEW_FILE>  " Rename an existing file path to a new path
:LFO log                                           " Opens log file in a new tab
```

---

## API

You can also trigger any of these events manually from the main module.
Credits to [@Crysthamus](https://github.com/Crysthamus) as the implementation was based on theirs.

### `create()`

You can now trigger a workspace event for file creation (`willCreate`, then `didCreate`):

```lua
require("lsp-file-operations").create("<PATH/TO/FILE>")
```

- If the desired path already exists, but you wish to overwrite it, you must pass
  `{ overwrite = true }` as a second argument:

  ```lua
  require("lsp-file-operations").create("<PATH/TO/FILE>", { overwrite = true })
  ```

- If the desired path is intended to be a directory, you must pass `{ dir = true }` as
  a second argument:

  ```lua
  require("lsp-file-operations").create("<PATH/TO/DIR>", { dir = true })
  ```

- You can combine both options in case you're trying to overwrite a directory:

  ```lua
  require("lsp-file-operations").create("<PATH/TO/DIR>", { dir = true, overwrite = true })
  ```

### `delete()`

You can now trigger a workspace event for file deletion (`willDelete` and `didDelete`):

```lua
require("lsp-file-operations").delete("<PATH/TO/FILE>")
```

### `rename()`

You can now trigger a workspace event for file renaming (`willRename` and `didRename`):

```lua
-- Renames the current file
require("lsp-file-operations").rename(
  "<PATH/TO/NEW_FILE>" -- `new_name`
)

-- Renames the first file into the second one
require("lsp-file-operations").rename(
  "<PATH/TO/OLD_FILE>", -- `old_name`
  "<PATH/TO/NEW_FILE>" -- `new_name`
)
```

---

## Contributing

Pull Requests are always welcome.

This project uses [StyLua](https://github.com/JohnnyMorganz/StyLua). Before committing first install StyLua,
then make sure to run the following command:

```sh
stylua .
```

---

## Credits

Thanks to [@Crysthamus](https://github.com/Crysthamus) for their improvements in [Crysthamus/nvim-file-operations](https://github.com/Crysthamus/nvim-file-operations).
Check their repository for an alternative!

---

## License

[Apache-2.0](https://github.com/antosha417/nvim-lsp-file-operations/blob/master/LICENSE)
