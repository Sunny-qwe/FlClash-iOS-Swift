#!/usr/bin/env python3
"""Facility/source contracts ONLY. These tests never claim iOS UI execution."""
import importlib.util
from pathlib import Path
import struct
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('full_app_navigation', ROOT/'tools/test_full_app_navigation.py')
nav = importlib.util.module_from_spec(spec)
spec.loader.exec_module(nav)


def macho(platform=7, cpu=0x0100000C, legacy=False):
    command = struct.pack('<IIIIII', 0x25 if legacy else 0x32, 24, platform, 0, 0, 0)
    return struct.pack('<IIIIIIII', 0xfeedfacf, cpu, 0, 1, 1, len(command), 0, 0) + command


def named_archive(*members):
    output = b'!<arch>\n'
    for name, body in members:
        assert len(name.encode()) <= 16
        header = ('%-16s%-12s%-6s%-6s%-8s%-10s`\n' % (name, 0, 0, 0, 100644, len(body))).encode()
        output += header + body + (b'\n' if len(body) % 2 else b'')
    return output


def archive(*members):
    return named_archive(*[('obj%d.o/' % i, body) for i, body in enumerate(members)])


class FullAppNavigationContracts(unittest.TestCase):
    def gate(self, data, archive_mode=False):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory)/'artifact'
            path.write_bytes(data)
            runner = nav.Runner.__new__(nav.Runner)
            runner.m = {}
            runner.persist = lambda: None
            runner.platform_gate(path, archive_mode)
            return runner.m

    def test_real_route_inventory_is_11_plus_4(self):
        result = nav.inventory()
        self.assertEqual(len(result['advanced_enum'])+len(result['advanced_direct']),11)
        self.assertEqual(len(result['custom']),4)

    def test_arm64_simulator_platform_is_accepted(self):
        self.assertIn('platform_gates',self.gate(macho()))

    def test_same_arch_device_slice_is_rejected(self):
        with self.assertRaisesRegex(nav.Blocked,'IOSSIMULATOR'):
            self.gate(macho(platform=2))

    def test_legacy_iphoneos_metadata_is_not_mislabelled_simulator(self):
        with self.assertRaisesRegex(nav.Blocked,'legacy'):
            self.gate(macho(legacy=True))

    def test_wrong_cpu_is_rejected(self):
        with self.assertRaisesRegex(nav.Blocked,'arm64'):
            self.gate(macho(cpu=0x01000007))

    def test_mixed_device_archive_is_rejected(self):
        with self.assertRaises(nav.Blocked):
            self.gate(archive(macho(),macho(platform=2)),True)

    def test_simulator_archive_passes_only_platform_contract(self):
        self.assertIn('platform_gates',self.gate(archive(macho(),macho()),True))

    def test_fat_device_object_cannot_hide_after_simulator_object(self):
        device = macho(platform=2)
        fat = struct.pack('>II',0xcafebabe,1) + struct.pack('>IIIII',0x0100000c,0,28,len(device),0) + device
        with self.assertRaisesRegex(nav.Blocked,'Unsupported archive object'):
            self.gate(archive(macho(),fat),True)

    def test_unknown_object_cannot_be_silently_ignored(self):
        with self.assertRaisesRegex(nav.Blocked,'Unsupported archive object'):
            self.gate(archive(macho(),b'not-macho'),True)

    def test_bitcode_is_blocked_not_assumed_simulator(self):
        with self.assertRaisesRegex(nav.Blocked,'Unsupported archive object'):
            self.gate(archive(macho(),b'BC\xc0\xde' + b'opaque-bitcode'),True)

    def test_truncated_archive_header_is_rejected(self):
        with self.assertRaisesRegex(nav.Blocked,'Truncated archive member header'):
            self.gate(archive(macho())+b'incomplete',True)

    def test_truncated_archive_body_is_rejected(self):
        with self.assertRaisesRegex(nav.Blocked,'Truncated archive member body'):
            self.gate(archive(macho())[:-2],True)

    def test_missing_archive_padding_is_rejected(self):
        with self.assertRaisesRegex(nav.Blocked,'padding'):
            self.gate(archive(macho()+b'\x00')[:-1],True)

    def test_negative_archive_size_is_rejected(self):
        data = bytearray(archive(macho()))
        data[8+48:8+58] = b'-1        '
        with self.assertRaisesRegex(nav.Blocked,'Invalid archive member size'):
            self.gate(bytes(data),True)

    def test_bsd_filename_length_cannot_escape_member(self):
        with self.assertRaisesRegex(nav.Blocked,'Truncated BSD archive filename'):
            self.gate(named_archive(('#1/999',macho())),True)

    def test_named_metadata_can_be_skipped_but_not_counted_as_object(self):
        data = named_archive(('/',b'index'),('//',b'long names'),('/SYM64/',b'wide index'),('obj.o/',macho()))
        result = self.gate(data,True)
        self.assertEqual(len(next(iter(result['platform_gates'].values()))),1)
        with self.assertRaisesRegex(nav.Blocked,'No Mach-O objects'):
            self.gate(named_archive(('/',b'index')),True)

    def test_bsd_extended_object_name_is_supported(self):
        name = b'very-long-simulator-object.o'
        result = self.gate(named_archive(('#1/'+str(len(name)),name+macho())),True)
        record = next(iter(result['platform_gates'].values()))[0]
        self.assertEqual(record['member'],name.decode())

    def test_bsd_extended_darwin_symbol_index_is_supported(self):
        name = b'__.SYMDEF_64 SORTED'
        data = named_archive(('#1/'+str(len(name)),name+b'index'),('sim.o/',macho()))
        self.assertIn('platform_gates',self.gate(data,True))

    def test_fake_symbol_index_prefix_does_not_bypass_gate(self):
        with self.assertRaisesRegex(nav.Blocked,'Unsupported archive object'):
            self.gate(named_archive(('__.SYMDEF.o',b'not-macho'),('sim.o/',macho())),True)

    def test_truncated_macho_header_and_command_table_are_rejected(self):
        for data in [macho()[:12],macho()[:-1]]:
            with self.subTest(size=len(data)),self.assertRaises(nav.Blocked):
                self.gate(data)

    def test_short_build_version_command_is_rejected(self):
        data = struct.pack('<IIIIIIII',0xfeedfacf,0x0100000c,0,1,1,8,0,0) + struct.pack('<II',0x32,8)
        with self.assertRaisesRegex(nav.Blocked,'Truncated LC_BUILD_VERSION'):
            self.gate(data)

    def test_build_version_tool_count_cannot_escape_command(self):
        data = bytearray(macho())
        struct.pack_into('<I',data,32+20,1)
        with self.assertRaisesRegex(nav.Blocked,'tool table'):
            self.gate(bytes(data))

    def test_disposable_app_disables_debug_stub_without_relaxing_core_link_gate(self):
        generator = (ROOT/'tools/full_app_navigation_project.rb').read_text()
        app_config = generator.split('app.build_configurations.each do |c|', 1)[1].split('\nui = ', 1)[0]
        # CI e7243e4 built successfully, but otool on the Xcode Debug stub saw
        # only ConcordiOS.debug.dylib. Put app code back in the executable in
        # the disposable project, rather than allowing an unlinked/fake Core.
        self.assertIn("b['ENABLE_DEBUG_DYLIB'] = 'NO'", app_config)
        runner = (ROOT/'tools/test_full_app_navigation.py').read_text()
        self.assertIn("deps = self.run(['xcrun','otool','-L',app/'ConcordiOS'])", runner)
        self.assertIn('require_direct_core_link(deps)', runner)

    def test_exact_direct_core_dependency_passes_link_gate(self):
        nav.require_direct_core_link('ConcordiOS:\n\t@rpath/ConcordCore.framework/ConcordCore (compatibility version 0.0.0, current version 0.0.0)\n')

    def test_debug_stub_graph_does_not_satisfy_direct_link_gate(self):
        # The real failed job's main-executable graph: a Debug dylib edge is
        # not accepted in place of the required direct Core edge.
        deps = ('ConcordiOS:\n'
                '\t@rpath/ConcordiOS.debug.dylib (compatibility version 0.0.0, current version 0.0.0)\n'
                '\t/usr/lib/libSystem.B.dylib (compatibility version 1.0.0, current version 1356.0.0)\n')
        with self.assertRaisesRegex(nav.Blocked, 'Real app not linked to Core framework'):
            nav.require_direct_core_link(deps)

    def test_missing_wrong_or_embedded_only_core_cannot_pass_link_gate(self):
        for path in ['', '@rpath/OtherCore.framework/OtherCore',
                     '@rpath/ConcordCore.framework/ConcordCore.backup',
                     '/tmp/ConcordCore.framework/ConcordCore']:
            with self.subTest(path=path), self.assertRaises(nav.Blocked):
                nav.require_direct_core_link('ConcordiOS:\n\t'+path+' (compatibility version 0.0.0, current version 0.0.0)\n')

    def test_core_name_in_otool_header_is_not_a_dependency(self):
        with self.assertRaises(nav.Blocked):
            nav.require_direct_core_link('@rpath/ConcordCore.framework/ConcordCore:\n\t/usr/lib/libSystem.B.dylib (compatibility version 1.0.0, current version 1356.0.0)\n')

    def test_ui_uses_real_app_no_fixture_entry_point(self):
        source = (ROOT/'tools/fixture/FullAppNavigationUITests.swift').read_text()
        self.assertIn('XCUIApplication(bundleIdentifier: "com.lumen.ios")',source)
        self.assertNotIn('@main',source)
        self.assertNotIn('NavigationStack(',source)
        self.assertNotIn('MockConcordTransport(',source)
        self.assertNotIn('tap("保存")',source)
        self.assertNotIn('tap("导入")',source)
        self.assertIn('XCUIScreen.main.screenshot()',source)
        self.assertIn('VISUAL_REVIEW_REQUIRED',source)


