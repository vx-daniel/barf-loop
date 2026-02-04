# Getting the context size

When you use `--output-format stream-json` the response will have the token size, we are looking to first check that `.parent_tool_use_id` == null so this is the main context not a subagent, `.usage.cache_creation_input_tokens` and `.usage.cache_creation_input_tokens` summed will return the current context size.

Response Stream:
```json
{
  "type": "assistant",
  "message": {
    "model": "claude-opus-4-5-20251101",
    "id": "msg_01NJMxZmjvNJzfEVX3qnbHhJ",
    "type": "message",
    "role": "assistant",
    "content": [
      {
        "type": "text",
        "text": "I'll start by reading the progress notes and original prompt to understand the context and what needs to be done."
      }
    ],
    "stop_reason": null,
    "stop_sequence": null,
    "usage": {
      "input_tokens": 2,
      "cache_creation_input_tokens": 32007, 
      "cache_read_input_tokens": 24280,
      "cache_creation": {
        "ephemeral_5m_input_tokens": 32007,
        "ephemeral_1h_input_tokens": 0
      },
      "output_tokens": 3,
      "service_tier": "standard"
    },
    "context_management": null
  },
  "parent_tool_use_id": null,
  "session_id": "6ffcfb0e-4cf0-4976-8f67-4455bb136a4f",
  "uuid": "78b4a327-beff-4f26-b371-4aceea110f95"
}
```