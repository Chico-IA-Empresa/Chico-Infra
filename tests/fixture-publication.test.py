import importlib.util
from pathlib import Path
import unittest

SPEC = importlib.util.spec_from_file_location('pub', Path(__file__).resolve().parents[1] / 'scripts' / 'verify-fixture-publication.py')
pub = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(pub)
A = 'sha256:' + 'a' * 64
B = 'sha256:' + 'b' * 64
OCI = 'application/vnd.oci.image.manifest.v1+json'


class PublicationTests(unittest.TestCase):
    def test_matching_single_manifest_passes(self):
        self.assertEqual(pub.verify(A, {'mediaType': OCI, 'config': {'digest': A}}), {'configDigest': A})

    def test_different_config_is_refused(self):
        with self.assertRaises(ValueError):
            pub.verify(A, {'mediaType': OCI, 'config': {'digest': B}})

    def test_index_is_refused(self):
        with self.assertRaises(ValueError):
            pub.verify(A, {'mediaType': 'application/vnd.oci.image.index.v1+json', 'manifests': [{}], 'config': {'digest': A}})

    def test_bad_local_id_or_missing_config_is_refused(self):
        with self.assertRaises(ValueError):
            pub.verify('latest', {'mediaType': OCI, 'config': {'digest': A}})
        with self.assertRaises(ValueError):
            pub.verify(A, {'mediaType': OCI})


if __name__ == '__main__':
    unittest.main()
