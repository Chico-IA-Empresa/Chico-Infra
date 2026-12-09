"""Prova que o manifest publicado no ECR é a imagem escaneada: manifest único linux/arm64 cujo config digest é o image ID local."""
import json
import re
import sys

SINGLE = {'application/vnd.oci.image.manifest.v1+json', 'application/vnd.docker.distribution.manifest.v2+json'}
DIGEST = re.compile(r'^sha256:[a-f0-9]{64}$')


def verify(local_image_id, manifest):
    if not DIGEST.fullmatch(local_image_id or ''):
        raise ValueError('Local image ID is not a sha256 digest')
    if manifest.get('mediaType') not in SINGLE or 'manifests' in manifest:
        raise ValueError('Published artifact must be a single image manifest, not an index')
    config = manifest.get('config', {}).get('digest', '')
    if not DIGEST.fullmatch(config):
        raise ValueError('Published config digest missing')
    if config != local_image_id:
        raise ValueError('Published config digest differs from the scanned image')
    return {'configDigest': config}


if __name__ == '__main__':
    if len(sys.argv) != 3:
        raise SystemExit('usage: verify-fixture-publication.py LOCAL_IMAGE_ID MANIFEST_JSON')
    with open(sys.argv[2], encoding='utf-8') as handle:
        print(json.dumps(verify(sys.argv[1], json.load(handle))))
