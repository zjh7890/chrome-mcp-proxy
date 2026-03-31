# Chrome MCP Proxy

A CDP (Chrome DevTools Protocol) proxy that makes [chrome-devtools-mcp](https://github.com/nicholasgriffintn/chrome-devtools-mcp) production-ready for AI agents like Claude Code.

## Problems It Solves

Using Chrome DevTools MCP directly has several pain points:

1. **Remote debugging popup** appears every time a new MCP session starts
2. **Focus stealing** — agents call `Target.activateTarget` / `Page.bringToFront`, stealing your browser focus
3. **Multi-agent conflicts** — multiple AI agents sharing one Chrome instance get each other's events and responses
4. **Connection fragility** — if Chrome restarts, the MCP session dies

## How It Works

The proxy sits between `chrome-devtools-mcp` and Chrome:

```
Claude Code → chrome-devtools-mcp → CDP Proxy (this) → Chrome
```

### Key Features

- **Persistent WebSocket connection** to Chrome — the remote debugging popup only appears once, ever
- **Blocks focus-stealing** commands (`Target.activateTarget`, `Page.bringToFront`)
- **Forces background tab creation** (`Target.createTarget` always gets `background: true`)
- **Request ID remapping** — prevents ID collisions when multiple clients connect
- **Event routing by sessionId** — each agent only receives events for its own tabs/sessions
- **Auto-reconnect** — if Chrome restarts, the proxy reconnects automatically every 5 seconds
- **Timeout cleanup** — stale pending requests are cleaned up after 60 seconds

## Quick Start

### Prerequisites

- Node.js 18+
- Chrome with remote debugging enabled:
  ```bash
  # macOS
  /Applications/Google\ Chrome.app/Contents/MacOS/Google\ Chrome --remote-debugging-port=9222
  ```

### Installation

```bash
git clone https://github.com/user/chrome-mcp-proxy.git
cd chrome-mcp-proxy
npm install
```

### Usage with Claude Code

Add to your `~/.mcp.json`:

```json
{
  "mcpServers": {
    "chrome": {
      "command": "bash",
      "args": [
        "/path/to/chrome-mcp-proxy/chrome-mcp-proxy.sh",
        "9401",
        "9222"
      ]
    }
  }
}
```

The entry script (`chrome-mcp-proxy.sh`) handles everything:
1. Starts the CDP proxy if not already running
2. Launches `chrome-devtools-mcp` connected to the proxy
3. The proxy persists across Claude Code sessions (no popup on reconnect)

### Standalone Proxy

```bash
# Start the proxy only
node cdp-proxy.mjs --port 9401 --chrome-port 9222

# Check status
curl http://127.0.0.1:9401/proxy/status
```

## HTTP Endpoints

| Endpoint | Description |
|---|---|
| `/json/version` | Browser version info |
| `/json/list` | List all targets (tabs) |
| `/json/new` | Create a new background tab |
| `/proxy/status` | Proxy status (clients, sessions, pending requests) |

## Configuration

| Flag | Default | Description |
|---|---|---|
| `--port` | `9401` | Proxy listening port |
| `--chrome-port` | `9222` | Chrome remote debugging port |
| `--chrome-host` | `127.0.0.1` | Chrome hostname |
| `--devtools-port-file` | *(auto-detected)* | Path to Chrome's `DevToolsActivePort` file |

## Maintenance

If old MCP processes accumulate:

```bash
bash kill-old-chrome-mcp.sh
```

This kills all but the newest `chrome-devtools-mcp` process.

## License

MIT
