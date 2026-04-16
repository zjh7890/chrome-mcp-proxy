# Architecture: Claude Session → Chrome

## Overview

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                         User's Machine                                      │
│                                                                             │
│  ┌──────────────┐    ┌───────────────────┐    ┌──────────┐    ┌──────────┐ │
│  │ Claude Code  │    │chrome-devtools-mcp│    │CDP Proxy │    │  Chrome  │ │
│  │  (Session)   │◄──►│   (MCP Server)    │◄──►│(cdp-proxy│◄──►│ Browser  │ │
│  │              │MCP │                   │ WS │  .mjs)   │ WS │          │ │
│  └──────────────┘    └───────────────────┘    └──────────┘    └──────────┘ │
│                                                :9401           :9222       │
└─────────────────────────────────────────────────────────────────────────────┘
```

## Detailed Flow

```
┌─────────────────┐
│  Claude Code    │  AI agent running in terminal / IDE
│  (Claude Session)│
└────────┬────────┘
         │
         │  MCP Protocol (Model Context Protocol)
         │  stdio transport (stdin/stdout)
         │
         ▼
┌─────────────────┐
│ chrome-devtools │  npm package: chrome-devtools-mcp
│     -mcp        │  Translates MCP tool calls into CDP commands
│  (MCP Server)   │  e.g. "navigate", "screenshot", "evaluate"
└────────┬────────┘
         │
         │  WebSocket connection
         │  ws://127.0.0.1:9401/devtools/browser/...
         │
         ▼
┌─────────────────────────────────────────────────────┐
│              CDP Proxy (cdp-proxy.mjs)              │
│                  Port :9401                         │
│                                                     │
│  ┌───────────────────────────────────────────────┐  │
│  │           HTTP Endpoints                      │  │
│  │  /json/version  → Proxy info + WS URL         │  │
│  │  /json/list     → Chrome tab list             │  │
│  │  /json/new      → Create background tab       │  │
│  │  /proxy/status  → Health & client stats       │  │
│  └───────────────────────────────────────────────┘  │
│                                                     │
│  ┌───────────────────────────────────────────────┐  │
│  │           Core Functions                      │  │
│  │                                               │  │
│  │  1. Request ID Remapping                      │  │
│  │     clientId → proxyId → restore on response  │  │
│  │                                               │  │
│  │  2. Focus-Stealing Prevention                 │  │
│  │     Block: Target.activateTarget              │  │
│  │     Block: Page.bringToFront                  │  │
│  │     Force: createTarget background=true       │  │
│  │                                               │  │
│  │  3. Event Routing (Multi-Client Isolation)    │  │
│  │     sessionId → route to owning client        │  │
│  │     targetId  → route to tab owner            │  │
│  │     other     → broadcast to all              │  │
│  │                                               │  │
│  │  4. Auto-Reconnect                            │  │
│  │     Chrome disconnect → retry every 5s        │  │
│  └───────────────────────────────────────────────┘  │
│                                                     │
└────────┬────────────────────────────────────────────┘
         │
         │  Persistent WebSocket (single connection)
         │  ws://127.0.0.1:9222/devtools/browser/{id}
         │  (URL read from DevToolsActivePort file)
         │
         ▼
┌─────────────────┐
│     Chrome      │  Launched with --remote-debugging-port=9222
│    Browser      │  Accepts CDP commands over WebSocket
│                 │  Remote debugging popup appears only ONCE
└─────────────────┘
```

## Startup Sequence

```
~/.mcp.json                         chrome-mcp-proxy.sh
     │                                      │
     │  Claude reads MCP config             │
     │  command: bash chrome-mcp-proxy.sh   │
     ▼                                      ▼
┌──────────┐                        ┌──────────────┐
│ Claude   │── bash ──────────────► │    Shell     │
│ Code     │                        │   Script     │
└──────────┘                        └──────┬───────┘
                                           │
                              ┌────────────┼────────────┐
                              ▼            │            ▼
                     Is proxy running?     │    Start proxy if not
                     (lsof :9401)          │    node cdp-proxy.mjs
                              │            │         │
                              │            │         ▼
                              │            │    ┌──────────┐
                              │            │    │CDP Proxy  │
                              │            │    │  :9401    │──── WS ──►Chrome:9222
                              │            │    └──────────┘
                              │            │
                              │            ▼
                              │    exec npx chrome-devtools-mcp
                              │    --browserUrl http://127.0.0.1:9401
                              │            │
                              │            ▼
                              │    ┌──────────────────┐
                              └──► │ chrome-devtools  │
                                   │     -mcp         │◄── MCP ── Claude
                                   │ (connects to     │
                                   │  proxy via WS)   │
                                   └──────────────────┘
