--[[
@baysights
@WebhookUtil.luau
DEC. 2026
Sends messages and embeds to Discord webhooks from Roblox through Bay's webhook relay.

Discord rate-limits and refuses Roblox's shared IPs, so Discord webhook URLs are rewritten to the
relay. The relay queues posts, follows Discord's rate limits and retries, and in strict mode answers
with Discord's real status, so Send reports whether Discord actually accepted the post.

	local webhook = WebhookUtil.new("https://discord.com/api/webhooks/<id>/<token>")
	local ok, result = webhook:Send("Hello")          -- yields
	if ok then webhook:Edit(result.MessageIds, "Edited") end
--]]

local HttpService = game:GetService("HttpService")

local Embed = require(script.Embed)

export type Result = {
	Ok: boolean,
	MessageIds: { [number]: string }, -- message id per webhook url index, for Edit/Delete
	Errors: { [number]: string }, -- reason per failed webhook url index
}

local WebhookUtil = {}
WebhookUtil.__index = WebhookUtil

WebhookUtil.RelayBase = "http://45.77.195.168:3852"

local DISCORD_PREFIXES = {
	"https://discord.com/api/webhooks/",
	"https://discordapp.com/api/webhooks/",
	"https://canary.discord.com/api/webhooks/",
	"https://ptb.discord.com/api/webhooks/",
}

local function toRelay(url: string, relayBase: string?): string
	if not relayBase then
		return url
	end
	for _, prefix in DISCORD_PREFIXES do
		if string.sub(url, 1, #prefix) == prefix then
			return relayBase .. "/api/webhooks/" .. string.sub(url, #prefix + 1)
		end
	end
	return url
end

local function describe(status: number, body: string): string
	local okDecode, decoded = pcall(HttpService.JSONDecode, HttpService, body)
	local message = okDecode and typeof(decoded) == "table" and decoded.message or string.sub(body, 1, 120)
	return string.format("HTTP %d%s", status, if message and message ~= "" then ": " .. tostring(message) else "")
end

-- One HTTP call with a single retry if the relay itself could not be reached.
function WebhookUtil:_request(method: string, url: string, data: any?): (boolean, any)
	local request = {
		Url = url .. (if string.find(url, "?", 1, true) then "&" else "?") .. (if method == "POST" then "wait=true&strict=1" else "strict=1"),
		Method = method,
		Headers = { ["Content-Type"] = "application/json", ["X-Relay-Strict"] = "1" },
		Body = if data ~= nil then HttpService:JSONEncode(data) else nil,
	}
	local response
	for attempt = 1, 2 do
		local okCall, result = pcall(HttpService.RequestAsync, HttpService, request)
		if okCall then
			response = result
			break
		end
		if attempt == 2 then
			return false, "could not reach the webhook relay: " .. tostring(result)
		end
		task.wait(2)
	end
	if response.StatusCode >= 200 and response.StatusCode < 300 then
		local okDecode, decoded = pcall(HttpService.JSONDecode, HttpService, response.Body)
		return true, if okDecode then decoded else nil
	end
	return false, describe(response.StatusCode, response.Body)
end

local function normalise(data: any, custom: boolean?): any
	if custom then
		return data
	end
	if typeof(data) == "string" or typeof(data) == "number" or typeof(data) == "boolean" then
		return { content = tostring(data) }
	end
	return data
end

-- Posts to every webhook. Yields. Returns true only if Discord accepted it on every webhook.
function WebhookUtil:Send(data: any, custom: boolean?): (boolean, Result)
	data = normalise(data, custom)
	if typeof(data) == "table" and data.allowed_mentions == nil then
		data.allowed_mentions = { parse = {} }
	end
	local result: Result = { Ok = true, MessageIds = {}, Errors = {} }
	for index, url in self.WebhookUrls do
		local ok, body = self:_request("POST", url, data)
		if ok and typeof(body) == "table" and body.id then
			result.MessageIds[index] = tostring(body.id)
		elseif ok then
			result.MessageIds[index] = nil
		else
			result.Ok = false
			result.Errors[index] = body
			warn(string.format("[WebhookUtil] webhook %d failed: %s", index, tostring(body)))
		end
	end
	return result.Ok, result
end

local function eachMessage(self, messageIds: any, fn: (number, string, string) -> ())
	if typeof(messageIds) == "string" then
		messageIds = { messageIds }
	end
	for index, id in messageIds do
		local url = self.WebhookUrls[index]
		if url and id then
			fn(index, url, id)
		end
	end
end

-- Edits messages returned by Send (Result.MessageIds, or one id for the first webhook). Yields.
function WebhookUtil:Edit(messageIds: any, data: any, custom: boolean?): (boolean, Result)
	data = normalise(data, custom)
	local result: Result = { Ok = true, MessageIds = {}, Errors = {} }
	eachMessage(self, messageIds, function(index, url, id)
		local ok, body = self:_request("PATCH", url .. "/messages/" .. id, data)
		if ok then
			result.MessageIds[index] = id
		else
			result.Ok = false
			result.Errors[index] = body
			warn(string.format("[WebhookUtil] edit on webhook %d failed: %s", index, tostring(body)))
		end
	end)
	return result.Ok, result
end

function WebhookUtil:Delete(messageIds: any): (boolean, Result)
	local result: Result = { Ok = true, MessageIds = {}, Errors = {} }
	eachMessage(self, messageIds, function(index, url, id)
		local ok, body = self:_request("DELETE", url .. "/messages/" .. id)
		if not ok then
			result.Ok = false
			result.Errors[index] = body
		end
	end)
	return result.Ok, result
end

function WebhookUtil:CreateEmbed()
	return Embed.new(self)
end

-- options.Direct = true posts straight to Discord (Studio testing only; Discord blocks Roblox servers).
-- options.RelayBase overrides WebhookUtil.RelayBase.
function WebhookUtil.new(webhookUrls: any, options: { Direct: boolean?, RelayBase: string? }?)
	local self = setmetatable({}, WebhookUtil)
	local relayBase = if options and options.Direct then nil else (options and options.RelayBase or WebhookUtil.RelayBase)
	local urls = if typeof(webhookUrls) == "string" then { webhookUrls } elseif typeof(webhookUrls) == "table" then webhookUrls else {}
	self.WebhookUrls = {}
	for index, url in urls do
		self.WebhookUrls[index] = toRelay(url, relayBase)
	end
	return self
end

return WebhookUtil
