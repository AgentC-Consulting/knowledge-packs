# API clients and schemas

Beyond local models, Llamero ships API clients for OpenAI, Anthropic, Groq and OpenRouter, plus a unified client with automatic failover.

## The unified client

Applications subclass `Llamero::Client` and declare a primary provider with fallbacks. Calls go to the primary; on failure they fail over automatically:

```crystal
class MyAIClient < Llamero::Client
  def initialize
    super(primary: :openai, fallbacks: [:anthropic, :groq])
  end
end

response = MyAIClient.new.chat([Llamero::Message.user("Hello!")])
```

Messages are built with the convenience constructors `Llamero::Message.system`, `Llamero::Message.user` and `Llamero::Message.assistant`. The response object exposes `content`, plus `provider_used` and `attempts` for failover tracking.

## Schema classes

Structured responses are declared as subclasses of `Llamero::BaseGrammar`. Properties on the subclass define the JSON schema that is sent to the provider (or injected into the prompt for local models):

```crystal
class PersonInfo < Llamero::BaseGrammar
  property name : String = ""
  property age : Int32 = 0
end
```

`PersonInfo.to_json_schema_string` returns the generated JSON schema as a string. `client.chat_structured(messages, PersonInfo)` then returns a response whose `parsed` field is a typed `PersonInfo` instance.

## Training datasets

`Llamero::Native::TrainingDataset` renders prompt/completion pairs with a model's chat template before training. The `CHATML` template renders `<|im_start|>` turns for Qwen and many instruct models; the `GEMMA` template folds the system prompt into the first user turn, because Gemma has no system role. `TrainingDataset.template_for(model_id)` picks the template that matches a model id — training with the wrong template still converges, but the adapter answers poorly at inference time. `dataset.write(directory)` writes mlx-format `train.jsonl` and `valid.jsonl` files.
