
local lib = require("neotest.lib")
local logger = require("neotest.logging")
local adapter = { name = "neotest-julia" }

adapter.root = function(path)
  -- TODO: smarter project root detection
  return lib.files.match_root_pattern("Project.toml")(path)
    or vim.fn.getcwd()
end

adapter.is_test_file = function(file_path)
  return vim.endswith(file_path, "_test.jl")
      or vim.endswith(file_path, "test_.jl")
      or file_path:match("/test/.*%.jl$") ~= nil
end

adapter.filter_dir = function(name)
  return name ~= "node_modules"
end

adapter.discover_positions = function(path)
  local query = [[
  ((macrocall_expression
    (macro_identifier
      (identifier) @macro.name)
    (macro_argument_list
      (string_literal) @test.name
      (compound_statement) @test.item))
  (#eq? @macro.name "testitem"))
]]
  return lib.treesitter.parse_positions(path, query, {
    position_type = "test",
    -- extracts the content of the string literal as the test name
    build_position = function(file_path, source, captured_nodes)
      local name_node = captured_nodes["test.name"]
      local item_node = captured_nodes["test.item"]
      local name = vim.treesitter.get_node_text(name_node, source)
      local code = vim.treesitter.get_node_text(item_node, source)
      -- strip surrounding quotes
      name = name:gsub('^"', ""):gsub('"$', "")
      local range = { item_node:range() }
      return {
        type = "test",
        path = file_path,
        name = name,
        range = range,
        code = code
      }
    end,
  })
end

adapter.build_spec = function(args)
  local position = args.tree:data()
  logger.debug("neotest-julia: building spec for", position.name)

  local root = adapter.root(position.path)
  -- local test_env = root .. "/test"
  -- print(test_env)
  -- Write a small bootstrap script to a temp file
  local test_code = string.format([[
    using TestItemRunner
    @run_package_tests filter=ti -> ti.name == "%s"
  ]], position.name)

  local tmp = root .. "tmp-test" .. ".jl"
  lib.files.write(tmp, test_code)

  return {
    command = {
      "julia",
      "--project=" .. root,
      tmp,
    },
    context = { tmp = tmp },
  }
end

adapter.results = function(spec, result, tree)
  -- Clean up temp file
  -- if spec.context and spec.context.tmp then
  --   vim.fn.delete(spec.context.tmp)
  -- end

  local position = tree:data()
  local output = lib.files.read(result.output)
  logger.debug("neotest-julia: raw output\n", output)
  local status
  if result.code == 0 then
    status = "passed"
  else
    status = "failed"
  end

  return {
    [position.id] = {
      status = status,
      short = output:match("Test Summary.+") or "",
      output = result.output,
    },
  }
end

return adapter
