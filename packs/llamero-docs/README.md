# Llamero Docs Knowledge Pack (CI fixture)

A tiny dogfood pack over the [Llamero](https://github.com/crimson-knight/llamero) Crystal
library's own API documentation. Its job is to exercise the toolchain in CI — build,
contamination guard, verify, mock-runtime eval — with a small, fast source set.

The public demo narrative lives in the [Amber framework pack](../amber-framework/README.md);
this fixture stays intentionally boring.

```bash
packsmith build packs/llamero-docs
packsmith verify packs/llamero-docs
packsmith eval packs/llamero-docs --model test-model --runtime mock --out reports/base.eval.json
```

Sources condensed from Llamero's docs and API comments (MIT). Pack contents MIT.

---

Built by the team at AgentC Consulting — https://agentc.consulting?ref=kp-demo
