# WebhookUtil

WebhookUtil is a lightweight Luau library designed for sending messages and rich embeds to Discord webhooks directly from Roblox using the HttpService. It supports multiple webhook URLs and provides a builder pattern for creating embeds.

## Installation


To use WebhookUtil in your Roblox project:

1. Copy the `WebhookUtil.luau` and `Embed.luau` files into your project's script directory.
2. Ensure the `Embed.luau` is a child of `WebhookUtil.lua` 
2. Require and use the module in your script:
   ```luau
   local WebhookUtil = require(path.to.WebhookUtil)
   local webhook = "https://discord.com/api/webhooks/..."

   local newWebhook = WebhookUtil.new(webhook)
   ```

## 0.1.0: relay and real results

Discord rate-limits and refuses Roblox's shared IPs, so posts now go through Bay's webhook relay. Discord URLs are rewritten automatically (`WebhookUtil.RelayBase`). Pass `{ Direct = true }` to `new` to post straight to Discord, for example in Studio.

`Send`, `Edit` and `Delete` yield and return `ok, result`:

- `ok` is true only if Discord accepted the post on every webhook.
- `result.MessageIds[i]` is the posted message id for webhook `i`. Pass `result.MessageIds` to `Edit` or `Delete`.
- `result.Errors[i]` is the reason webhook `i` failed, like `HTTP 404: Unknown Webhook`.

```luau
local ok, result = webhook:CreateEmbed():SetTitle("Vote"):Send()
if ok then
    webhook:CreateEmbed():SetTitle("Vote (updated)"):Edit(result.MessageIds)
else
    warn(result.Errors[1])
end
```

Embed text is trimmed to Discord's limits (title 256, field value 1024, 25 fields, 6000 total), so an over-long value no longer makes Discord reject the whole post. `SetTimestamp(unixTime?)` now uses the time you pass.

`lune run test/run.luau` runs the tests. Add `<relayBase> <webhookUrl>` for a live run.

## Usage

### Creating a WebhookUtil Instance

Initialize the utility with one or more Discord webhook URLs:

```luau
local webhook = WebhookUtil.new({
    "https://discord.com/api/webhooks/your-webhook-id/your-webhook-token"
})
```
### Sending a Simple Message

Send a plain text message:

```luau
webhook:Send("Hello, Discord!")
```

### Sending an Embed

Use the embed builder to create and send rich embeds:

```luau
local embed = webhook:CreateEmbed()
embed:SetTitle("My Embed Title")
embed:SetDescription("This is a description.")
embed:SetColor("FF0000")  -- Red
embed:AddField("Field Name", "Field Value", true)  -- args: fieldName, fieldValue, isInline
embed:SetTimestamp()
embed:SetThumbnail("https://example.com/image.png")
embed:SetFooter("Footer Text", "https://example.com/icon.png")

embed:Send()
```

### Advanced Sending

You can send custom data directly:

```luau
webhook:Send({ content = "Custom message" }, true)
```

## Notes

- Ensure that HttpService is enabled in your Roblox game settings.