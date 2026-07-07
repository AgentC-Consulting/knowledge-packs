# Local model runtime

Llamero is a Crystal library for working with LLMs. Its native module runs local models on Apple Silicon through an MLX bridge, with a deterministic mock for development and CI.

## Creating a runtime and session

Local inference starts with `Llamero::Native::MLXRuntime`. Create it with a model id, then call `start_session` to get a `Llamero::Native::ModelSession`:

```crystal
runtime = Llamero::Native::MLXRuntime.new(model_id: "mlx-community/Qwen3-0.6B-4bit")
session = runtime.start_session
```

Before chatting with a local model you must call `session.load_model`. Chatting before `load_model` raises `SessionStateError`. Once loaded, `session.chat` runs a blocking chat completion, and `session.chat_stream` yields token deltas as they arrive.

## Structured output

`session.chat_structured(messages, SchemaClass)` returns structured output against the resident model. The JSON schema is generated Crystal-side from the schema class, the prompt instructs the model to emit conforming JSON, and the accumulated output is parsed into the schema class. Parse failures raise `StructuredParseError`, which carries the raw model text, the schema name, and the active adapter stack, so retries can run without reloading the base model.

## The mock bridge

`Llamero::Native::MockBridge` is a deterministic in-process bridge used for specs and non-Apple development. Its behavior is fully predictable: fixed metrics, a fixed default response, and explicit failure knobs. Specs can push canned outputs onto `scripted_responses` and inspect per-session state such as load counts and active adapters:

```crystal
bridge = Llamero::Native::MockBridge.new
bridge.scripted_responses << %({"name":"Ada","age":36})
runtime = Llamero::Native::MLXRuntime.new(model_id: "test-model", bridge: bridge)
```

When no bridge is passed, `Bridge.auto` selects the real native bridge if its dylib is built, and falls back to the mock bridge otherwise.
