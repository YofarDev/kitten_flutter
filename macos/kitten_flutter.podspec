#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html.
# Run `pod lib lint kitten_flutter.podspec` to validate before publishing.
#
Pod::Spec.new do |s|
  s.name             = 'kitten_flutter'
  s.version          = '0.3.0'
  s.summary          = 'On-device text-to-speech with KittenTTS 2 for Flutter.'
  s.description      = <<-DESC
On-device text-to-speech with KittenTTS 2 (pico, nano, mini; int8 or int4), up to 16 languages. Bundles GPL-3.0 espeak-ng.
                       DESC
  s.homepage         = 'https://github.com/YofarDev/kitten_flutter'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Yoann Faraus' => 'https://github.com/YofarDev/kitten_flutter' }

  s.source           = { :path => '.' }
  s.source_files = 'kitten_flutter/Sources/**/*.{h,m,mm,c,cc,swift}'

  # espeak-ng 1.52.0 (GPLv3+), built by scripts/build_espeakng_macos.sh from
  # third_party/espeak-ng: universal arm64 + x86_64, install name
  # @rpath/libespeak-ng.dylib and embedded in the app's Frameworks folder, where
  # the Dart FFI loader finds it through the app's rpath.
  # CocoaPods cannot vendor an XCFramework that holds a dylib, so it ships the
  # bare dylib; SwiftPM uses Libraries/libespeak-ng.xcframework, wrapped from it
  # by scripts/build_espeakng_macos.sh.
  s.vendored_libraries = 'Libraries/libespeak-ng.dylib'

  # If your plugin requires a privacy manifest, for example if it collects user
  # data, update the PrivacyInfo.xcprivacy file to describe your plugin's
  # privacy impact, and then uncomment this line. For more information,
  # see https://developer.apple.com/documentation/bundleresources/privacy_manifest_files
  # s.resource_bundles = {'kitten_flutter_privacy' => ['Resources/PrivacyInfo.xcprivacy']}

  s.dependency 'FlutterMacOS'

  s.platform = :osx, '14.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.swift_version = '5.0'
end
