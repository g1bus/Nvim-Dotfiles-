-- AI code prediction (ghost text), via minuet-ai.nvim.
--
-- Chosen over Copilot/Codeium because it needs no Node (npm isn't installed) and no
-- proprietary daemon -- it is curl + whichever model you point it at. It stays
-- disabled until a backend exists, so this file is inert on a fresh machine:
--
--   * ANTHROPIC_API_KEY set  -> Claude Haiku (best VHDL quality; paid API)
--   * `ollama` installed     -> local model, offline and free (qwen2.5-coder)
--
-- Suggestions appear as ghost text in VHDL buffers automatically (other filetypes:
-- press <M-]> to ask). Keys: <Tab> or <M-A> accept all, <M-a> accept one line,
-- <M-]>/<M-[> cycle / request, <M-e> dismiss. `:Minuet virtualtext toggle` turns it off.

local ollama_model = vim.g.minuet_ollama_model or "qwen2.5-coder:1.5b"
local use_claude = (vim.env.ANTHROPIC_API_KEY or "") ~= ""
local use_ollama = not use_claude and vim.fn.executable("ollama") == 1

-- Ollama may be installed but not running; don't fire requests (and error
-- notifications) at a dead port. Re-probe at most every 30s, asynchronously.
local ollama_up, last_probe = false, -math.huge
local function ollama_ready()
  local now = vim.uv.now()
  if now - last_probe > 30000 then
    last_probe = now
    vim.system({ "curl", "-s", "-o", "/dev/null", "-m", "1", "http://localhost:11434/api/tags" }, {}, function(r)
      ollama_up = r.code == 0
    end)
  end
  return ollama_up
end

return {
  {
    "milanglacier/minuet-ai.nvim",
    enabled = use_claude or use_ollama,
    event = "InsertEnter",
    cmd = "Minuet",
    dependencies = { "nvim-lua/plenary.nvim" },
    opts = function()
      local opts = {
        virtualtext = {
          auto_trigger_ft = { "vhdl" },
          keymap = {
            accept = "<M-A>",
            accept_line = "<M-a>",
            next = "<M-]>",
            prev = "<M-[>",
            dismiss = "<M-e>",
          },
          show_on_completion_menu = false,
        },
        throttle = 1000,
        debounce = 400,
        notify = "warn",
      }
      if use_claude then
        opts.provider = "claude"
        opts.request_timeout = 3
        opts.n_completions = 1
        opts.context_window = 12000
      else
        opts.provider = "openai_fim_compatible"
        opts.n_completions = 1 -- one request at a time; local models are slow
        opts.context_window = 1024 -- raise if your machine keeps up
        opts.request_timeout = 5
        opts.enable_predicates = { ollama_ready }
        opts.provider_options = {
          openai_fim_compatible = {
            api_key = "TERM", -- Ollama needs no key; any set env var satisfies minuet
            name = "Ollama",
            end_point = "http://localhost:11434/v1/completions",
            model = ollama_model,
            optional = { max_tokens = 64, top_p = 0.9 },
          },
        }
      end
      return opts
    end,
    config = function(_, opts)
      require("minuet").setup(opts)
      -- Let LazyVim's <Tab> accept a visible suggestion (same hook the Copilot extra uses).
      LazyVim.cmp.actions.ai_accept = function()
        local vt = require("minuet.virtualtext")
        if vt.action.is_visible() then
          LazyVim.create_undo()
          vt.action.accept()
          return true
        end
      end
    end,
  },
}
