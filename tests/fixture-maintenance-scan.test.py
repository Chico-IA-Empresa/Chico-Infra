import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

SPEC = importlib.util.spec_from_file_location('scan', Path(__file__).resolve().parents[1] / 'scripts' / 'verify-fixture-maintenance-scan.py')
scan = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(scan)


class ScanGateTests(unittest.TestCase):
    def report(self):
        return {'SchemaVersion': 2, 'Metadata': {'OS': {'Family': 'alpine'}},
                'Results': [{'Target': 'usr/local/bin/gosu', 'Type': 'gobinary',
                             'Packages': [{'Name': 'stdlib', 'Version': 'v1.27.3'}, {'Name': 'golang.org/x/sys', 'Version': 'v0.44.0'}]},
                            {'Class': 'os-pkgs', 'Type': 'alpine',
                             'Packages': [{'Name': 'musl', 'Version': '1.2.5-r0'}]}]}

    def test_complete_inventory_passes_without_host_promotion(self):
        result = scan.verify(self.report(), True)
        self.assertEqual(result['critical'], 0)
        self.assertFalse(result['hostPullApproved'])

    def test_no_language_inventory_is_not_a_clean_gosu_scan(self):
        report = self.report()
        report['Results'] = [{'Type': 'alpine', 'Target': 'alpine'}]
        with self.assertRaises(ValueError):
            scan.verify(report, True)

    def test_old_go_stdlib_cannot_pass_rebuild_gate(self):
        report = self.report()
        report['Results'][0]['Packages'][0]['Version'] = 'v1.24.6'
        with self.assertRaises(ValueError):
            scan.verify(report, True)

    def test_old_missing_or_duplicate_xsys_is_refused(self):
        for modules in [[], [{'Name': 'golang.org/x/sys', 'Version': 'v0.1.0'}],
                        [{'Name': 'golang.org/x/sys', 'Version': 'v0.44.0'}] * 2]:
            report = self.report()
            report['Results'][0]['Packages'] = report['Results'][0]['Packages'][:1] + modules
            with self.subTest(modules=modules):
                with self.assertRaises(ValueError):
                    scan.verify(report, True)

    def test_critical_blocks_even_with_fixed_gosu(self):
        report = self.report()
        report['Results'][0]['Vulnerabilities'] = [{'Severity': 'CRITICAL'}]
        with self.assertRaises(ValueError):
            scan.verify(report, True)

    def test_other_findings_remain_pending_review(self):
        report = self.report()
        report['Results'][0]['Vulnerabilities'] = [{'Severity': 'HIGH'}]
        result = scan.verify(report, True)
        self.assertTrue(result['noncriticalReviewPending'])
        self.assertEqual(result['counts'], {'HIGH': 1})

    def test_incomplete_report_refused(self):
        for report in [{}, {'SchemaVersion': 2, 'Results': []}]:
            with self.assertRaises(ValueError):
                scan.verify(report)

    def test_os_metadata_without_os_packages_refused(self):
        report = self.report()
        report['Results'] = report['Results'][:1]
        with self.assertRaises(ValueError):
            scan.verify(report, True)

    def test_exact_brotli_inventory_passes(self):
        report = self.report()
        report['Results'][1]['Packages'].append({'Name': 'brotli-libs', 'Version': '1.2.1-r0'})
        self.assertEqual(scan.verify(report, require_brotli=True)['critical'], 0)

    def test_missing_or_different_brotli_version_refused(self):
        for version in [None, '1.2.0-r0', '1.2.1-r1']:
            report = self.report()
            if version:
                report['Results'][1]['Packages'].append({'Name': 'brotli-libs', 'Version': version})
            with self.subTest(version=version):
                with self.assertRaises(ValueError):
                    scan.verify(report, require_brotli=True)

    def test_failed_probe_preserves_only_stage_metadata(self):
        root = Path(__file__).resolve().parents[1]
        source = (root / 'fixtures/dev/image-maintenance/review.sh').read_text()
        start = source.index('task_name=setup\n')
        end = source.index('trap record_failure ERR\n', start) + len('trap record_failure ERR\n')
        harness = ('set -Eeuo pipefail\n'
                   'task_evidence="$CHICO_STAGE_TEST_DIRECTORY"\n' + source[start:end] +
                   'stage_event postgres gosu-user-drop\nfalse\n')
        bash = str(Path(os.environ.get('ProgramFiles', 'C:/Program Files')) / 'Git/bin/bash.exe') if os.name == 'nt' else shutil.which('bash')
        with tempfile.TemporaryDirectory() as directory:
            environment = dict(os.environ, CHICO_STAGE_TEST_DIRECTORY=directory.replace('\\', '/'))
            environment.pop('BASH_ENV', None)
            result = subprocess.run([bash, '--noprofile', '--norc', '-c', harness], env=environment,
                                    capture_output=True, text=True, timeout=10)
            self.assertEqual(result.returncode, 1)
            self.assertEqual(result.stdout, '')
            self.assertEqual(result.stderr, '')
            evidence = Path(directory)
            self.assertEqual(json.loads((evidence / 'failure-summary.json').read_text()),
                             {'image': 'postgres', 'stage': 'gosu-user-drop', 'exitCode': 1})
            self.assertEqual(json.loads((evidence / 'progress.jsonl').read_text()),
                             {'image': 'postgres', 'stage': 'gosu-user-drop'})

    def caddy_report(self, zlib='1.4-r0', compress='v1.20.2', net='v0.62.0'):
        report = self.report()
        report['Results'][1]['Packages'].append({'Name': 'zlib', 'Version': zlib})
        report['Results'].append({'Target': 'usr/bin/caddy', 'Type': 'gobinary',
                                  'Packages': [{'Name': 'github.com/klauspost/compress', 'Version': compress},
                                               {'Name': 'golang.org/x/net', 'Version': net}]})
        return report

    def test_rebuilt_caddy_inventory_passes(self):
        self.assertEqual(scan.verify(self.caddy_report(), require_caddy_rebuild=True)['critical'], 0)

    def test_old_zlib_or_modules_or_missing_binary_refused(self):
        for kwargs in ({'zlib': '1.3.2-r1'}, {'compress': 'v1.20.1'}, {'net': 'v0.60.0'}):
            with self.subTest(kwargs=kwargs):
                with self.assertRaises(ValueError):
                    scan.verify(self.caddy_report(**kwargs), require_caddy_rebuild=True)
        report = self.caddy_report()
        report['Results'].pop()
        with self.assertRaises(ValueError):
            scan.verify(report, require_caddy_rebuild=True)


if __name__ == '__main__':
    unittest.main()
