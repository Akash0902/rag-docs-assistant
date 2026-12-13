"""Local CPU inference for the pinned MiniLM ONNX export."""

import numpy as np

from app.config import MODEL_LIMIT, MODEL_NAME, MODEL_REVISION, VECTOR_SIZE


class MiniLMEncoder:
    max_seq_length = MODEL_LIMIT

    def __init__(self):
        import onnxruntime as ort
        from huggingface_hub import hf_hub_download
        from tokenizers import Tokenizer

        def artifact(filename):
            return hf_hub_download(MODEL_NAME, filename, revision=MODEL_REVISION)

        self.tokenizer = Tokenizer.from_file(artifact("tokenizer.json"))
        self.tokenizer.no_truncation()
        self.tokenizer.no_padding()
        self.pad_id = self.tokenizer.token_to_id("[PAD]")
        if self.pad_id is None:
            raise ValueError("Missing tokenizer padding token.")
        self.session = ort.InferenceSession(
            artifact("onnx/model.onnx"), providers=["CPUExecutionProvider"]
        )

    def encode(self, texts, batch_size):
        rows = []
        for start in range(0, len(texts), batch_size):
            tokens = self.tokenizer.encode_batch(texts[start:start + batch_size])
            width = max(len(item.ids) for item in tokens)
            if width > self.max_seq_length:
                raise ValueError("Input exceeds the embedding model's token limit.")
            ids = np.full((len(tokens), width), self.pad_id, dtype=np.int64)
            mask = np.zeros_like(ids)
            types = np.zeros_like(ids)
            for i, item in enumerate(tokens):
                length = len(item.ids)
                ids[i, :length] = item.ids
                mask[i, :length] = item.attention_mask
                types[i, :length] = item.type_ids
            inputs = {"input_ids": ids, "attention_mask": mask, "token_type_ids": types}
            feed = {node.name: inputs[node.name] for node in self.session.get_inputs()}
            hidden = self.session.run(["last_hidden_state"], feed)[0]
            if hidden.shape != (*ids.shape, VECTOR_SIZE):
                raise ValueError("Unexpected MiniLM output shape.")
            weights = mask[:, :, None].astype(np.float32)
            pooled = (hidden * weights).sum(axis=1) / weights.sum(axis=1)
            rows.extend(pooled / np.maximum(np.linalg.norm(pooled, axis=1, keepdims=True), 1e-12))
        return np.asarray(rows, dtype=np.float32).reshape(-1, VECTOR_SIZE)
