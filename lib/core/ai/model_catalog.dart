/// The two mutually exclusive model slots.
enum ModelType { llm, diffusion }

/// A downloadable model, pinned to an exact revision and checksum.
class CatalogModel {
  const CatalogModel({
    required this.id,
    required this.name,
    required this.type,
    required this.repo,
    required this.revision,
    required this.file,
    required this.sizeBytes,
    required this.sha256,
    required this.quantization,
    required this.minRamMb,
    required this.license,
    required this.description,
    this.defaultSteps = 20,
    this.maxSteps = 30,
    this.defaultCfg = 7,
  });

  final String id;
  final String name;
  final ModelType type;
  final String repo;
  final String revision;
  final String file;
  final int sizeBytes;
  final String sha256;
  final String quantization;

  /// Physical RAM, as the OS reports it, below which loading is unsafe. Phones
  /// report less than their nominal size: a "6 GB" phone shows about 5.5 GB.
  final int minRamMb;
  final String license;
  final String description;

  /// Sampling defaults; only meaningful for diffusion models.
  final int defaultSteps;
  final int maxSteps;
  final double defaultCfg;
}

const modelCatalog = <CatalogModel>[
  CatalogModel(
    id: 'smollm2-360m-q4km',
    name: 'SmolLM2 360M',
    type: ModelType.llm,
    repo: 'bartowski/SmolLM2-360M-Instruct-GGUF',
    revision: '7be6f65f1db715fe5dc5a4634c0d459b4eed42ec',
    file: 'SmolLM2-360M-Instruct-Q4_K_M.gguf',
    sizeBytes: 270590880,
    sha256: '2fa3f013dcdd7b99f9b237717fa0b12d75bbb89984cc1274be1471a465bac9c2',
    quantization: 'Q4_K_M',
    minRamMb: 1800,
    license: 'Apache 2.0',
    description: 'Smallest and fastest. Good for short rewrites.',
  ),
  CatalogModel(
    id: 'llama-3.2-1b-q4km',
    name: 'Llama 3.2 1B',
    type: ModelType.llm,
    repo: 'bartowski/Llama-3.2-1B-Instruct-GGUF',
    revision: '067b946cf014b7c697f3654f621d577a3e3afd1c',
    file: 'Llama-3.2-1B-Instruct-Q4_K_M.gguf',
    sizeBytes: 807694464,
    sha256: '6f85a640a97cf2bf5b8e764087b1e83da0fdb51d7c9fab7d0fece9385611df83',
    quantization: 'Q4_K_M',
    minRamMb: 3400,
    license: 'Llama 3.2 Community',
    description: 'Balanced speed and quality for everyday chat.',
  ),
  CatalogModel(
    id: 'qwen2.5-1.5b-q4km',
    name: 'Qwen 2.5 1.5B',
    type: ModelType.llm,
    repo: 'Qwen/Qwen2.5-1.5B-Instruct-GGUF',
    revision: '91cad51170dc346986eccefdc2dd33a9da36ead9',
    file: 'qwen2.5-1.5b-instruct-q4_k_m.gguf',
    sizeBytes: 1117320736,
    sha256: '6a1a2eb6d15622bf3c96857206351ba97e1af16c30d7a74ee38970e434e9407e',
    quantization: 'Q4_K_M',
    minRamMb: 5000,
    license: 'Apache 2.0',
    description: 'Better reasoning and strong multilingual support.',
  ),
  CatalogModel(
    id: 'llama-3.2-3b-q4km',
    name: 'Llama 3.2 3B',
    type: ModelType.llm,
    repo: 'bartowski/Llama-3.2-3B-Instruct-GGUF',
    revision: '5ab33fa94d1d04e903623ae72c95d1696f09f9e8',
    file: 'Llama-3.2-3B-Instruct-Q4_K_M.gguf',
    sizeBytes: 2019377696,
    sha256: '6c1a2b41161032677be168d354123594c0e6e67d2b9227c84f296ad037c728ff',
    quantization: 'Q4_K_M',
    minRamMb: 7000,
    license: 'Llama 3.2 Community',
    description: 'Best answers, slowest replies. For fast 8 GB+ phones.',
  ),
  CatalogModel(
    id: 'sdxs-512-q8',
    name: 'SDXS 512',
    type: ModelType.diffusion,
    repo: 'concedo/sdxs-512-tinySDdistilled-GGUF',
    revision: '3144d898d61492f8382ffcabec055733fc5b2a0e',
    file: 'sdxs-512-tinySDdistilled_Q8_0.gguf',
    sizeBytes: 682847200,
    sha256: '409ab23582ee074c6b9d5395784fc0741b0599fb9d138686c69087c71678eb6a',
    quantization: 'Q8_0',
    minRamMb: 3400,
    license: 'OpenRAIL++',
    description: 'One-step model and the practical choice on most phones.',
    defaultSteps: 1,
    maxSteps: 4,
    defaultCfg: 1,
  ),
  CatalogModel(
    id: 'sd-turbo-q8',
    name: 'SD-Turbo',
    type: ModelType.diffusion,
    repo: 'Green-Sky/SD-Turbo-GGUF',
    revision: '19a31586d02d64a73b4419bc193b3ecfaf38e1f0',
    file: 'sd_turbo-f16-q8_0.gguf',
    sizeBytes: 2023745376,
    sha256: 'd50be7655f0a554cf8041c145d88b210bd5f3c545423119dee62ae08cae51580',
    quantization: 'Q8_0',
    minRamMb: 5500,
    license: 'Stability AI (check commercial terms)',
    description: 'More detail in 1–4 steps. Needs 6 GB+ RAM.',
    defaultSteps: 2,
    maxSteps: 4,
    defaultCfg: 1,
  ),
  CatalogModel(
    id: 'sd-1.5-q4',
    name: 'Stable Diffusion 1.5',
    type: ModelType.diffusion,
    repo: 'second-state/stable-diffusion-v1-5-GGUF',
    revision: '031b5f5df991f511b3f5fa8fed6d99048ababb69',
    file: 'stable-diffusion-v1-5-pruned-emaonly-Q4_0.gguf',
    sizeBytes: 1566768416,
    sha256: 'b8944e9fe0b69b36ae1b5bb0185b3a7b8ef14347fe0fa9af6c64c4829022261f',
    quantization: 'Q4_0',
    minRamMb: 5500,
    license: 'CreativeML OpenRAIL-M',
    description: 'Classic model with negative prompts. Slow: 15–20 steps.',
    defaultSteps: 15,
    maxSteps: 30,
    defaultCfg: 7,
  ),
];

CatalogModel? catalogModelById(String id) {
  for (final model in modelCatalog) {
    if (model.id == id) return model;
  }
  return null;
}
