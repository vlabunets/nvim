-- File filter "pipe" for the snacks grep and files pickers.
--
-- Two or more spaces end the search text; everything after them is a list of file filters:
--
--   auth  *.spec.ts          only *.spec.ts files
--   auth  *.ts !*.spec.ts    .ts files, but not specs
--   auth  components         no glob characters -> *components* (file or directory names)
--   auth  src/**/*.ts        a glob with "/" matches the path relative to the cwd
--
-- grep:  the filters become ripgrep -g globs (snacks' own "pattern -- <rg args>" syntax still
--        works and is left untouched).
-- files: the text before the spaces is fuzzy-matched as usual; files are filtered by the globs.
-- grep_buffers: filtered like files, because rg ignores -g for files passed to it by name.

local M = {}

---@param token string
---@return string glob, boolean negated
local function to_glob(token)
	local neg, body = token:match("^(!?)(.*)$")
	if not body:find("[%*%?%[{/]") then
		body = "*" .. body .. "*"
	end
	return body, neg == "!"
end

---@param str string
---@return string text, string[] tokens
local function split(str)
	local text, rest = str:match("^(.-)%s%s+(.-)%s*$")
	if not text or rest == "" then
		return str, {}
	end
	local tokens = {}
	for token in rest:gmatch("%S+") do
		if token ~= "!" then
			tokens[#tokens + 1] = token
		end
	end
	return text, tokens
end

--- snacks' own "pattern -- <rg args>" syntax
---@param search string
local function has_rg_args(search)
	return search:find("%s%-%-%s") or search:find("%s%-%-$")
end

--- grep: "auth  *.spec.ts" -> "auth -- -g *.spec.ts"
---@type fun(picker:snacks.Picker, filter:snacks.picker.Filter):boolean?
function M.grep_transform(_, filter)
	local search = filter.search
	if has_rg_args(search) then
		return
	end
	local text, tokens = split(search)
	if text == "" or #tokens == 0 then
		return
	end
	local args = {}
	for _, token in ipairs(tokens) do
		local glob, neg = to_glob(token)
		args[#args + 1] = "-g " .. (neg and "!" or "") .. glob
		-- rg include globs only match files; a plain word should also match a directory name
		-- (excludes already prune matching directories)
		if not neg and glob ~= token and not token:find("[%*%?%[{/]") then
			args[#args + 1] = "-g **/" .. glob .. "/**"
		end
	end
	filter.search = text .. " -- " .. table.concat(args, " ")
end

---@param tokens string[]
---@return fun(rel:string):boolean
local function compile(tokens)
	local rules = {} ---@type {lpeg:vim.lpeg.Pattern, neg:boolean, segment:boolean}[]
	for _, token in ipairs(tokens) do
		local glob, neg = to_glob(token)
		-- without a "/" the glob is tested against each path segment (file or directory), like rg -g
		rules[#rules + 1] = { lpeg = vim.glob.to_lpeg(glob), neg = neg, segment = not glob:find("/") }
	end
	---@param rule {lpeg:vim.lpeg.Pattern, segment:boolean}
	local function hit(rule, rel)
		if not rule.segment then
			return rule.lpeg:match(rel) ~= nil
		end
		for seg in rel:gmatch("[^/]+") do
			if rule.lpeg:match(seg) then
				return true
			end
		end
		return false
	end
	return function(rel)
		local has_include, included = false, false
		for _, rule in ipairs(rules) do
			if rule.neg then
				if hit(rule, rel) then
					return false
				end
			else
				has_include = true
				included = included or hit(rule, rel)
			end
		end
		return included or not has_include
	end
end

--- Strip the filters from `filter[field]` and keep them on the filter for M.files_item
---@param picker snacks.Picker
---@param filter snacks.picker.Filter
---@param field "pattern"|"search"
---@return boolean changed
local function strip_filters(picker, filter, field)
	local text, tokens = filter[field], {}
	if field == "pattern" or not has_rg_args(text) then
		text, tokens = split(text)
	end
	filter[field] = text
	local key = table.concat(tokens, " ")
	filter.file_globs = #tokens > 0 and compile(tokens) or nil
	-- re-run the finder only when the filters change, not on every keystroke
	local changed = picker.file_globs_key ~= key
	picker.file_globs_key = key
	return changed
end

--- files: the filters follow the fuzzy pattern
---@type fun(picker:snacks.Picker, filter:snacks.picker.Filter):boolean?
function M.files_transform(picker, filter)
	return strip_filters(picker, filter, "pattern")
end

--- grep_buffers: the filters follow the live search
---@type fun(picker:snacks.Picker, filter:snacks.picker.Filter):boolean?
function M.grep_buffers_transform(picker, filter)
	return strip_filters(picker, filter, "search")
end

--- files, grep_buffers: item transform that drops files not matching the filters.
--- `base` is the source's own transform (for example "unique_file" in the smart picker).
---@param base? string|snacks.picker.transform
---@return snacks.picker.transform
function M.files_item(base)
	return function(item, ctx)
		local match = ctx.filter.file_globs
		if match then
			local path = Snacks.picker.util.path(item)
			if not path then
				return false
			end
			local cwd = ctx.filter.cwd
			local rel = path:sub(1, #cwd + 1) == cwd .. "/" and path:sub(#cwd + 2) or path
			if not match(rel) then
				return false
			end
		end
		if type(base) == "string" then
			base = require("snacks.picker.transform")[base]
		end
		if base then
			return base(item, ctx)
		end
	end
end

return M
