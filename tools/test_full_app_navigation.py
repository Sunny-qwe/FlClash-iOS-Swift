#!/usr/bin/env python3
"""Real ConcordiOS app, isolated simulator, real core. Never a visual PASS.
No production/CI/project edits. --source-only is intentionally not an SDK test.
"""
from __future__ import annotations
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import plistlib
import re
import shutil
import signal
import struct
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/'tools'))
from full_app_navigation_evidence import EvidenceError, summarize_navigation_evidence

PIN = '9c417da522cd7931714fc1e86205816c9cd49002'
BUNDLE = 'com.lumen.ios'
GROUP = 'group.434fff4c253add77.1'
TARGET = 'aarch64-apple-ios-sim'
ABI = ['concord_start', 'concord_open_callback', 'concord_send', 'concord_close',
       'concord_adopt_fd', 'concord_packet_channel_open', 'concord_packet_write',
       'concord_packet_read', 'concord_packet_channel_close']
CTS = ['cts_abi_version', 'cts_rx_ring_layout', 'cts_start', 'cts_rx_ring_acquire',
       'cts_rx_ring_release', 'cts_rx_space', 'cts_send', 'cts_query_dns',
       'cts_control', 'cts_link_changed', 'cts_stop']
ROUTES = [('网络','NetworkSettingsView'), ('DNS','DnsSettingsView'),
          ('附加规则','AddedRulesView'), ('脚本','ScriptsView'),
          ('代理','CustomProxiesView'), ('规则集','ProvidersView'),
          ('筛选','FiltersView'), ('图标集','IconSetsView'),
          ('模块','MitmModulesView'), ('主机名','MitmHostnameEditorView'),
          ('选项','MitmOptionsView')]
CUSTOM = ['CustomRulesView', 'CustomProvidersView', 'CustomProfileDnsView', 'CustomProfileMoreView']

class Blocked(RuntimeError):
    pass

def require(ok, why):
    if not ok:
        raise Blocked(why)

def require_direct_core_link(deps):
    """Require an exact otool dependency entry, never a stub/header/substring.

    The disposable App disables Xcode's Debug dylib layout so its executable
    must link Core directly. Embedding Core alone is not evidence of linkage.
    """
    paths = {line.strip().split(' (compatibility version ', 1)[0]
             for line in deps.splitlines()
             if line.startswith(('\t', ' ')) and ' (compatibility version ' in line}
    require('@rpath/ConcordCore.framework/ConcordCore' in paths,
            'Real app not linked to Core framework')


