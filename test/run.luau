-- Lune tests for WebhookUtil. Loads the Roblox modules with a small shim for game/script/task.
--   lune run test/run.luau                    unit tests against fake HTTP
--   lune run test/run.luau <relayBase> <url>  plus a live run through a relay to a Discord webhook
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local net = require("@lune/net")
local process = require("@lune/process")
local serde = require("@lune/serde")
local task = require("@lune/task")

local root = string.match(process.args[0] or "", "^(.*)[/\\]test[/\\]") or "."
local fake = nil -- function(request) -> response, set per unit test
local requests = {}

local HttpService = {
	JSONEncode = function(_, value) return serde.encode("json", value) end,
	JSONDecode = function(_, text) return serde.decode("json", text) end,
	RequestAsync = function(_, request)
		table.insert(requests, request)
		if fake then
			return fake(request)
		end
		local response = net.request({ url = request.Url, method = request.Method, headers = request.Headers, body = request.Body })
		return { StatusCode = response.statusCode, Body = response.body, Success = response.ok }
	end,
}

local function load(file, env)
	return luau.load(fs.readFile(root .. "/" .. file), { debugName = file, environment = env })()
end
local env = {
	game = { GetService = function() return HttpService end },
	task = { wait = function() end },
	warn = function() end,
}
local Embed = load("Embed.luau", env)
env.script = { Embed = "Embed" }
env.require = function(name)
	assert(name == "Embed")
	return Embed
end
local WebhookUtil = load("init.luau", env)

local passed, failed = 0, 0
local function check(name, condition, detail)
	if condition then
		passed += 1
		print("ok   " .. name)
	else
		failed += 1
		print("FAIL " .. name .. (if detail then " (" .. tostring(detail) .. ")" else ""))
	end
end

local URL = "https://discord.com/api/webhooks/1100137903939670197/abcdefghijklmnopqrstuvwxyz0123456789"

-- Unit tests
do
	local w = WebhookUtil.new(URL, { RelayBase = "http://relay" })
	check("discord url rewritten to relay", w.WebhookUrls[1] == "http://relay/api/webhooks/1100137903939670197/abcdefghijklmnopqrstuvwxyz0123456789", w.WebhookUrls[1])
	check("direct mode keeps discord url", WebhookUtil.new(URL, { Direct = true }).WebhookUrls[1] == URL)

	requests = {}
	fake = function() return { StatusCode = 200, Body = '{"id":"555"}' } end
	local ok, result = w:Send("hello")
	check("send ok returns message id", ok and result.MessageIds[1] == "555", result.Errors[1])
	check("send asks for strict + wait", string.find(requests[1].Url, "?wait=true&strict=1", 1, true) ~= nil, requests[1].Url)
	check("send blocks mentions", string.find(requests[1].Body, '"allowed_mentions"', 1, true) ~= nil)

	fake = function() return { StatusCode = 404, Body = '{"message":"Unknown Webhook","code":10015}' } end
	ok, result = w:Send("hello")
	check("discord refusal is reported", not ok and result.Errors[1] == "HTTP 404: Unknown Webhook", result.Errors[1])

	local calls = 0
	fake = function() calls += 1; error("HttpError: ConnectFail") end
	ok, result = w:Send("hello")
	check("unreachable relay is retried once then reported", not ok and calls == 2 and string.find(result.Errors[1], "could not reach", 1, true) ~= nil, result.Errors[1])

	requests = {}
	fake = function() return { StatusCode = 200, Body = '{"id":"555"}' } end
	ok = w:Edit({ "555" }, "edited")
	check("edit patches the message", ok and requests[1].Method == "PATCH" and string.find(requests[1].Url, "/messages/555?strict=1", 1, true) ~= nil, requests[1].Url)

	requests = {}
	local e = w:CreateEmbed():SetTitle(string.rep("A", 300)):SetDescription("d")
	for i = 1, 30 do
		e:AddField("f" .. i, string.rep("v", 1000))
	end
	ok = e:Send()
	local sent = serde.decode("json", requests[1].Body).embeds[1]
	local total = #sent.title + #sent.description
	for _, f in sent.fields do
		total += #f.name + #f.value
	end
	check("embed title trimmed to 256", utf8.len(sent.title) == 256, utf8.len(sent.title))
	check("embed capped at 25 fields", #sent.fields == 25, #sent.fields)
	check("embed total under 6000", total <= 6000, total)
	check("empty field value replaced", (w:CreateEmbed():AddField("x", "")).embedData.fields[1].value == "\u{200B}")
	fake = nil
end

-- Live run
local relayBase, liveUrl = process.args[1], process.args[2]
if relayBase and liveUrl then
	local w = WebhookUtil.new(liveUrl, { RelayBase = relayBase })
	local ok, result = w:CreateEmbed()
		:SetTitle("[dev test] WebhookUtil 0.1.0 " .. string.rep("long agenda title ", 20))
		:SetDescription("Embed sent from Lune through the new relay. It will be edited, then deleted.")
		:SetColor("#5865F2")
		:SetTimestamp()
		:Send()
	check("live send accepted by Discord", ok and result.MessageIds[1] ~= nil, result.Errors[1])
	if ok then
		local okEdit = w:CreateEmbed():SetTitle("[dev test] WebhookUtil edit worked"):SetColor(0x57F287):Edit(result.MessageIds)
		check("live edit accepted", okEdit)
		task.wait(3)
		check("live delete accepted", (w:Delete(result.MessageIds)))
	end
	local bad = WebhookUtil.new(string.gsub(liveUrl, "/[%w_-]+$", "/" .. string.rep("x", 68)), { RelayBase = relayBase })
	local okBad, badResult = bad:Send("should fail")
	check("live bad token reported as failure", not okBad and string.find(badResult.Errors[1] or "", "HTTP 401", 1, true) ~= nil, badResult.Errors[1])
end

print(string.format("%d passed, %d failed", passed, failed))
process.exit(if failed == 0 then 0 else 1)
