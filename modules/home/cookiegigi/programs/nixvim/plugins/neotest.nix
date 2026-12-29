_: {
  plugins = {
    neotest = {
      enable = true;

      settings = {
        output.open_on_run = false;
        quickfix.open = false;
        status.virtual_text = true;
      };
    };
  };

  keymaps = [
    {
      key = "<leader>ta";
      mode = "n";
      options.desc = "Run nearest test";
      action = "<cmd>lua require('neotest').run.run()<CR>";
    }
    {
      key = "<leader>tf";
      mode = "n";
      options.desc = "Run test file (skip long tests)";
      action = "<cmd>lua require('neotest').run.run({ vim.fn.expand('%'), extra_args = { '-m', 'not integration' } })<CR>";
    }
    {
      key = "<leader>td";
      mode = "n";
      options.desc = "Run test directory (skip long tests)";
      action = "<cmd>lua require('neotest').run.run({ vim.fn.getcwd(), extra_args = { '-m', 'not integration' } })<CR>";
    }
    {
      key = "<leader>tA";
      mode = "n";
      options.desc = "Run all tests (including integration)";
      action = "<cmd>lua require('neotest').run.run({ vim.fn.getcwd() , extra_args = { '-m', 'not integration' }})<CR>";
    }
    {
      key = "<leader>tr";
      mode = "n";
      options.desc = "Run last test";
      action = "<cmd>lua require('neotest').run.run_last()<CR>";
    }
    {
      key = "<leader>ts";
      mode = "n";
      options.desc = "Toggle test summary";
      action = "<cmd>lua require('neotest').summary.toggle()<CR>";
    }
    {
      key = "<leader>to";
      mode = "n";
      options.desc = "Show test output";
      action = "<cmd>lua require('neotest').output.open({ enter = true })<CR>";
    }
    {
      key = "<leader>tw";
      mode = "n";
      options.desc = "Toggle test watch (skip long tests)";
      action = "<cmd>lua require('neotest').watch.toggle({ vim.fn.expand('%'), extra_args = { '-m', 'not integration' } })<CR>";
    }
  ];
}
