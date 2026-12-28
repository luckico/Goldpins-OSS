#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html.
# Run `pod lib lint goldpins_platform.podspec` to validate before publishing.
#
Pod::Spec.new do |s|
  s.name             = 'goldpins_platform'
  s.version          = '1.0.0'
  s.summary          = 'Platform integration plugin for Goldpins.'
  s.description      = <<-DESC
Platform integration plugin for Goldpins (file bookmarks, incoming files, and system links).
                       DESC
  s.homepage         = 'https://github.com/luckico/Goldpins-OSS'
  s.license          = { :type => 'GPL-3.0-or-later', :file => '../LICENSE' }
  s.author           = { 'Luckico LLC' => 'https://github.com/luckico/Goldpins-OSS' }
  s.source           = { :path => '.' }
  s.source_files = 'goldpins_platform/Sources/goldpins_platform/**/*'
  s.dependency 'Flutter'
  s.platform = :ios, '15.0'

  # Flutter.framework does not contain a i386 slice.
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version = '5.0'

  # If your plugin requires a privacy manifest, for example if it uses any
  # required reason APIs, update the PrivacyInfo.xcprivacy file to describe your
  # plugin's privacy impact, and then uncomment this line. For more information,
  # see https://developer.apple.com/documentation/bundleresources/privacy_manifest_files
  # s.resource_bundles = {'goldpins_platform_privacy' => ['goldpins_platform/Sources/goldpins_platform/PrivacyInfo.xcprivacy']}
end