def simulator_app(entitlements, platform=7, copies=1, segment=b'__TEXT', owner=b'__TEXT', padding=b''):
    """Synthetic parser unit-test bytes only; never runtime/Core/UI evidence."""
    payload = nav.plistlib.dumps(entitlements) + padding
    segment_size = 72 + copies * 80
    command_size = 24 + segment_size
    offset = 32 + command_size
    header = struct.pack('<IIIIIIII', 0xfeedfacf, 0x0100000c, 0, 2, 2, command_size, 0, 0)
    version = struct.pack('<IIIIII', 0x32, 24, platform, 0, 0, 0)
    seg = struct.pack('<II16sQQQQiiII', 0x19, segment_size, segment, 0,
                      offset + len(payload), 0, offset + len(payload), 7, 5, copies, 0)
    section = struct.pack('<16s16sQQIIIIIIII', b'__entitlements', owner,
                          offset, len(payload), offset, 0, 0, 0, 0, 0, 0, 0)
    return header + version + seg + section * copies + payload


class SimulatorEntitlementContracts(unittest.TestCase):
    def expected(self):
        return nav.plistlib.loads((ROOT/'ConcordiOS/ConcordiOS.entitlements').read_bytes())

    def test_actual_section_preserves_all_production_entitlements(self):
        expected = self.expected()
        actual = dict(expected, **{'application-identifier': 'FAKETEAMID.' + nav.BUNDLE})
        result = nav.simulator_entitlement_gate(simulator_app(actual), expected)
        self.assertEqual(result['entitlements'], actual)
        self.assertEqual(result['carrier'], '__TEXT,__entitlements')
        self.assertEqual(result['production_keys_validated'], sorted(expected))

    def test_empty_section_and_group_only_section_cannot_replace_production_rights(self):
        for actual in [{}, {'com.apple.security.application-groups': [nav.GROUP]}]:
            with self.subTest(actual=actual), self.assertRaisesRegex(nav.Blocked, 'missing or changed'):
                nav.simulator_entitlement_gate(simulator_app(actual), self.expected())

    def test_group_in_comment_wrong_type_prefix_or_other_key_is_not_authority(self):
        for wrong in [[nav.GROUP + '.other'], nav.GROUP, [], [nav.GROUP, 'group.extra']]:
            actual = self.expected()
            actual['com.apple.security.application-groups'] = wrong
            actual['comment'] = nav.GROUP
            with self.subTest(wrong=wrong), self.assertRaises(nav.Blocked):
                nav.simulator_entitlement_gate(simulator_app(actual), self.expected())

    def test_entitlement_bool_cannot_be_replaced_by_integer(self):
        actual = self.expected()
        actual['com.apple.developer.networking.wifi-info'] = 1
        with self.assertRaises(nav.Blocked):
            nav.simulator_entitlement_gate(simulator_app(actual), self.expected())

    def test_missing_or_duplicate_actual_section_is_rejected(self):
        for count in [0, 2]:
            with self.subTest(count=count), self.assertRaisesRegex(nav.Blocked, 'exactly one'):
                nav.simulator_entitlement_gate(simulator_app(self.expected(), copies=count), self.expected())

    def test_device_platform_or_device_legacy_metadata_is_rejected(self):
        data = bytearray(simulator_app(self.expected()))
        struct.pack_into('<I', data, 32, 0x25)
        for value in [simulator_app(self.expected(), platform=2), bytes(data)]:
            with self.assertRaises(nav.Blocked):
                nav.simulator_entitlement_gate(value, self.expected())

    def test_device_cpu_or_nonexecutable_cannot_supply_simulator_rights(self):
        for offset, value in [(4, 0x01000007), (12, 6)]:
            data = bytearray(simulator_app(self.expected()))
            struct.pack_into('<I', data, offset, value)
            with self.subTest(offset=offset), self.assertRaises(nav.Blocked):
                nav.simulator_entitlement_gate(bytes(data), self.expected())

    def test_wrong_segment_and_mismatched_section_owner_are_rejected(self):
        for segment, owner in [(b'__DATA', b'__DATA'), (b'__TEXT', b'__DATA')]:
            with self.subTest(segment=segment), self.assertRaisesRegex(nav.Blocked, 'wrong segment'):
                nav.simulator_entitlement_gate(simulator_app(self.expected(), segment=segment, owner=owner), self.expected())

    def test_truncation_command_table_and_segment_bounds_fail_closed(self):
        original = simulator_app(self.expected())
        for data in [original[:16], original[:100], original[:-1]]:
            with self.subTest(length=len(data)), self.assertRaises(nav.Blocked):
                nav.simulator_entitlement_gate(data, self.expected())
        # Section count, offset, size, file-backed type, build-version tools.
        for offset, value in [(56 + 64, 100), (128 + 48, 1),
                              (128 + 40, 0xffffffff), (128 + 64, 1), (32 + 20, 1)]:
            data = bytearray(original)
            struct.pack_into('<I', data, offset, value)
            with self.subTest(offset=offset), self.assertRaises(nav.Blocked):
                nav.simulator_entitlement_gate(bytes(data), self.expected())

    def test_malformed_or_nondictionary_plist_cannot_pass(self):
        original = simulator_app(self.expected())
        data = original[:208] + b'X' * (len(original) - 208)
        for value in [data, simulator_app([nav.GROUP])]:
            with self.assertRaises(nav.Blocked):
                nav.simulator_entitlement_gate(value, self.expected())

    def test_null_padded_xml_section_is_supported(self):
        result = nav.simulator_entitlement_gate(simulator_app(self.expected(), padding=b'\x00' * 4), self.expected())
        self.assertEqual(result['entitlements'], self.expected())

    def test_source_group_missing_is_not_a_license_to_skip_actual_group(self):
        with self.assertRaisesRegex(nav.Blocked, 'Production AppGroup'):
            nav.simulator_entitlement_gate(simulator_app(self.expected()), {})

    def test_build_reads_actual_executable_and_runtime_container_gate_remains(self):
        source = (ROOT/'tools/test_full_app_navigation.py').read_text()
        self.assertIn("simulator_entitlement_gate((app/'ConcordiOS').read_bytes(), expected_entitlements)", source)
        self.assertIn("require(entitlements == build.get('simulator_entitlements')", source)
        self.assertIn("self.run(['xcrun','codesign','-d','--entitlements',':-',app]", source)
        self.assertIn("require(data.is_dir() and group.is_dir(), 'AppGroup/data container unavailable')", source)
        self.assertIn("require((group/'config.yaml').is_file(), 'AppGroup shared minimal config not created')", source)
        self.assertIn('Real Core successful boot report absent after 300s; no sample fallback', source)


