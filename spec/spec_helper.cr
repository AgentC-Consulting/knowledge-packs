require "spec"
require "../src/knowledge_packs"

# Shared fixtures for the pure-logic specs. Everything here runs on stock
# Crystal with zero models: model interaction goes through Llamero's
# deterministic MockBridge.
module SpecFixtures
  SAMPLE_MARKDOWN = <<-MD
    # Widgets

    A widget is a reusable interface component that renders one visual element. Widgets are configured
    in the `config/widgets.cr` file and each widget declares a `render` method that returns HTML.

    ```crystal
    class ButtonWidget < Widget
      def render
        "<button>Click</button>"
      end
    end
    ```

    ## Installing widgets

    Widgets are installed with the `widget install` command from the project root. The installer
    validates the widget manifest before copying any files into the project tree.

    ```text
    $ widget install button --version 1.2.0
    ```

    ## Widget lifecycle

    Every widget passes through three lifecycle stages: registered, mounted, and destroyed. The
    `on_mount` callback runs after the widget is attached and is the right place to bind events.

    # Gadgets

    A gadget is a composite of several widgets that share one state store. Gadgets subscribe to
    store changes through the `subscribe` method and re-render only the widgets whose slice changed.

    ## Gadget configuration

    Gadgets read their settings from the `gadgets` key of the application config. Each entry maps
    a gadget name to the widget list it composes, and unknown widget names raise `UnknownWidgetError`
    during boot so misconfiguration cannot reach production silently.
    MD

  def self.units : Array(Packsmith::SourceUnit)
    Packsmith::Chunker.new.chunk(SAMPLE_MARKDOWN, "sources/curated/widgets.md", "MIT")
  end

  def self.mock_backend(scripted : Array(String)) : Packsmith::Eval::SessionBackend
    bridge = Llamero::Native::MockBridge.new
    scripted.each { |response| bridge.scripted_responses << response }
    runtime = Llamero::Native::MLXRuntime.new(model_id: "test-model", bridge: bridge)
    session = runtime.start_session
    session.load_model
    Packsmith::Eval::SessionBackend.new(session, "test-model")
  end

  def self.mc_item(id : String, unit_id : String, answer : String = "B") : Packsmith::EvalItem
    Packsmith::EvalItem.new(
      id: id,
      question: "Which command installs a widget from the project root of an application?",
      answer: answer,
      source_unit_ids: [unit_id],
      probe_type: "mc",
      choices: ["widget add", "widget install", "widget new", "widget fetch"],
      rationale: "Stated in the installing section.",
      answer_quote: "Widgets are installed with the widget install command from the project root.",
    )
  end

  def self.train_item(unit_id : String, instruction : String = "Summarize what the docs say about gadget stores.",
                      output : String = "Gadgets share one state store and re-render changed slices.") : Packsmith::TrainingItem
    Packsmith::TrainingItem.new(
      instruction: instruction,
      output: output,
      source_unit_ids: [unit_id],
      question_type: "concept",
      difficulty: "basic",
    )
  end
end