def simulator_entitlement_gate(data, expected):
    """Validate actual platform-7 executable __TEXT,__entitlements, not xcent/log text.

    Xcode's Simulator signature can contain an empty dict while the executable
    carries the effective simulated entitlements in this linker-created section.
    Every production entitlement/value must survive; no source-only fallback.
    """
    require(isinstance(expected, dict) and isinstance(expected.get('com.apple.security.application-groups'), list)
            and GROUP in expected['com.apple.security.application-groups'],
            'Production AppGroup entitlement missing')
    require(len(data) >= 32 and data[:4] == b'\xcf\xfa\xed\xfe', 'Entitlements require thin Mach-O64')
    cpu, _, filetype, ncmds, sizeofcmds = struct.unpack_from('<IIIII', data, 4)
    require(cpu == 0x0100000C and filetype == 2, 'Entitlements require arm64 App executable')
    limit = 32 + sizeofcmds
    require(limit <= len(data) and ncmds <= sizeofcmds // 8, 'Truncated entitlement load-command table')
    pos = 32
    platforms = []
    sections = []
    for _ in range(ncmds):
        require(pos + 8 <= limit, 'Truncated entitlement load command')
        cmd, size = struct.unpack_from('<II', data, pos)
        require(size >= 8 and pos + size <= limit, 'Invalid entitlement load command')
        require(cmd != 0x25, 'Legacy device metadata cannot authorize Simulator entitlements')
        if cmd == 0x32:
            require(size >= 24, 'Truncated entitlement build version')
            ntools = struct.unpack_from('<I', data, pos + 20)[0]
            require(24 + ntools * 8 <= size, 'Truncated entitlement build-version tools')
            platforms.append(struct.unpack_from('<I', data, pos + 8)[0])
        if cmd == 0x19:  # LC_SEGMENT_64 / section_64
            require(size >= 72, 'Truncated entitlement segment')
            segment = data[pos + 8:pos + 24].rstrip(b'\x00')
            fileoff, filesize = struct.unpack_from('<QQ', data, pos + 40)
            count = struct.unpack_from('<I', data, pos + 64)[0]
            require(72 + count * 80 == size, 'Invalid entitlement section table')
            require(fileoff + filesize <= len(data), 'Entitlement segment outside executable')
            for i in range(count):
                at = pos + 72 + i * 80
                name = data[at:at + 16].rstrip(b'\x00')
                owner = data[at + 16:at + 32].rstrip(b'\x00')
                if name != b'__entitlements':
                    continue
                require(segment == owner == b'__TEXT', 'Entitlements in wrong segment')
                length = struct.unpack_from('<Q', data, at + 40)[0]
                offset = struct.unpack_from('<I', data, at + 48)[0]
                flags = struct.unpack_from('<I', data, at + 64)[0]
                require(flags & 0xff == 0, 'Entitlements require a regular file-backed section')
                require(length > 0 and limit <= offset and fileoff <= offset
                        and offset + length <= fileoff + filesize,
                        'Entitlement section outside executable segment')
                sections.append((offset, length))
        pos += size
    require(pos == limit, 'Inconsistent entitlement load-command size')
    require(platforms and all(p == 7 for p in platforms), 'Entitlements require platform 7 IOSSIMULATOR')
    require(len(sections) == 1, 'Expected exactly one __TEXT,__entitlements section')
    offset, length = sections[0]
    payload = data[offset:offset + length]
    try:
        actual = plistlib.loads(payload.rstrip(b'\x00'))
    except Exception as error:
        raise Blocked('Invalid executable Simulator entitlement plist: ' + str(error)) from error
    require(isinstance(actual, dict), 'Simulator entitlements must be a dictionary')
    for key, value in expected.items():
        require(key in actual and type(actual[key]) is type(value) and actual[key] == value,
                'Simulator executable entitlement missing or changed: ' + key)
    return {'carrier': '__TEXT,__entitlements', 'offset': offset, 'size': length,
            'sha256': hashlib.sha256(payload).hexdigest(), 'entitlements': actual,
            'production_keys_validated': sorted(expected)}



def digest(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()

def json_write(path, value):
    Path(path).write_text(json.dumps(value, ensure_ascii=False, indent=2) + '\n')

def production_hashes(base=ROOT):
    paths = list((base/'ConcordiOS').rglob('*')) + list((base/'PacketTunnel').rglob('*'))
    paths += [base/'ConcordiOS.xcodeproj/project.pbxproj', base/'.github/workflows/ios.yml']
    paths += [base/'rust/concord-ios-ffi/Cargo.toml', base/'rust/concord-ios-ffi/build.rs']
    paths += list((base/'rust/concord-ios-ffi/src').rglob('*.rs'))
    return {str(p.relative_to(base)): digest(p) for p in sorted(paths) if p.is_file()}

def inventory():
    workflow = (ROOT/'.github/workflows/ios.yml').read_text()
    require(re.search(r'UPSTREAM_REF:\s*'+PIN+r'\b', workflow), 'Existing upstream SHA differs; audit before building')
    hub = (ROOT/'ConcordiOS/Views/AdvancedConfigView.swift').read_text()
    tools = (ROOT/'ConcordiOS/Views/ToolsView.swift').read_text()
    custom = (ROOT/'ConcordiOS/Views/CustomProfileView.swift').read_text()
    typed = re.findall(r'navigate\(\.(\w+)\)', hub)
    direct = re.findall(r'\b(Mitm(?:Modules|HostnameEditor|Options)View)\(\)', hub)
    require(len(typed) == 8 and len(direct) == 3, 'Advanced inventory drift: expected 8 enum + 3 direct routes')
    for key in typed:
        require(re.search(r'case \.'+key+r':', tools), 'Missing Tools destination '+key)
    for name in CUSTOM:
        require(name+'(profileID: profile.id)' in custom, 'Missing real custom route '+name)
    suite = (ROOT/'tools/fixture/FullAppNavigationUITests.swift').read_text()
    for label, _ in ROUTES:
        require('"'+label+'"' in suite, 'Missing XCTest route '+label)
    require('@main' not in suite and 'chrome-state' not in suite, 'UITest must not replace app entry/navigation')
    return {'advanced_enum': typed, 'advanced_direct': direct, 'custom': CUSTOM,
            'scope': '11 Advanced + 4 newly created custom profile entries; source only'}

class Runner:
    def __init__(self, args):
        self.args = args
        self.out = Path(args.artifacts_dir).resolve()
        require(self.out != ROOT and ROOT not in self.out.parents or self.out.is_relative_to(ROOT/'build'),
                'Artifacts must be outside production tree or under build/')
        self.out.mkdir(parents=True, exist_ok=True)
        self.manifest_path = self.out/'manifest.json'
        self.m = {'status': 'NOT_RUN', 'stage': args.stage, 'visual_acceptance': 'NOT_VERIFIED',
                  'commands': [], 'upstream_pin': PIN, 'target': TARGET, 'started': time.time()}
        self.udid = None
        self.before = production_hashes()
        self.persist()

    def persist(self):
        json_write(self.manifest_path, self.m)
        json_write(self.out/('manifest-'+self.args.stage+'.json'), self.m)

    def run(self, cmd, *, cwd=None, env=None, timeout=900, log=None):
        cmd = [str(x) for x in cmd]
        number = len(self.m['commands'])
        path = self.out/(log or (self.args.stage+'-command-%03d.log' % number))
        self.m['commands'].append({'argv': cmd, 'cwd': str(cwd or ROOT), 'log': str(path)})
        self.persist()
        print('+', ' '.join(cmd), flush=True)
        with path.open('w') as h:
            result = subprocess.run(cmd, cwd=cwd or ROOT, env=env, stdout=h,
                                    stderr=subprocess.STDOUT, timeout=timeout)
        self.m['commands'][-1]['returncode'] = result.returncode
        self.persist()
        text = path.read_text(errors='replace')
        require(result.returncode == 0, 'Command failed; see '+str(path)+'\n'+text[-5000:])
        return text.strip()

    def preflight(self):
        require(platform.system() == 'Darwin' and platform.machine() == 'arm64',
                'Real run requires Apple Silicon macOS, Xcode and Simulator (Linux source-only is not a UI run)')
        for tool in ['xcrun', 'xcodebuild', 'git', 'rustup', 'cargo', 'rustc', 'go', 'ruby', 'cmake', 'ninja', 'rg']:
            require(shutil.which(tool), 'Missing tool: '+tool)
        self.run(['xcodebuild','-version'])
        self.run(['xcrun','--sdk','iphonesimulator','--show-sdk-path'])
        self.run(['ruby','-rxcodeproj','-e','puts Xcodeproj::VERSION'])

    def platform_gate(self, path, archive=False):
        """Require unambiguous LC_BUILD_VERSION IOSSIMULATOR, not just arm64."""
        data = Path(path).read_bytes()
        members = []
        if archive:
            require(data.startswith(b'!<arch>\n'), 'Not an ar archive: '+str(path))
            pos = 8
            metadata = {'/', '//', '/SYM64/', '__.SYMDEF', '__.SYMDEF SORTED',
                        '__.SYMDEF_64', '__.SYMDEF_64 SORTED'}
            while pos < len(data):
                require(pos+60 <= len(data), 'Truncated archive member header')
                header = data[pos:pos+60]
                require(header[58:60] == b'`\n', 'Invalid archive member header')
                field = header[48:58].strip()
                require(re.fullmatch(rb'[0-9]+', field), 'Invalid archive member size')
                size = int(field)
                start = pos+60; end = start+size
                require(end <= len(data), 'Truncated archive member body')
                name = header[:16].decode(errors='replace').strip()
                body = data[start:end]
                if name.startswith('#1/'):
                    field = name[3:]
                    require(re.fullmatch(r'[0-9]+', field), 'Invalid BSD archive filename size')
                    n = int(field)
                    require(0 < n <= len(body), 'Truncated BSD archive filename')
                    name = body[:n].decode(errors='replace').rstrip('\x00')
                    body = body[n:]
                if name.endswith('/') and name not in {'/', '//', '/SYM64/'}:
                    name = name[:-1]
                if name not in metadata:
                    require(body[:4] == b'\xcf\xfa\xed\xfe',
                            'Unsupported archive object (fat/bitcode/unknown): '+name)
                    members.append((name, body))
                pos = end
                if size % 2:
                    require(pos < len(data), 'Missing archive padding byte')
                    require(data[pos:pos+1] == b'\n', 'Invalid archive padding byte')
                    pos += 1
            require(pos == len(data), 'Unconsumed archive trailing bytes')
        else:
            members = [(Path(path).name, data)]
        require(members, 'No Mach-O objects: '+str(path))
        records = []
        for name, body in members:
            require(len(body) >= 32 and body[:4] == b'\xcf\xfa\xed\xfe', 'Not thin little-endian Mach-O64: '+name)
            cpu = struct.unpack_from('<I', body, 4)[0]
            require(cpu == 0x0100000C, 'Not arm64: '+name)
            ncmds, sizeofcmds = struct.unpack_from('<II', body, 16)
            limit = 32+sizeofcmds
            require(limit <= len(body) and ncmds <= sizeofcmds//8, 'Truncated Mach-O command table: '+name)
            pos = 32; platforms = []
            for _ in range(ncmds):
                require(pos+8 <= limit, 'Truncated Mach-O load command: '+name)
                cmd, size = struct.unpack_from('<II', body, pos)
                require(size >= 8 and pos+size <= limit, 'Invalid Mach-O load command: '+name)
                if cmd == 0x32:
                    require(size >= 24, 'Truncated LC_BUILD_VERSION: '+name)
                    ntools = struct.unpack_from('<I', body, pos+20)[0]
                    require(24+ntools*8 <= size, 'Truncated build-version tool table: '+name)
                    platforms.append(struct.unpack_from('<I', body, pos+8)[0])
                require(cmd != 0x25, 'Ambiguous legacy iPhoneOS platform; refusing to call it a simulator slice: '+name)
                pos += size
            require(pos == limit, 'Inconsistent Mach-O load-command size: '+name)
            require(platforms and all(x == 7 for x in platforms),
                    'Expected LC_BUILD_VERSION platform 7 IOSSIMULATOR: '+name+' '+str(platforms))
            records.append({'member': name, 'platforms': platforms})
        self.m.setdefault('platform_gates', {})[str(path)] = records
        self.persist()

    def symbols(self, path, names):
        text = self.run(['xcrun','nm','-gU',path])
        for name in names:
            require(re.search(r'\b_'+re.escape(name)+r'$', text, re.M), 'Missing ABI symbol '+name+' in '+str(path))

    def core(self):
        base = self.out/'core'
        marker = base/'.full-app-navigation-core'
        require(not base.exists() or marker.exists() or not any(base.iterdir()),
                'Refusing to clean an unmarked pre-existing core work directory')
        base.mkdir(exist_ok=True)
        marker.write_text('Owned disposable FullAppNavigation core workspace\n')
        upstream = base/'upstream'
        if not upstream.exists():
            self.run(['git','clone','--no-checkout','https://github.com/Vialibrex/concord.git',upstream], timeout=1200)
        self.run(['git','fetch','--depth','1','origin',PIN], cwd=upstream, timeout=1200)
        # This is ONLY the generated, isolated upstream checkout, never ROOT/upstream.
        self.run(['git','checkout','--force','--detach',PIN], cwd=upstream)
        self.run(['git','clean','-fdx'], cwd=upstream)
        require(self.run(['git','rev-parse','HEAD'], cwd=upstream) == PIN, 'Upstream pin mismatch')
        patch_hashes = {}
        for patch in sorted((ROOT/'patches').glob('*.patch')):
            self.run(['git','apply','--check',patch], cwd=upstream)
            self.run(['git','apply',patch], cwd=upstream)
            patch_hashes[patch.name] = digest(patch)
        gate = upstream/'crates/tsnet/build.rs'
        source = gate.read_text()
        old = 'if env::var("TARGET").as_deref() != Ok("aarch64-apple-ios") {'
        new = 'if !matches!(env::var("TARGET").as_deref(), Ok("aarch64-apple-ios") | Ok("aarch64-apple-ios-sim")) {'
        require(source.count(old) == 1, 'tsnet build gate drift; do not guess a simulator patch')
        gate.write_text(source.replace(old,new))
        (base/'isolated-upstream.diff').write_text(self.run(['git','diff'],cwd=upstream))
        ca = base/'cacert.pem'
        self.run(['curl','-fL','--retry','3','-o',ca,'https://curl.se/ca/cacert-2026-09-25.pem'])
        require(digest(ca) == 'a41b5d356aea97a529fe27e0f7316d2f9d946d75927476cf9cf1b90637d00505', 'Pinned CA checksum mismatch')
        shutil.copy2(ca,upstream/'assets/ca-certificates.crt')
        sdk = self.run(['xcrun','--sdk','iphonesimulator','--show-sdk-path'])
        env = os.environ.copy()
        env.update(SDKROOT=sdk, IPHONEOS_DEPLOYMENT_TARGET='17.0', CMAKE_OSX_SYSROOT=sdk,
                   CARGO_TARGET_DIR=str(upstream/'target'),
                   CMAKE_OSX_ARCHITECTURES='arm64', CONCORD_TSNET_LIB_DIR=str(base/'tsnet'))
        wrappers = {}
        for compiler in ['clang','clang++']:
            wrapper = base/(compiler+'-sim.sh')
            wrapper.write_text('#!/bin/sh\nexec xcrun --sdk iphonesimulator '+compiler+' --target=arm64-apple-ios17.0-simulator -isysroot "'+sdk+'" "$@"\n')
            wrapper.chmod(0o755); wrappers[compiler] = str(wrapper)
        env.update(CC=wrappers['clang'], CXX=wrappers['clang++'],
                   CC_aarch64_apple_ios_sim=wrappers['clang'], CXX_aarch64_apple_ios_sim=wrappers['clang++'],
                   CARGO_TARGET_AARCH64_APPLE_IOS_SIM_LINKER=wrappers['clang'],
                   BINDGEN_EXTRA_CLANG_ARGS_aarch64_apple_ios_sim='--sysroot='+sdk+' --target=arm64-apple-ios17.0-simulator')
        go_dir = upstream/'crates/tsnet/go'
        want = re.search(r'^toolchain\s+(\S+)',(go_dir/'go.mod').read_text(),re.M)
        require(want, 'Go toolchain pin absent')
        env['GOTOOLCHAIN'] = 'local'
        require(self.run(['go','env','GOVERSION'],env=env,cwd=go_dir) == want.group(1), 'Install exact '+want.group(1)+'; do not silently change Go toolchain')
        archive = base/'tsnet/libconcord_tsnet.a'; archive.parent.mkdir(exist_ok=True)
        go_env = dict(env, GOOS='ios', GOARCH='arm64', CGO_ENABLED='1')
        tags = ' '.join((go_dir/'omit-tags.txt').read_text().splitlines())
        self.run(['go','build','-buildmode=c-archive','-trimpath','-buildvcs=false','-tags',tags,
                  '-ldflags','-s -w -buildid=','-o',archive,'.'],cwd=go_dir,env=go_env,timeout=2400,log='core-go-build.log')
        self.platform_gate(archive,True); self.symbols(archive,CTS)
        self.run(['rustup','target','add',TARGET],cwd=upstream,timeout=1200)
        clang = Path(self.run(['xcrun','--find','clang']))
        runtimes = list((clang.parent.parent/'lib/clang').rglob('libclang_rt.iossim.a'))
        require(runtimes, 'Simulator compiler-rt libclang_rt.iossim.a missing; no device substitute allowed')
        env['RUSTFLAGS'] = '-C link-arg='+str(runtimes[0])+' -C link-arg=-framework -C link-arg=CoreFoundation -C link-arg=-framework -C link-arg=Security'
        self.run(['cargo','build','--release','--target',TARGET,'-p','concord-ios'],cwd=upstream,env=env,timeout=5400,log='core-rust-build.log')
        dylib = upstream/'target'/TARGET/'release/libconcord_ios.dylib'
        self.platform_gate(dylib); self.symbols(dylib,ABI)
        ffi = base/'ffi'; ffi.mkdir(exist_ok=True)
        for name in ['Cargo.toml','build.rs']:
            shutil.copy2(ROOT/'rust/concord-ios-ffi'/name,ffi/name)
        shutil.copytree(ROOT/'rust/concord-ios-ffi/src',ffi/'src',dirs_exist_ok=True)
        self.run(['rustup','target','add',TARGET],cwd=ffi,timeout=1200)
        ffi_env = dict(env, CARGO_TARGET_DIR=str(ffi/'target'))
        self.run(['cargo','build','--release','--target',TARGET],cwd=ffi,env=ffi_env,timeout=1200,log='core-ffi-build.log')
        ffi_lib = ffi/'target'/TARGET/'release/libconcord_ios_ffi.a'
        self.platform_gate(ffi_lib,True)
        stamp = {'pin': PIN, 'patches': patch_hashes, 'dylib': str(dylib), 'ffi': str(ffi_lib),
                 'dylib_sha256': digest(dylib), 'ffi_sha256': digest(ffi_lib), 'go_sha256': digest(archive),
                 'target': TARGET, 'ffi_sources': {k:v for k,v in self.before.items() if k.startswith('rust/')},
                 'scope': 'full upstream core; isolated tsnet target gate extension only'}
        json_write(base/'core.json',stamp)
        self.m['core'] = stamp; self.persist()

    def build(self):
        stamp_path = self.out/'core/core.json'
        require(stamp_path.exists(), 'Run --stage core first (or --stage all)')
        stamp = json.loads(stamp_path.read_text())
        require(stamp['pin'] == PIN and stamp['target'] == TARGET, 'Core provenance mismatch')
        require(stamp.get('ffi_sources') == {k:v for k,v in self.before.items() if k.startswith('rust/')},
                'FFI production sources changed since core build')
        for key in ['dylib','ffi']:
            require(digest(stamp[key]) == stamp[key+'_sha256'], 'Changed core artifact: '+key)
            self.platform_gate(stamp[key], key == 'ffi')
        for patch in sorted((ROOT/'patches').glob('*.patch')):
            require(stamp['patches'].get(patch.name) == digest(patch), 'Patch changed since core build: '+patch.name)
        copy = self.out/'project'
        if copy.exists():
            require((copy/'.full-app-navigation-copy').exists(), 'Refusing to replace unmarked project directory')
            shutil.rmtree(copy)
        copy.mkdir()
        (copy/'.full-app-navigation-copy').write_text('Generated disposable full app copy\n')
        for name in ['ConcordiOS','PacketTunnel','ConcordiOS.xcodeproj']:
            shutil.copytree(ROOT/name,copy/name)
        ffi_dst = copy/'rust/concord-ios-ffi/target'/TARGET/'release'
        ffi_dst.mkdir(parents=True)
        shutil.copy2(stamp['ffi'],ffi_dst/'libconcord_ios_ffi.a')
        framework = copy/'build/Frameworks/ConcordCore.framework'; framework.mkdir(parents=True)
        binary = framework/'ConcordCore'
        shutil.copy2(stamp['dylib'],binary)
        self.run(['xcrun','install_name_tool','-id','@rpath/ConcordCore.framework/ConcordCore',binary])
        info = {'CFBundleDevelopmentRegion':'en','CFBundleExecutable':'ConcordCore',
                'CFBundleIdentifier':'com.lumen.ios.ConcordCore','CFBundleInfoDictionaryVersion':'6.0',
                'CFBundleName':'ConcordCore','CFBundlePackageType':'FMWK',
                'CFBundleShortVersionString':'1.0','CFBundleVersion':'1',
                'MinimumOSVersion':'17.0','CFBundleSupportedPlatforms':['iPhoneSimulator']}
        (framework/'Info.plist').write_bytes(plistlib.dumps(info))
        self.platform_gate(binary); self.symbols(binary,ABI)
        self.run(['xcrun','codesign','--force','--sign','-',framework])
        shutil.copy2(ROOT/'tools/fixture/FullAppNavigationUITests.swift',copy/'FullAppNavigationUITests.swift')
        # Never rewrite production sources to repair compile errors.
        for rel, sha in self.before.items():
            if rel.startswith(('ConcordiOS/','PacketTunnel/')):
                require(digest(copy/rel) == sha, 'Production copy differs: '+rel)
        generator = self.run(['ruby',ROOT/'tools/full_app_navigation_project.rb',copy],log='project-generation.log')
        self.m['project_generator'] = generator
        self.run(['xcodebuild','-project',copy/'ConcordiOS.xcodeproj','-scheme','FullAppNavigation',
                  '-configuration','Debug','-sdk','iphonesimulator','-destination','generic/platform=iOS Simulator',
                  '-derivedDataPath',self.out/'DerivedData','ARCHS=arm64','ONLY_ACTIVE_ARCH=YES',
                  'CODE_SIGN_STYLE=Manual','CODE_SIGN_IDENTITY=-','CODE_SIGNING_ALLOWED=YES',
                  'build-for-testing'],timeout=2400,log='app-build-for-testing.log')
        app = self.out/'DerivedData/Build/Products/Debug-iphonesimulator/ConcordiOS.app'
        require((app/'ConcordiOS').exists(), 'Real app build product missing')
        self.platform_gate(app/'ConcordiOS')
        require(not (app/'PlugIns/PacketTunnel.appex').exists(), 'Disposable simulator copy unexpectedly embeds NE')
        embedded = app/'Frameworks/ConcordCore.framework/ConcordCore'
        self.platform_gate(embedded); self.symbols(embedded,ABI)
        deps = self.run(['xcrun','otool','-L',app/'ConcordiOS'])
        require_direct_core_link(deps)
        self.run(['xcrun','codesign','-d','--entitlements',':-',app],log='app-entitlements.log')
        # Simulator uses __TEXT,__entitlements; codesign above remains required
        # diagnostic evidence, not a source-plist/log-text substitute for it.
        expected_entitlements = plistlib.loads((copy/'ConcordiOS/ConcordiOS.entitlements').read_bytes())
        entitlements = simulator_entitlement_gate((app/'ConcordiOS').read_bytes(), expected_entitlements)
        json_write(self.out/'app-simulator-entitlements.log', entitlements)
        self.m['simulator_entitlements'] = entitlements
        self.persist()
        build_stamp = {'app':str(app),'core':stamp,'production_hashes':self.before,
                       'embedded_core_sha256':digest(embedded), 'uitest_sha256':digest(copy/'FullAppNavigationUITests.swift'),
                       'simulator_entitlements':entitlements}
        json_write(self.out/'build.json',build_stamp)
        self.m['build'] = build_stamp; self.persist()

    def make_simulator(self):
        runtimes = json.loads(self.run(['xcrun','simctl','list','runtimes','-j']))['runtimes']
        runtimes = [r for r in runtimes if r.get('isAvailable') and '.iOS-' in r['identifier']]
        if self.args.runtime:
            runtimes = [r for r in runtimes if r['identifier'] == self.args.runtime]
        require(runtimes, 'No available requested iOS Simulator runtime')
        runtime = sorted(runtimes,key=lambda r:tuple(int(x) for x in r['version'].split('.')))[-1]
        require(int(runtime['version'].split('.')[0]) >= 17, 'Runtime older than deployment target')
        devices = json.loads(self.run(['xcrun','simctl','list','devicetypes','-j']))['devicetypes']
        version = [int(x) for x in runtime['version'].split('.')]
        version = (version+[0,0])[:3]
        runtime_number = (version[0] << 16) | (version[1] << 8) | version[2]
        devices = [d for d in devices if d['name'].startswith('iPhone') and
                   d.get('minRuntimeVersion',0) <= runtime_number <= d.get('maxRuntimeVersion',0xffffffff)]
        if self.args.device_type:
            devices = [d for d in devices if d['identifier'] == self.args.device_type]
        require(devices, 'No compatible iPhone device type')
        # Prefer ordinary phone, not an arbitrary existing user simulator.
        preferred = next((d for d in devices if d['name'] == 'iPhone 16'), devices[-1])
        self.udid = self.run(['xcrun','simctl','create','FullAppNavigation-'+str(int(time.time())),
                              preferred['identifier'],runtime['identifier']])
        self.m['simulator'] = {'udid':self.udid,'runtime':runtime,'device':preferred,'created_by_this_run':True}
        self.persist()
        self.run(['xcrun','simctl','boot',self.udid])
        self.run(['xcrun','simctl','bootstatus',self.udid,'-b'],timeout=300)

    def core_boot_gate(self, app):
        self.run(['xcrun','simctl','install',self.udid,app])
        self.run(['xcrun','simctl','launch','--terminate-running-process',self.udid,BUNDLE,
                  '-ConcordiOS.appLanguage','zh-Hans','-AppleLanguages','(zh-Hans)'])
        data = Path(self.run(['xcrun','simctl','get_app_container',self.udid,BUNDLE,'data']))
        group = Path(self.run(['xcrun','simctl','get_app_container',self.udid,BUNDLE,GROUP]))
        require(data.is_dir() and group.is_dir(), 'AppGroup/data container unavailable')
        require('CoreSimulator' in str(data) and self.udid in str(data), 'Not the dedicated simulator app container')
        report = data/'Library/Application Support/ConcordAppCore/last-boot-report.txt'
        deadline = time.monotonic()+300
        while time.monotonic() < deadline:
            if report.exists():
                text = report.read_text(errors='replace')
                if '结果：成功' in text or '结果: 成功' in text:
                    break
                if '结果：失败' in text or '结果: 失败' in text:
                    raise Blocked('Real Core startup failed: '+text)
            time.sleep(2)
        else:
            raise Blocked('Real Core successful boot report absent after 300s; no sample fallback')
        require((group/'config.yaml').is_file(), 'AppGroup shared minimal config not created')
        (self.out/'real-core-boot-report.txt').write_text(text)
        self.m['runtime_gates'] = {'app_data':str(data),'app_group':str(group),
            'boot_report':str(report),'successful_real_core_boot':True,'vpn_started_by_runner':False}
        self.persist()
        self.run(['xcrun','simctl','terminate',self.udid,BUNDLE])
        return data, group

    def test(self):
        build_file = self.out/'build.json'
        require(build_file.exists(), 'Run --stage build first (or --stage all)')
        build = json.loads(build_file.read_text())
        require(build['production_hashes'] == self.before, 'Production snapshot changed since build; rebuild rather than test stale app')
        require(build['uitest_sha256'] == digest(ROOT/'tools/fixture/FullAppNavigationUITests.swift'), 'UITest changed since build; rebuild')
        app = Path(build['app'])
        expected_entitlements = plistlib.loads((ROOT/'ConcordiOS/ConcordiOS.entitlements').read_bytes())
        entitlements = simulator_entitlement_gate((app/'ConcordiOS').read_bytes(), expected_entitlements)
        require(entitlements == build.get('simulator_entitlements'), 'Simulator executable entitlements changed after build')
        embedded = app/'Frameworks/ConcordCore.framework/ConcordCore'
        require(digest(embedded) == build['embedded_core_sha256'], 'Embedded core changed after build')
        self.platform_gate(embedded)
        self.make_simulator()
        data, group = self.core_boot_gate(app)
        runs = list((self.out/'DerivedData/Build/Products').glob('*.xctestrun'))
        require(len(runs) == 1, 'Expected one generated xctestrun; found '+str(runs))
        self.m['ui_runs'] = {}
        for theme in ['light','dark']:
            directory = self.out/theme; directory.mkdir(exist_ok=True)
            result = directory/'FullAppNavigation.xcresult'
            require(not result.exists(), 'Existing xcresult would mix evidence; use a fresh artifacts dir or remove only the prior generated theme directory')
            self.run(['xcrun','simctl','ui',self.udid,'appearance',theme])
            self.run(['xcrun','simctl','status_bar',self.udid,'override','--time','9:41','--batteryState','charged','--batteryLevel','100'])
            movie = directory/'screen.mov'
            recording_log = (directory/'recording.log').open('w')
            recorder = subprocess.Popen(['xcrun','simctl','io',self.udid,'recordVideo','--codec=h264',str(movie)],
                                         stdout=recording_log,stderr=subprocess.STDOUT)
            self.m['ui_runs'][theme] = {'status':'RUNNING','video':str(movie),'result':str(result)}
            self.persist()
            try:
                # No build here: exact copied production app and XCTest from build-for-testing.
                self.run(['xcodebuild','test-without-building','-xctestrun',runs[0],
                    '-destination','platform=iOS Simulator,id='+self.udid,
                    '-resultBundlePath',result,'-parallel-testing-enabled','NO',
                    '-maximum-concurrent-test-simulator-destinations','1',
                    '-only-testing:FullAppNavigationUITests/FullAppNavigationUITests/testFullAppNavigation'],
                    timeout=self.args.test_timeout,log=theme+'-xcodebuild-test.log')
            finally:
                if recorder.poll() is None:
                    recorder.send_signal(signal.SIGINT)
                    try: recorder.wait(timeout=45)
                    except subprocess.TimeoutExpired:
                        recorder.terminate(); recorder.wait(timeout=15)
                recording_log.close()
                if result.exists():
                    self.run(['xcrun','xcresulttool','export','attachments','--path',result,
                              '--output-path',directory/'attachments'],timeout=180,log=theme+'-attachment-export.log')
            log = (self.out/(theme+'-xcodebuild-test.log')).read_text(errors='replace')
            self.m['ui_runs'][theme]['console_completion_marker'] = 'FULL_APP_NAVIGATION_COMPLETE 11+4' in log
            require(movie.exists() and movie.stat().st_size > 1024, 'Simulator recording missing/empty')
            records = []
            for f in (directory/'attachments').rglob('*'):
                if not f.is_file() or f.stat().st_size > 1000000:
                    continue
                try:
                    value = json.loads(f.read_text())
                    if isinstance(value,dict) and value.get('scope') == 'real-app-system-screenshot':
                        records.append(value)
                except (ValueError,UnicodeError):
                    pass
            json_write(directory/'background-samples.json',records)
            try:
                coverage = summarize_navigation_evidence(records)
            except EvidenceError as error:
                coverage = {'status':'BLOCKED', 'reason':str(error), 'visual_acceptance':'REVIEW_REQUIRED'}
                json_write(directory/'coverage-summary.json',coverage)
                self.m['ui_runs'][theme]['coverage'] = coverage
                self.persist()
                raise Blocked(str(error)) from error
            json_write(directory/'coverage-summary.json',coverage)
            self.m['ui_runs'][theme]['coverage'] = coverage
            self.persist()
            by_step = {r['step']:r for r in records}
            require('profiles-root-returned' in by_step, 'XCTest completion attachment missing; no complete UI smoke claim')
            require('native-network-route-list' in by_step and 'native-iconset-preview' in by_step,
                    'Native secondary-page coverage missing; hidden-parent bar recovery unverified')
            expected = [prefix+str(i)+'-enter-'+str(attempt)
                        for prefix,count in [('A',11),('C',4)] for i in range(1,count+1) for attempt in [1,2]]
            for step in expected:
                require(step in by_step, 'Missing per-route screenshot/sample record: '+theme+' '+step)
                require(all(isinstance(by_step[step].get(roi,{}).get('rgb_mean'),list)
                            and len(by_step[step][roi]['rgb_mean']) == 3
                            for roi in ['top_background','body_background']),
                        'Background ROI unavailable (AX/SDK issue), not a visual PASS: '+step)
            json_write(directory/'background-samples.json',records)
            profiles = group/'custom-profiles.json'
            require(profiles.exists() and json.loads(profiles.read_text()) == [],
                    'Untouched draft not discarded by real root back; inspect dedicated simulator container')
            self.m['ui_runs'][theme]['status'] = 'UI_SMOKE_COMPLETED_VISUAL_REVIEW_REQUIRED'
            self.m['ui_runs'][theme]['sample_records'] = len(records)
            self.persist()
        self.m['status'] = 'UI_SMOKE_COMPLETED_VISUAL_REVIEW_REQUIRED'

    def cleanup(self):
        if self.udid and not self.args.keep_simulator:
            # UDID can only come from this runner's simctl create, never 'booted'.
            for action in ['shutdown','delete']:
                try: self.run(['xcrun','simctl',action,self.udid],timeout=120)
                except Exception as e: self.m.setdefault('cleanup_warnings',[]).append(str(e))
        after = production_hashes()
        if after != self.before:
            self.m['status'] = 'BLOCKED'
            self.m['source_integrity_error'] = 'Production files changed during run; do not claim an immutable source build'
        self.m['production_sources_unchanged'] = after == self.before
        self.m['finished'] = time.time()
        self.persist()

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source-only',action='store_true')
    parser.add_argument('--stage',choices=['core','build','test','all'],default='all')
    parser.add_argument('--artifacts-dir',default=str(ROOT/'build/full-app-navigation'))
    parser.add_argument('--expected-source-revision',help='Require this exact production Git HEAD (facilities may remain untracked)')
    parser.add_argument('--runtime',help='Exact installed iOS Simulator runtime identifier')
    parser.add_argument('--device-type',help='Exact compatible iPhone device type identifier')
    parser.add_argument('--keep-simulator',action='store_true',help='Keep ONLY the disposable simulator created by this run')
    parser.add_argument('--test-timeout',type=int,default=2400)
    args = parser.parse_args()
    runner = None
    try:
        routes = inventory()
        runner = Runner(args)
        runner.m['inventory'] = routes
        runner.m['additional_scope_blockers'] = {
            'ProviderDetailView': 'BLOCKED: production requires a running VPN or sample mode; prohibited in live VPN-off smoke',
            'interactive_pop_cancellation': 'EVIDENCE_REQUIRED: native edge-pop candidates and content-offset gestures are separately recorded; no percent-driven-pop PASS'}
        runner.m['source_head'] = runner.run(['git','rev-parse','HEAD'])
        candidate = os.environ.get('FULL_APP_PRODUCTION_CANDIDATE') or runner.m['source_head']
        require(len(candidate) == 40 and all(c in '0123456789abcdef' for c in candidate),
                'Reported production candidate must be an exact commit')
        runner.m['production_candidate_reported'] = candidate
        if args.expected_source_revision:
            require(runner.m['source_head'] == args.expected_source_revision, 'Production Git HEAD differs from requested candidate')
        if args.source_only:
            compile(Path(__file__).read_text(),__file__,'exec')
            runner.m['status'] = 'SOURCE_ONLY'
            print('SOURCE_ONLY: 11+4 real route inventory and Python syntax checked. No Swift/SDK build, Core run, UI, pixels or black-line PASS.')
        else:
            runner.preflight()
            if args.stage in ['core','all']: runner.core()
            if args.stage in ['build','all']: runner.build()
            if args.stage in ['test','all']: runner.test()
            if args.stage not in ['test','all']:
                runner.m['status'] = args.stage.upper()+'_BUILT_NOT_UI_TESTED'
        runner.persist()
    except (Exception,KeyboardInterrupt) as e:
        if runner:
            runner.m['status'] = 'BLOCKED'; runner.m['blocker'] = str(e); runner.persist()
        print('BLOCKED:',e,file=sys.stderr)
        return 2
    finally:
        if runner: runner.cleanup()
    return 0 if runner and runner.m['status'] != 'BLOCKED' else 2

if __name__ == '__main__':
    raise SystemExit(main())
