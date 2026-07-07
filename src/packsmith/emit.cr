require "json"
require "./records"

module Packsmith
  # Writers for every output format a pack ships.
  #
  # generated/train.jsonl + valid.jsonl hold the FULL TrainingItem records
  # (instruction/input/output plus provenance) — the artifact of record.
  # The formats/ subdirectories hold rendered views for trainers:
  #
  #   formats/mlx/train.jsonl      {"text": "<|im_start|>user…"}   (mlx_lm lora)
  #   formats/alpaca/train.jsonl   {"instruction","input","output"}
  #   formats/sharegpt/train.jsonl {"conversations":[{"from","value"},…]}
  module Emit
    CHATML_SYSTEM = "You are a helpful assistant that answers questions about the provided documentation."

    def self.write_jsonl(path : String, lines : Enumerable(String)) : Nil
      Dir.mkdir_p(File.dirname(path))
      File.open(path, "w") do |file|
        lines.each { |line| file << line << '\n' }
      end
    end

    def self.write_training(dir : String, name : String, items : Array(TrainingItem)) : Array(String)
      written = [] of String

      canonical = File.join(dir, "#{name}.jsonl")
      write_jsonl(canonical, items.map(&.to_json))
      written << canonical

      mlx = File.join(dir, "formats", "mlx", "#{name}.jsonl")
      write_jsonl(mlx, items.map { |i| {"text" => chatml(i)}.to_json })
      written << mlx

      alpaca = File.join(dir, "formats", "alpaca", "#{name}.jsonl")
      write_jsonl(alpaca, items.map { |i|
        {"instruction" => i.instruction, "input" => i.input, "output" => i.output}.to_json
      })
      written << alpaca

      sharegpt = File.join(dir, "formats", "sharegpt", "#{name}.jsonl")
      write_jsonl(sharegpt, items.map { |i|
        {"conversations" => [
          {"from" => "human", "value" => prompt_text(i)},
          {"from" => "gpt", "value" => i.output},
        ]}.to_json
      })
      written << sharegpt

      written
    end

    def self.write_eval(dir : String, items : Array(EvalItem)) : Array(String)
      questions = File.join(dir, "questions.jsonl")
      write_jsonl(questions, items.map(&.question_record))
      key = File.join(dir, "answer_key.jsonl")
      write_jsonl(key, items.map(&.key_record))
      [questions, key]
    end

    def self.prompt_text(item : TrainingItem) : String
      item.input.empty? ? item.instruction : "#{item.instruction}\n\n#{item.input}"
    end

    # ChatML rendering (same shape Llamero::Native::TrainingDataset::CHATML
    # uses, so mlx_lm sees the special tokens the model was tuned on).
    def self.chatml(item : TrainingItem) : String
      String.build do |text|
        text << "<|im_start|>system\n" << CHATML_SYSTEM << "<|im_end|>\n"
        text << "<|im_start|>user\n" << prompt_text(item) << "<|im_end|>\n"
        text << "<|im_start|>assistant\n" << item.output << "<|im_end|>"
      end
    end
  end
end
