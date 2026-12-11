"""Fail closed on unknown image inventory, incomplete gosu inventory or CRITICAL."""
import json
import sys


def verify(report, require_gosu=False, require_brotli=False, require_caddy_rebuild=False):
    if report.get('SchemaVersion') != 2 or not report.get('Results'):
        raise ValueError('Unknown scan report')
    if not report.get('Metadata', {}).get('OS', {}).get('Family'):
        raise ValueError('OS inventory missing')
    family = report['Metadata']['OS']['Family']
    if not any(r.get('Class') == 'os-pkgs' and r.get('Type') == family
               and r.get('Packages') for r in report['Results']):
        raise ValueError('Complete OS package inventory missing')
    vulnerabilities = [v for r in report['Results'] for v in r.get('Vulnerabilities', [])]
    if any(v.get('Severity') == 'CRITICAL' for v in vulnerabilities):
        raise ValueError('Critical findings block')
    if require_gosu:
        gosu = [r for r in report['Results'] if r.get('Type') == 'gobinary'
                and r.get('Target', '').lstrip('/').endswith('usr/local/bin/gosu')]
        if len(gosu) != 1 or not any(p.get('Name') == 'stdlib' and p.get('Version') == 'v1.27.3'
                                      for p in gosu[0].get('Packages', [])):
            raise ValueError('Rebuilt gosu standard-library inventory missing')
        modules = [p for p in gosu[0].get('Packages', []) if p.get('Name') == 'golang.org/x/sys']
        if len(modules) != 1 or modules[0].get('Version') != 'v0.44.0':
            raise ValueError('Maintained gosu x/sys inventory missing')
    if require_brotli:
        packages = [p for r in report['Results'] if r.get('Class') == 'os-pkgs'
                    for p in r.get('Packages', [])]
        if not any(p.get('Name') == 'brotli-libs' and p.get('Version') == '1.2.1-r0'
                   for p in packages):
            raise ValueError('Pinned Brotli package inventory missing')
    if require_caddy_rebuild:
        packages = [p for r in report['Results'] if r.get('Class') == 'os-pkgs' for p in r.get('Packages', [])]
        if not any(p.get('Name') == 'zlib' and p.get('Version') == '1.4-r0' for p in packages):
            raise ValueError('Pinned zlib package inventory missing')
        caddy = [r for r in report['Results'] if r.get('Type') == 'gobinary'
                 and r.get('Target', '').lstrip('/').endswith('usr/bin/caddy')]
        if len(caddy) != 1:
            raise ValueError('Rebuilt Caddy inventory missing')
        wanted = {'github.com/klauspost/compress': 'v1.20.2', 'golang.org/x/net': 'v0.62.0'}
        for name, version in wanted.items():
            if not any(p.get('Name') == name and p.get('Version') == version for p in caddy[0].get('Packages', [])):
                raise ValueError('Rebuilt Caddy module inventory missing')
    counts = {}
    for v in vulnerabilities:
        severity = v.get('Severity', 'UNKNOWN')
        counts[severity] = counts.get(severity, 0) + 1
    return {'scanKnown': True, 'critical': 0, 'counts': counts,
            'noncriticalReviewPending': bool(vulnerabilities), 'hostPullApproved': False}


if __name__ == '__main__':
    try:
        print(json.dumps(verify(json.load(open(sys.argv[1], encoding='utf-8')),
                                require_gosu='--require-gosu' in sys.argv[2:],
                                require_brotli='--require-brotli' in sys.argv[2:],
                                require_caddy_rebuild='--require-caddy-rebuild' in sys.argv[2:])))
    except (ValueError, KeyError, OSError, IndexError, TypeError):
        print('Image maintenance scan refused; inspect the package-only evidence', file=sys.stderr)
        raise SystemExit(1)
