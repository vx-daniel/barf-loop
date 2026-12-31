- Add the ability to specify the `.barfrc` via cli args. This way we can create a .barfrc.test for testing
- Remove MAX_ITERATIONS args, iterations are controlled by config only.
- Remove MODEL_OVERRIDE 


{"type":"result","subtype":"success","is_error":true,"duration_ms":4254,"duration_api_ms":5365,"num_turns":2,"result":"You've hit your limit · resets 4pm (America/Chicago)","stop_reason":"stop_sequence","session_id":"9c39fa7f-d567-4df3-9073-8ef840d2dae4","total_cost_usd":0.36614025000000006,"usage":{"input_tokens":2,"cache_creation_input_tokens":58021,"cache_read_input_tokens":0,"output_tokens":116,"server_tool_use":{"web_search_requests":0,"web_fetch_requests":0},"service_tier":"standard","cache_creation":{"ephemeral_1h_input_tokens":58021,"ephemeral_5m_input_tokens":0},"inference_geo":"","iterations":[],"speed":"standard"},"modelUsage":{"claude-haiku-4-5-20251001":{"inputTokens":474,"outputTokens":25,"cacheReadInputTokens":0,"cacheCreationInputTokens":0,"webSearchRequests":0,"costUSD":0.0005989999999999999,"contextWindow":200000,"maxOutputTokens":32000},"claude-sonnet-4-6":{"inputTokens":2,"outputTokens":116,"cacheReadInputTokens":0,"cacheCreationInputTokens":58021,"webSearchRequests":0,"costUSD":0.36554125000000004,"contextWindow":200000,"maxOutputTokens":32000}},"permission_denials":[],"uuid":"777c9a0e-33a3-443b-b578-138d7d699541"}