class FullAppNativeBackQueryContracts(unittest.TestCase):
    """Source contracts only; actual native-bar uniqueness still needs XCTest."""
    def back_source(self):
        source = (ROOT/'tools/fixture/FullAppNavigationUITests.swift').read_text()
        return source.split('    private func back() {', 1)[1].split('    private func hub()', 1)[0]

    def test_native_back_is_scoped_before_body_geometry(self):
        source = self.back_source()
        self.assertIn('app.navigationBars.allElementsBoundByIndex.filter', source)
        self.assertIn('$0.exists && $0.isHittable && !$0.frame.isEmpty', source)
        self.assertIn('nativeBars[0].buttons.matching(NSPredicate(', source)
        self.assertIn('"identifier == %@ OR label == %@", "arrow.left", "返回"', source)
        self.assertLess(source.index('nativeBars[0].buttons'), source.index('app.buttons.allElementsBoundByIndex'))
        self.assertNotIn('"连接"', source[source.index('let nativeBars'):])

    def test_native_ambiguity_fails_closed_before_any_tap(self):
        source = self.back_source()
        branch = source.split('if !nativeBars.isEmpty {', 1)[1].split('if let labelled', 1)[0]
        for token in ['XCTAssertEqual(nativeBars.count, 1,', 'guard nativeBars.count == 1 else { return }',
                      'XCTAssertEqual(candidates.count, 1,', 'guard candidates.count == 1 else { return }']:
            self.assertIn(token, branch)
        self.assertLess(branch.index('guard nativeBars.count == 1'), branch.index('nativeBars[0].buttons'))
        self.assertLess(branch.index('guard candidates.count == 1'), branch.index('candidates[0].tap()'))
        self.assertIn('candidates[0].tap()\n            return', branch)
        self.assertNotIn('.firstMatch', branch)
        self.assertNotIn('coordinate(', branch)

    def test_page_owned_fallback_keeps_original_unique_target_requirement(self):
        source = self.back_source().split('if let labelled', 1)[1]
        self.assertIn('button("返回")', source)
        self.assertIn('$0.exists && $0.isHittable && $0.frame.minX < 40 && $0.frame.midY < 150', source)
        self.assertIn('$0.frame.width >= 40 && $0.frame.height >= 40', source)
        self.assertIn('XCTAssertEqual(candidates.count, 1, "Ambiguous real back target; inspect AX attachment")', source)


if __name__ == '__main__':
    unittest.main(verbosity=2)
