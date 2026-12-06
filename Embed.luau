-- Embed builder. Text is trimmed to Discord's limits, so an over-long value never makes Discord
-- reject the whole post.
local Embed = {}
Embed.__index = Embed

local LIMITS = { title = 256, description = 4096, fieldName = 256, fieldValue = 1024, footer = 2048, author = 256, fields = 25, total = 6000 }

local function trim(text: string, limit: number): string
	local length = utf8.len(text)
	if length == nil then -- not valid UTF-8: trim by bytes
		return if #text <= limit then text else string.sub(text, 1, limit - 3) .. "..."
	end
	if length <= limit then
		return text
	end
	return string.sub(text, 1, utf8.offset(text, limit - 2) - 1) .. "..."
end

export type Embed = typeof(setmetatable({} :: { embedData: { [string]: any }, WebhookUtil: any }, Embed))

function Embed:SetTitle(title: string): Embed
	assert(type(title) == "string", "Title must be a string")
	self.embedData.title = trim(title, LIMITS.title)
	return self
end

function Embed:SetURL(url: string): Embed
	assert(type(url) == "string", "URL must be a string")
	self.embedData.url = url
	return self
end

function Embed:SetDescription(description: string): Embed
	assert(type(description) == "string", "Description must be a string")
	self.embedData.description = trim(description, LIMITS.description)
	return self
end

function Embed:SetColor(color: number | string): Embed
	assert(type(color) == "number" or type(color) == "string", "Color must be a number or string")
	local colorValue = tonumber(color) or tonumber(tostring(color):gsub("^#", ""), 16)
	self.embedData.color = math.clamp(colorValue or 0, 0, 0xFFFFFF)
	return self
end

function Embed:AddField(name: string, value: string, inline: boolean?): Embed
	assert(type(name) == "string", "Field name must be a string")
	assert(type(value) == "string", "Field value must be a string")
	assert(inline == nil or type(inline) == "boolean", "Inline must be a boolean or nil")
	if #self.embedData.fields >= LIMITS.fields then
		warn("[WebhookUtil] embed already has 25 fields, dropping: " .. name)
		return self
	end
	table.insert(self.embedData.fields, {
		name = if name == "" then "\u{200B}" else trim(name, LIMITS.fieldName),
		value = if value == "" then "\u{200B}" else trim(value, LIMITS.fieldValue),
		inline = inline,
	})
	return self
end

-- Optional unix time; defaults to now.
function Embed:SetTimestamp(unixTime: number?): Embed
	self.embedData.timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ", unixTime or os.time())
	return self
end

function Embed:SetThumbnail(url: string): Embed
	assert(type(url) == "string", "Thumbnail URL must be a string")
	self.embedData.thumbnail = { url = url }
	return self
end

function Embed:SetAuthor(name: string, iconUrl: string?): Embed
	assert(type(name) == "string", "Author name must be a string")
	assert(iconUrl == nil or type(iconUrl) == "string", "Icon URL must be a string or nil")
	self.embedData.author = { name = trim(name, LIMITS.author), icon_url = iconUrl }
	return self
end

function Embed:SetFooter(text: string, iconUrl: string?): Embed
	assert(type(text) == "string", "Footer text must be a string")
	assert(iconUrl == nil or type(iconUrl) == "string", "Icon URL must be a string or nil")
	self.embedData.footer = { text = trim(text, LIMITS.footer), icon_url = iconUrl }
	return self
end

-- Discord rejects embeds over 6000 characters in total; shorten field values from the end until it fits.
function Embed:_fit()
	local data = self.embedData
	local function total()
		local n = #(data.title or "") + #(data.description or "") + #(data.footer and data.footer.text or "") + #(data.author and data.author.name or "")
		for _, field in data.fields do
			n += #field.name + #field.value
		end
		return n
	end
	local index = #data.fields
	while total() > LIMITS.total and index >= 1 do
		local field = data.fields[index]
		local over = total() - LIMITS.total
		field.value = trim(field.value, math.max(16, #field.value - over))
		index -= 1
	end
	return { embeds = { data } }
end

function Embed:Send(content: string?)
	local payload = self:_fit()
	payload.content = content
	return self.WebhookUtil:Send(payload, true)
end

function Embed:Edit(messageIds: any, content: string?)
	local payload = self:_fit()
	payload.content = content or ""
	return self.WebhookUtil:Edit(messageIds, payload, true)
end

function Embed.new(webhookUtil: any): Embed
	local self = setmetatable({}, Embed)
	self.WebhookUtil = webhookUtil
	self.embedData = { fields = {} }
	return self
end

return Embed
