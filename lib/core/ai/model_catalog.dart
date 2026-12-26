/// The two mutually exclusive model slots.
enum ModelType { llm, diffusion }

/// The second file a text model needs to look at photos.
class PhotoReader {
  const PhotoReader({
    required this.file,
    required this.sizeBytes,
    required this.sha256,
    required this.maxEdge,
  });

  final String file;
  final int sizeBytes;
  final String sha256;

  /// Photos are shrunk to this many pixels on the long side first. Larger ones
  /// cost far more time than they add in understanding.
  final int maxEdge;
}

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
    this.photoReader,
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

  /// Null when the model can't look at photos.
  final PhotoReader? photoReader;

  /// Sampling defaults; only meaningful for diffusion models.
  final int defaultSteps;
  final int maxSteps;
  final double defaultCfg;

  /// Everything a download fetches.
  int get downloadBytes => sizeBytes + (photoReader?.sizeBytes ?? 0);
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
    id: 'smolvlm2-500m-q8',
    name: 'SmolVLM2 500M',
    type: ModelType.llm,
    repo: 'ggml-org/SmolVLM2-500M-Video-Instruct-GGUF',
    revision: 'ccd7aae53bcb1997355c2f094959e72b3642ce17',
    file: 'SmolVLM2-500M-Video-Instruct-Q8_0.gguf',
    sizeBytes: 436808704,
    sha256: '6f67b8036b2469fcd71728702720c6b51aebd759b78137a8120733b4d66438bc',
    quantization: 'Q8_0',
    minRamMb: 2800,
    license: 'Apache 2.0',
    description: 'Describes photos and answers simple questions about them.',
    photoReader: PhotoReader(
      file: 'mmproj-SmolVLM2-500M-Video-Instruct-Q8_0.gguf',
      sizeBytes: 108785184,
      sha256:
          '921dc7e259f308e5b027111fa185efcbf33db13f6e35749ddf7f5cdb60ef520b',
      // One native tile. Anything larger is cut into several.
      maxEdge: 512,
    ),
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
    id: 'qwen3-vl-2b-q4km',
    name: 'Qwen3-VL 2B',
    type: ModelType.llm,
    repo: 'Qwen/Qwen3-VL-2B-Instruct-GGUF',
    revision: '52d6c8ffea26cc873ac5ad116f8631268d7eb503',
    file: 'Qwen3VL-2B-Instruct-Q4_K_M.gguf',
    sizeBytes: 1107409952,
    sha256: '089d75c52f4b7ffc56ba998ffc50aae89fcafc755f9e7208aacca281dca6c2ae',
    quantization: 'Q4_K_M',
    minRamMb: 7000,
    license: 'Apache 2.0',
    description: 'Sees more detail in photos and reads text. For fast phones.',
    photoReader: PhotoReader(
      file: 'mmproj-Qwen3VL-2B-Instruct-Q8_0.gguf',
      sizeBytes: 445053216,
      sha256:
          'f9a68fabba69c3b81e153367b2c7521030b0fa8bb0de400c9599c8e6725f9c82',
      maxEdge: 768,
    ),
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
