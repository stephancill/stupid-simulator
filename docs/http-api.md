# HTTP API

Drive a simulator with plain HTTP requests, from any language and without installing `stupidsim`: list devices,
install and open an app, read the screen, tap, type, take screenshots.

The API is [x86Sim](https://github.com/x86sim/x86sim)'s MCP endpoint, the same one `stupidsim --host` uses, so an MCP
client can connect to it directly. Everything below was run against x86Sim 0.19.1, the version stupidsim 0.8.15
installs. The simulators have to be on Linux; there is no server on a Mac.

## Start the server

On the machine with the booted simulator:

```sh
stupidsim-linux serve --listen 0.0.0.0:7380              # prints a token
stupidsim-linux serve --listen 0.0.0.0:7380 --no-token   # or: lets anyone in, until you press Control-C
```

`--no-token`, and listening on one address such as a VPN's (`--listen 100.64.0.5:7380`), need a version after 0.8.15.

| | With a token | `--no-token` |
|---|---|---|
| Who gets in | whoever has the token, for up to 30 days | whoever can reach the address |
| What they can do | use this machine's simulators, nothing else on it | the same |
| Requests from web pages | refused, unless the page is on the server's own address | always refused |

Both are plain HTTP. Use them on a network you trust, or see [HTTPS](#https).

## Quick start

These need `curl` and `jq`. With `--no-token`, leave `TOKEN` empty.

```bash
SIM=http://simbox:7380
TOKEN=                    # the token serve printed

post() {
  curl -sS "$SIM/mcp" ${TOKEN:+-H "Authorization: Bearer $TOKEN"} ${SESSION:+-H "Mcp-Session-Id: $SESSION"} \
    -H 'Content-Type: application/json' -H 'Accept: application/json' "$@"
}

# 1. Open a session. Its id is in a response header.
SESSION=
SESSION=$(post -D - -o /dev/null -d '{"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {
  "protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "my-script", "version": "1"}}}' |
  tr -d '\r' | sed -n 's/^mcp-session-id: //Ip')

# 2. Call a tool: call NAME '{"argument": "value"}'
call() {
  jq -nc --arg name "$1" --argjson arguments "${2-null}" \
    '{jsonrpc: "2.0", id: 2, method: "tools/call", params: {name: $name, arguments: ($arguments // {})}}' | post -d @-
}

call app_launch '{"bundle_id": "com.apple.Preferences"}' | jq -r '.result.content[0].text'
call tap '{"target": "General"}' | jq -r '.result.content[0].text'
```

`tap` answers with the screen once it has settled:

```text
device agent · 402x874 pt · front com.apple.Preferences
app com.apple.Preferences:
@e5 button "About" (201,319)
…
```

A token on a command line can be read by other users of your machine while `curl` runs. On a shared machine, put the
header in a file only you can read and pass `-H @file`.

## Requests

Everything is a `POST` to `/mcp` with a JSON-RPC 2.0 body.

| Header | Value |
|---|---|
| `Authorization` | `Bearer <token>`; not needed with `--no-token` |
| `Content-Type` | `application/json` |
| `Accept` | `application/json` for one JSON answer; with `text/event-stream` in it, the answer comes as server-sent events |
| `Mcp-Session-Id` | the id `initialize` answered with, on every request after it |

| Method | What it does |
|---|---|
| `initialize` | opens a session |
| `tools/list` | every tool, with its description and the JSON Schema of its arguments |
| `tools/call` | runs one: `{"name": "tap", "arguments": {"target": "General"}}` |

**Sessions** end after 5 minutes without a request, and after 30 minutes in any case. The next request then gets a
404 and does nothing, so open a new session and send it again. A server has at most 16 at once: reuse one, and end it
with `DELETE /mcp` when you are done.

**Request ids** have to differ between requests that run at the same time in one session. With equal ids, one caller
gets the other's answer.

## Answers

```json
{"jsonrpc": "2.0", "id": 2, "result": {
  "content": [{"type": "text", "text": "…"}],
  "structuredContent": {"name": "SIMULATOR_UDID", "value": "EEDA4E34-…"}
}}
```

- `content` holds text to read, and for `screenshot` an image.
- `structuredContent` holds the same as data. Tools that act, such as `tap`, have none.
- **A tool that fails still answers 200**, with `"isError": true` in `result` and the reason in `content[0].text`.
  Check it on every call.

| Status | Meaning |
|---|---|
| 200 | the request was handled; check `isError` |
| 202 | a notification was taken; there is no body |
| 400 | the body is not JSON, or `Mcp-Session-Id` is missing |
| 401 | the token is missing, wrong, expired or revoked |
| 403 | with `--no-token`: the request came from a web page |
| 404 | the session has ended: open a new one |
| 411 | with `--no-token`: the body was sent in chunks, without a `Content-Length` |
| 415 | `Content-Type` is not `application/json` |
| 502 | with `--no-token`: x86Sim's server has stopped |

## Tools

These cover most uses. `tools/list` gives all of them (84 in x86Sim 0.19.1) with every argument:

```bash
post -d '{"jsonrpc": "2.0", "id": 3, "method": "tools/list"}' | jq -r '.result.tools[] | "\(.name): \(.description)"'
```

Tools that act on a device take `phone`, its name from `phones_list`. Leave it out when only one is running.

| Tool | Arguments | |
|---|---|---|
| `phones_list` | | devices, with `name`, `model`, `os` and `state` |
| `sim_getenv` | `name` | `SIMULATOR_UDID` gives the UDID |
| `sim_start`, `sim_stop` | | answer at once: poll `phones_list` for `running` |
| `app_install` | `path` | a file you [uploaded](#install-an-app), or an http(s) URL |
| `app_launch` | `bundle_id`, `args`, `env` | |
| `app_terminate`, `app_uninstall` | `bundle_id` | |
| `app_list` | | installed apps |
| `app_logs` | `bundle_id` | the last crash report and the log |
| `snapshot` | `json`, `all`, `diff` | the elements on screen |
| `tap` | `target`, or `x` and `y`; `hold_ms` | |
| `type` | `text`, `target`, `clear`, `submit` | into the focused field, or `target` |
| `key` | `key` | such as `return`, `escape`, `cmd+a` |
| `swipe` | `direction`, or `x1`, `y1`, `x2`, `y2`; `ms` | `direction` also takes `home`, `back`, `notifications`, `controlcenter` |
| `scroll_to` | `target` | |
| `sim_button` | `name` | `home`, `lock`, `volup`, `voldown`, `siri`, … |
| `sim_orientation` | `set` | `portrait`, `landscapeLeft`, `landscapeRight`, … |
| `wait_for` | `target`, `timeout`, `gone` | waits up to 20 s by default |
| `expect` | `target`, and conditions such as `value` | an error when it does not hold |
| `screenshot` | `format`, `scale` | the image, in the answer |
| `sim_screenshot` | | a full-size PNG, to download |
| `open_url` | `url` | a web page or deep link |
| `sim_push` | `bundle_id`, `payload` | a push notification |

- **`target`** is a ref from `snapshot` (`@e3`), an accessibility identifier (`id:com.example.login`), or the text of a
  label.
- **Coordinates** are in points from the top left of the screen as it is shown, so the width and height swap in
  landscape. They are not the fractions from 0 to 1 that `stupidsim` prints.
- **`after`** sets what an action answers with: `full` (the screen, the default), `diff` or `none`. `none` is quickest,
  as it does not wait for the screen to settle.
- **`landscapeLeft` and `landscapeRight`** are the other way round from `stupidsim rotate`'s.

## Examples

### Read the screen as data

```bash
call snapshot '{"json": true}' |
  jq -r '.result.structuredContent.elements[] | [.ref, .role, .label // "", (.frame | map(floor) | join(","))] | @tsv'
```

`frame` is x, y, width and height.

### Take a screenshot

```bash
call screenshot | jq -r '.result.content[] | select(.type == "image") | .data' | base64 -d > screen.png
```

One pixel per point, so positions in it are the ones `tap` takes. For every pixel, download the file instead:

```bash
curl -sSf -o full.png "$(call sim_screenshot | jq -r '.result.structuredContent.downloads[0].url')"
```

### Install an app

Upload it, then install it from the path the server gives it. A `.app` is a folder, so send it as a `.tar.gz`; an
`.ipa` or a `.zip` goes as it is.

```bash
tar -czf MyApp.app.tar.gz MyApp.app
upload=$(call file_upload_url '{"name": "MyApp.app.tar.gz"}')
curl -sSf -T MyApp.app.tar.gz "$(jq -r '.result.structuredContent.url' <<< "$upload")"
call app_install "$(jq '{path: .result.structuredContent.path}' <<< "$upload")" |
  jq -r '.result.structuredContent.installed.bundle_id'
```

Allow a few minutes for a large app. Upload and download links work for an hour without the token, and an upload link
works once: keep them to yourself. They use the name you reached the server by.

### Run steps and stop at the first failure

```bash
step() {
  answer=$(call "$@") && jq -e '.result and (.result.isError | not)' <<< "$answer" > /dev/null ||
    { echo "$1 failed: $(jq -r '.result.content[0].text // .error.message // .error' <<< "$answer")" >&2; return 1; }
}

step app_terminate '{"bundle_id": "com.apple.Preferences", "after": "none"}' &&   # so it opens on its first page
  step app_launch '{"bundle_id": "com.apple.Preferences", "after": "none"}' &&
  step scroll_to '{"target": "Accessibility"}' &&
  step tap '{"target": "Accessibility", "after": "none"}' &&
  step wait_for '{"target": "VoiceOver", "timeout": 10}' && echo passed
```

x86Sim lists a `batch` tool for this too, but it fails with an internal error in 0.19.1.

### From Python, with no packages

```python
import itertools, json, os, urllib.request

class Simulator:
    def __init__(self, address, token=None):
        self.url, self.ids = f"{address}/mcp", itertools.count(1)
        self.headers = {"Content-Type": "application/json", "Accept": "application/json"}
        if token:
            self.headers["Authorization"] = f"Bearer {token}"
        self.request("initialize", {"protocolVersion": "2025-06-18", "capabilities": {},
                                    "clientInfo": {"name": "my-script", "version": "1"}})

    def request(self, method, params):
        body = json.dumps({"jsonrpc": "2.0", "id": next(self.ids), "method": method, "params": params}).encode()
        with urllib.request.urlopen(urllib.request.Request(self.url, body, self.headers)) as response:
            self.headers.setdefault("Mcp-Session-Id", response.headers.get("Mcp-Session-Id"))
            answer = json.load(response)
        if "error" in answer:
            raise RuntimeError(answer["error"]["message"])
        return answer["result"]

    def call(self, tool, **arguments):
        result = self.request("tools/call", {"name": tool, "arguments": arguments})
        if result.get("isError"):
            raise RuntimeError(result["content"][0]["text"])
        return result.get("structuredContent") or result["content"][0].get("text")

sim = Simulator(os.environ.get("SIM", "http://simbox:7380"), os.environ.get("TOKEN"))
sim.call("app_launch", bundle_id="com.apple.Preferences", after="none")
print(sim.call("wait_for", target="General"))
```

### From an MCP client

```sh
claude mcp add --transport http simulator http://simbox:7380/mcp --header "Authorization: Bearer <token>"
```

Leave out `--header` with `--no-token`.

## HTTPS

Put a proxy that has a certificate in front, and use a token. **The proxy must send `X-Forwarded-For`** (Caddy does by
default; nginx needs `proxy_set_header X-Forwarded-For $remote_addr;` and `proxy_set_header Host $http_host;`). x86Sim
lets its own machine's user in without a token, with full control of the machine, and that header is how it tells the
proxy's requests from that user's.

Do not put `--no-token` behind a proxy that the internet can reach: anyone could then use your simulators.