```

## Request/Response Flow

### Request: Claude → Chrome

```
Claude Code                chrome-devtools-mcp           CDP Proxy              Chrome
    │                              │                         │                     │
    │  MCP tool_call:              │                         │                     │
    │  "navigate to url"           │                         │                     │
    │─────────────────────────────►│                         │                     │
    │                              │                         │                     │
    │                              │  CDP command (WS):      │                     │
    │                              │  {id:1, method:         │                     │
    │                              │   "Page.navigate",      │                     │
    │                              │   params:{url:"..."}}   │                     │
    │                              │────────────────────────►│                     │
    │                              │                         │                     │
    │                              │                         │  Remap ID: 1→42     │
    │                              │                         │  Track: 42→client   │
    │                              │                         │                     │
    │                              │                         │  {id:42, method:    │
    │                              │                         │   "Page.navigate",  │
    │                              │                         │   params:{url:".."}}│
    │                              │                         │────────────────────►│
    │                              │                         │                     │
```

### Response: Chrome → Claude

```
Claude Code                chrome-devtools-mcp           CDP Proxy              Chrome
    │                              │                         │                     │
    │                              │                         │                     │
    │                              │                         │  {id:42,            │
    │                              │                         │   result:{frameId}} │
    │                              │                         │◄────────────────────│
    │                              │                         │                     │
    │                              │                         │  Lookup: 42→client  │
    │                              │                         │  Restore ID: 42→1   │
    │                              │                         │                     │
    │                              │  {id:1,                 │                     │
    │                              │   result:{frameId}}     │                     │
    │                              │◄────────────────────────│                     │
    │                              │                         │                     │
    │  MCP tool_result:            │                         │                     │
    │  {frameId: "..."}            │                         │                     │
    │◄─────────────────────────────│                         │                     │
    │                              │                         │                     │
```

## Multi-Client Isolation

```
┌──────────────┐
│ Claude       │──── MCP ────┐
│ Session A    │             │
└──────────────┘             │
                             ▼
                    ┌─────────────────┐
                    │chrome-devtools  │
                    │  -mcp (A)       │──── WS ──┐
                    └─────────────────┘           │
                                                  ▼
                                         ┌──────────────┐         ┌────────┐
                                         │  CDP Proxy   │── WS ──►│ Chrome │
                                         │   :9401      │  (1本)   │ :9222  │
                                         │              │◄── WS ──│        │
                                         └──────────────┘         └────────┘
                                                  ▲
┌──────────────┐             │                    │
│ Claude       │──── MCP ────┘                    │
│ Session B    │             │                    │
└──────────────┘             ▼                    │
                    ┌─────────────────┐           │
                    │chrome-devtools  │──── WS ──┘
                    │  -mcp (B)       │
                    └─────────────────┘

Isolation mechanisms:
  - pendingRequests: proxyId → {clientWs, originalId}
  - sessionOwners:   sessionId → clientWs
  - clientState:     clientWs → {tabs, sessions, proxyIds}
```

## Key Data Structures

```
┌─────────────────────────────────────────────────────────┐
│                    CDP Proxy State                       │
│                                                         │
│  globalIdCounter: 1, 2, 3, ...  (auto-incrementing)    │
│                                                         │
│  pendingRequests (Map):                                 │
│  ┌────────┬────────────────────────────────────┐        │
│  │proxyId │ {clientWs, originalId, method,     │        │
│  │        │  createdAt}                        │        │
│  ├────────┼────────────────────────────────────┤        │
│  │  42    │ {wsA, 1, "Page.navigate", 17...}   │        │
│  │  43    │ {wsB, 1, "Runtime.evaluate", 17..} │        │
│  └────────┴────────────────────────────────────┘        │
│  ↑ Both clients can use id:1 — no collision!            │
│                                                         │
│  sessionOwners (Map):                                   │
│  ┌────────────────┬──────────┐                          │
│  │ sessionId      │ clientWs │                          │
│  ├────────────────┼──────────┤                          │
│  │ "ABC123..."    │ wsA      │  ← Events for this      │
│  │ "DEF456..."    │ wsB      │    session go here       │
│  └────────────────┴──────────┘                          │
│                                                         │
│  clientState (Map):                                     │
│  ┌──────────┬──────────────────────────────┐            │
│  │ clientWs │ {tabs: Set, sessions: Set,   │            │
│  │          │  proxyIds: Set}              │            │
│  └──────────┴──────────────────────────────┘            │
└─────────────────────────────────────────────────────────┘
```

## Protocol Stack

```
┌───────────────────────────────────────────────────┐
│  Claude Code (AI Agent)                           │
├───────────────────────────────────────────────────┤
│  MCP (Model Context Protocol)                     │
│  Transport: stdio (stdin/stdout)                  │
├───────────────────────────────────────────────────┤
│  chrome-devtools-mcp (MCP Server)                 │
│  Translates MCP tools → CDP commands              │
├───────────────────────────────────────────────────┤
│  WebSocket                                        │
├───────────────────────────────────────────────────┤
│  CDP Proxy (cdp-proxy.mjs)                        │
│  ID remapping, filtering, routing                 │
├───────────────────────────────────────────────────┤
│  WebSocket (persistent, single connection)        │
├───────────────────────────────────────────────────┤
│  CDP (Chrome DevTools Protocol)                   │
├───────────────────────────────────────────────────┤
│  Chrome Browser                                   │
└───────────────────────────────────────────────────┘
```
