#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html.
# Run `pod lib lint kitten_flutter.podspec` to validate before publishing.
#
Pod::Spec.new do |s|
  s.name             = 'kitten_flutter'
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
  s.dependency 'Flutter'
  s.platform = :ios, '16.0'

  # espeak-ng 1.52.0 (GPLv3+), static XCFramework built by
  # scripts/build_espeakng_ios.sh (device arm64, simulator arm64 + x86_64).
  # The Dart FFI layer finds its symbols with DynamicLibrary.process();
  # Classes/KittenEspeakKeepAlive.c keeps them from being stripped.
  s.vendored_frameworks = 'Frameworks/espeak-ng.xcframework'

  # Flutter.framework does not contain a i386 slice.
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version = '5.0'

  # If your plugin requires a privacy manifest, for example if it uses any
  # required reason APIs, update the PrivacyInfo.xcprivacy file to describe your
  # plugin's privacy impact, and then uncomment this line. For more information,
  # see https://developer.apple.com/documentation/bundleresources/privacy_manifest_files
  # s.resource_bundles = {'kitten_flutter_privacy' => ['Resources/PrivacyInfo.xcprivacy']}
end
