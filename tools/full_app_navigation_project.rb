#!/usr/bin/env ruby
# Only edits the disposable project copy supplied by the Python runner.
require 'xcodeproj'
require 'json'
root = File.expand_path(ARGV.fetch(0))
abort 'Not a FullAppNavigation disposable copy' unless File.file?(File.join(root, '.full-app-navigation-copy'))
# xcodeproj/atomos must rename on the same volume (also supports Minis mounts).
ENV['TMPDIR'] = root
path = File.join(root, 'ConcordiOS.xcodeproj')
p = Xcodeproj::Project.open(path)
app = p.targets.find { |t| t.name == 'ConcordiOS' }
abort 'Production app target missing' unless app
# Simulator smoke is VPN-off: no NE target is compiled or embedded. App sources
# and resource phases, application entry point and business dependencies stay.
app.dependencies.to_a.each(&:remove_from_project)
app.copy_files_build_phases.each do |phase|
  phase.files.to_a.each do |f|
    f.remove_from_project if f.file_ref && f.file_ref.path.to_s.end_with?('.appex')
  end
end
p.targets.reject { |t| t == app }.each(&:remove_from_project)
app.build_configurations.each do |c|
  b = c.build_settings
  b['SDKROOT'] = 'iphonesimulator'
  b['SUPPORTED_PLATFORMS'] = 'iphonesimulator'
  b['ARCHS'] = 'arm64'
  b['ONLY_ACTIVE_ARCH'] = 'YES'
  # Xcode 16+ Debug otherwise puts the app code (and Core dependency) in a
  # .debug.dylib behind a stub executable. Keep the strict post-build check of
  # the real app's direct Core dependency; disable that layout in this copy only.
  b['ENABLE_DEBUG_DYLIB'] = 'NO'
  b['FRAMEWORK_SEARCH_PATHS'] = ['$(inherited)', '$(SRCROOT)/build/Frameworks']
  b['LIBRARY_SEARCH_PATHS'] = ['$(inherited)', '$(SRCROOT)/rust/concord-ios-ffi/target/aarch64-apple-ios-sim/release']
  b['CODE_SIGN_STYLE'] = 'Manual'
  b['CODE_SIGN_IDENTITY'] = '-'
  b['DEVELOPMENT_TEAM'] = ''
  b['CODE_SIGNING_ALLOWED'] = 'YES'
end
ui = p.new_target(:ui_test_bundle, 'FullAppNavigationUITests', :ios, '17.0')
ui.add_dependency(app)
ref = p.main_group.new_file('FullAppNavigationUITests.swift')
ui.source_build_phase.add_file_reference(ref)
ui.build_configurations.each do |c|
  b = c.build_settings
  b['PRODUCT_BUNDLE_IDENTIFIER'] = 'com.lumen.ios.FullAppNavigationUITests'
  b['PRODUCT_NAME'] = '$(TARGET_NAME)'
  b['SWIFT_VERSION'] = '5.0'
  b['GENERATE_INFOPLIST_FILE'] = 'YES'
  b['TEST_TARGET_NAME'] = app.name
  b['ENABLE_TESTING_SEARCH_PATHS'] = 'YES'
  b['SDKROOT'] = 'iphonesimulator'
  b['SUPPORTED_PLATFORMS'] = 'iphonesimulator'
  b['ARCHS'] = 'arm64'
  b['TARGETED_DEVICE_FAMILY'] = '1'
  b['CODE_SIGN_STYLE'] = 'Manual'
  b['CODE_SIGN_IDENTITY'] = '-'
  b['CODE_SIGNING_ALLOWED'] = 'YES'
  b['DEVELOPMENT_TEAM'] = ''
  b['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/Frameworks', '@loader_path/Frameworks']
end
p.root_object.attributes['TargetAttributes'] ||= {}
p.root_object.attributes['TargetAttributes'][ui.uuid] = {'TestTargetID' => app.uuid}
p.save
scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(app)
scheme.add_build_target(ui)
scheme.add_test_target(ui)
scheme.test_action.build_configuration = 'Debug'
scheme.test_action.should_use_launch_scheme_args_env = true
scheme.set_launch_target(app)
scheme.save_as(path, 'FullAppNavigation', true)
puts JSON.pretty_generate({'app_target' => app.uuid, 'uitest_target' => ui.uuid,
 'app_source_files' => app.source_build_phase.files_references.map { |f| f.real_path.to_s }.sort,
 'scope' => 'Real production app, VPN-off; extension excluded only in disposable copy'})
