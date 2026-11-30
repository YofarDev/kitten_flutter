#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html.
# Run `pod lib lint kitten_tts_flutter.podspec` to validate before publishing.
#
Pod::Spec.new do |s|
  s.name             = 'kitten_tts_flutter'
  s.version          = '0.0.1'
  s.summary          = 'A new Flutter plugin project.'
  s.description      = <<-DESC
A new Flutter plugin project.
                       DESC
  s.homepage         = 'http://example.com'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Your Company' => 'email@example.com' }

  s.source           = { :path => '.' }
  s.source_files = 'Classes/**/*'

  # espeak-ng 1.52.0 (GPLv3+), built by scripts/build_espeakng_macos.sh from
  # third_party/espeak-ng: universal arm64 + x86_64, install name
  # @rpath/libespeak-ng.dylib. CocoaPods embeds it in the app's Frameworks
  # folder, where the Dart FFI loader finds it through the app's rpath.
  s.vendored_libraries = 'Libraries/libespeak-ng.dylib'

  # If your plugin requires a privacy manifest, for example if it collects user
  # data, update the PrivacyInfo.xcprivacy file to describe your plugin's
  # privacy impact, and then uncomment this line. For more information,
  # see https://developer.apple.com/documentation/bundleresources/privacy_manifest_files
  # s.resource_bundles = {'kitten_tts_flutter_privacy' => ['Resources/PrivacyInfo.xcprivacy']}

  s.dependency 'FlutterMacOS'

  s.platform = :osx, '10.15'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.swift_version = '5.0'
end
