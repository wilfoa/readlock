#!/bin/bash
# usage: ask.sh <model> <json schema> [claude flag...]   Prompt on stdin. No tools, hooks, MCP servers or saved session.
exec claude -p --model "$1" --tools "" --strict-mcp-config --settings '{"disableAllHooks": true}' --no-session-persistence \
  --output-format json --json-schema "$2" "${@:3}"
