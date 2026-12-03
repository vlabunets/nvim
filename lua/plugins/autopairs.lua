return {
  {
    'windwp/nvim-autopairs',
    event = 'InsertEnter',
    opts = {
      check_ts = true, -- use treesitter to skip pairing inside strings
      fast_wrap = {},  -- <M-e> wraps the text after the cursor
    },
    config = function(_, opts)
      local npairs = require('nvim-autopairs')
      local Rule = require('nvim-autopairs.rule')
      local cond = require('nvim-autopairs.conds')
      npairs.setup(opts)

      -- Pad inside brackets: {|} + space = { | }. Not in markdown, where it breaks `- [ ]`.
      npairs.add_rule(Rule(' ', ' ', '-markdown')
        :with_pair(function(o)
          return vim.tbl_contains({ '()', '[]', '{}' }, o.line:sub(o.col - 1, o.col))
        end)
        :with_move(cond.none())
        :with_cr(cond.none())
        :with_del(function(o)
          local col = vim.api.nvim_win_get_cursor(0)[2]
          return vim.tbl_contains({ '(  )', '[  ]', '{  }' }, o.line:sub(col - 1, col + 2))
        end))

      -- Typing the closing bracket jumps over the padding too: { a| } + } = { a }|
      -- Enter drops the padding and opens a block, like it does in {|}
      for _, b in ipairs({ { '(', ')' }, { '[', ']' }, { '{', '}' } }) do
        npairs.add_rule(Rule(b[1] .. ' ', ' ' .. b[2], '-markdown')
          :with_pair(cond.none())
          :with_move(function(o) return o.char == b[2] end)
          :with_del(cond.none())
          :use_key(b[2])
          :replace_map_cr(function() return '<C-c>2xi<CR><C-c>O' end))
      end
    end,
  },
}
