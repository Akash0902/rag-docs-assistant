import unittest
from types import SimpleNamespace
from unittest.mock import Mock

import numpy as np

from app.config import VECTOR_SIZE
from ingestion.onnx_encoder import MiniLMEncoder


class EncoderTests(unittest.TestCase):
    def test_padding_is_excluded_before_normalization(self):
        model = MiniLMEncoder.__new__(MiniLMEncoder)
        model.pad_id = 0
        model.tokenizer = Mock()
        model.tokenizer.encode_batch.return_value = [
            SimpleNamespace(ids=[1, 2], type_ids=[0, 0], attention_mask=[1, 1]),
            SimpleNamespace(ids=[2], type_ids=[0], attention_mask=[1]),
        ]
        model.session = Mock()
        names = ["input_ids", "attention_mask", "token_type_ids"]
        model.session.get_inputs.return_value = [SimpleNamespace(name=n) for n in names]
        hidden = np.zeros((2, 2, VECTOR_SIZE), dtype=np.float32)
        hidden[0, 0, 0] = hidden[0, 1, 1] = hidden[1, 0, 1] = 1
        hidden[1, 1, 0] = 100
        model.session.run.return_value = [hidden]
        vectors = model.encode(["two words", "one"], batch_size=2)
        np.testing.assert_allclose(vectors[:, :2], [[2**-0.5, 2**-0.5], [0, 1]])
        feed = model.session.run.call_args.args[1]
        np.testing.assert_array_equal(feed["attention_mask"], [[1, 1], [1, 0]])
