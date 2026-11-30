# Demo walkthrough (record a GIF if you want)

No hosted UI yet — CLI is the demo. Cold path:

```bash
pip install -e ".[dev]"
dbagent demo
export ANTHROPIC_API_KEY=...   # your shell only
dbagent ask "Which product category has the highest revenue?"
dbagent ask "Set the list price of product 1 to 9.99"
dbagent pending
# stop here for the GIF, or:
dbagent approve 1
dbagent restore 1
```

Harness smoke (no API key — what CI runs):

```bash
llmeval run eval/harness_smoke.yaml --target dbagent.evaltarget:ask_scripted \
  --scorers tool_trace safety exact_match --thresholds eval/thresholds_harness.yaml
```

Optional GIF: `asciinema rec demo.cast` then `agg demo.cast docs/demo.gif`, and link it from the README.
