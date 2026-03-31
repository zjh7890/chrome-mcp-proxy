#!/bin/bash
# kill-old-chrome-mcp.sh
# Kills old Chrome MCP processes, keeping the newest one (current session).
#
# Usage: bash kill-old-chrome-mcp.sh

PIDS=$(ps aux | grep "[c]hrome-devtools-mcp" | grep -v watchdog | grep -v "npm exec" | awk '{print $2}')

if [ -z "$PIDS" ]; then
    echo "No chrome-devtools-mcp processes found"
    exit 0
fi

COUNT=$(echo "$PIDS" | wc -l | tr -d ' ')

if [ "$COUNT" -le 1 ]; then
    echo "Only 1 Chrome MCP process (PID: $PIDS), nothing to clean"
    exit 0
fi

# Keep the newest (highest PID), kill all others
NEWEST=$(echo "$PIDS" | sort -n | tail -1)
OLD_PIDS=$(echo "$PIDS" | sort -n | head -n -1)

echo "Found $COUNT Chrome MCP processes"
echo "Keeping newest: PID $NEWEST"
echo "Killing old: $OLD_PIDS"

for pid in $OLD_PIDS; do
    PARENT_PIDS=$(ps aux | grep -E "npm exec.*chrome-devtools|watchdog.*parent-pid=$pid" | grep -v grep | awk '{print $2}')
    kill $pid $PARENT_PIDS 2>/dev/null
    echo "  Killed: PID $pid (and related processes)"
done

echo "Done. Kept PID $NEWEST"
