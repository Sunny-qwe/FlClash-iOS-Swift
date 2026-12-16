#!/usr/bin/env python3
"""Replay iOS patches against a supplied core checkout without changing it."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import tempfile
import tomllib

ROOT = Path(__file__).resolve().parents[1]


def git(cwd, *args):
    result = subprocess.run(['git', '-c', 'core.autocrlf=false', *map(str, args)], cwd=cwd,
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, encoding='utf-8')
    if result.returncode:
        raise RuntimeError(result.stderr or result.stdout)
    return result.stdout


def verify(upstream):
    workflow = (ROOT/'.github/workflows/ios.yml').read_text(encoding='utf-8')
    pin = re.search(r'UPSTREAM_REF:\s*([0-9a-f]{40})', workflow).group(1)
    assert 'UPSTREAM_REPO: concord-net/concord' in workflow
    assert pin in (ROOT/'.github/workflows/ios-core-check.yml').read_text(encoding='utf-8')
    with tempfile.TemporaryDirectory(prefix='concord-ios-') as temporary:
        tree = Path(temporary)/'core'
        git(ROOT, 'clone', '--quiet', '--shared', '--no-checkout', upstream, tree)
        git(tree, 'checkout', '--quiet', '--detach', pin)
        patches = sorted((ROOT/'patches').glob('*.patch'))
        for patch in patches:
            git(tree, 'apply', '--check', patch)
            git(tree, 'apply', patch)
            print('PASS patch:', patch.name)
        schema = json.loads((tree/'schema/api.json').read_text(encoding='utf-8'))
        methods = {method['name'] for method in schema['methods']}
        registry = (tree/'crates/proto/src/registry.rs').read_text(encoding='utf-8')
        registered = set(re.findall(r'name: "([\w.]+)"', registry))
        assert methods == registered, (methods - registered, registered - methods)
        swift = '\n'.join(p.read_text(encoding='utf-8') for folder in ['ConcordiOS', 'PacketTunnel']
                          for p in (ROOT/folder).rglob('*.swift'))
        covered = set(re.findall(r'"((?:core|config|profile|proxy|delay|validate|convert|provider|rule|route|ruleSet|geo|traffic|usage|connection|log|dns|probe|network|events|engine|tun|mitm|mesh|debug)\.[\w.]+)"', swift))
        assert not methods - covered, f'Missing API names: {sorted(methods - covered)}'
        assert '"route.check"' not in swift
        for manifest in [tree/'Cargo.toml', tree/'bins/ios/Cargo.toml']:
            tomllib.loads(manifest.read_text(encoding='utf-8'))
        assert 'bins/ios' in tomllib.loads((tree/'Cargo.toml').read_text(encoding='utf-8'))['workspace']['members']
        static = (tree/'crates/tsnet/src/static_link.rs').read_text(encoding='utf-8')
        c_header = (tree/'crates/tsnet/go/cts.h').read_text(encoding='utf-8')
        script = (ROOT/'tools/build-tsnet-ios.sh').read_text(encoding='utf-8')
        for symbol in re.findall(r'fn (cts_\w+)\(', static):
            assert symbol in c_header and symbol in script, symbol
        host = (tree/'crates/controller/src/ios_host.rs').read_text(encoding='utf-8')
        host_methods = set(re.findall(r'"([\w.]+)" => encode', host))
        controller = (ROOT/'ConcordiOS/Models/TunnelController.swift').read_text(encoding='utf-8')
        whitelist = re.search(r'featureMethods: Set<String> = \[(.*?)\]', controller, re.S).group(1)
        swift_methods = set(re.findall(r'"([\w.]+)"', whitelist))
        assert swift_methods == host_methods, (swift_methods - host_methods, host_methods - swift_methods)
        print(f'PASS: {len(host_methods)} authenticated host methods match the Swift transport whitelist')
        for patch in patches:
            assert 'diff --git a/e.txt' not in patch.read_text(encoding='utf-8')
        print(f'PASS: {len(patches)} patches, {len(methods)} API names referenced, Cargo manifests, Tailscale symbols')
        print('NOTE: Name coverage and patch replay do not verify compilation or runtime behavior.')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--upstream', type=Path, required=True)
    verify(parser.parse_args().upstream.resolve())
