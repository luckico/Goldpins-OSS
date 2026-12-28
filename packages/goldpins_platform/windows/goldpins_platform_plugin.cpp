// SPDX-License-Identifier: GPL-3.0-or-later
#include "goldpins_platform_plugin.h"

#include <windows.h>

#include <memory>

namespace goldpins_platform {

// static
void GoldpinsPlatformPlugin::RegisterWithRegistrar(flutter::PluginRegistrarWindows *registrar) {
  auto plugin = std::make_unique<GoldpinsPlatformPlugin>();
  LinkHostApi::SetUp(registrar->messenger(), plugin.get());
  registrar->AddPlugin(std::move(plugin));
}

void GoldpinsPlatformPlugin::PickFolder(
    const std::string&, const std::string*,
    std::function<void(ErrorOr<std::optional<std::string>> reply)> result) {
  result(std::optional<std::string>());
}

ErrorOr<std::optional<std::string>> GoldpinsPlatformPlugin::RestoreFolder(const std::string&) {
  return std::optional<std::string>();
}

std::optional<FlutterError> GoldpinsPlatformPlugin::ForgetFolder(const std::string&) {
  return std::nullopt;
}

ErrorOr<bool> GoldpinsPlatformPlugin::IsAppRunning(const std::string&) { return false; }

ErrorOr<bool> GoldpinsPlatformPlugin::LaunchApp(const std::string&) { return false; }

ErrorOr<bool> GoldpinsPlatformPlugin::OpenUrl(const std::string&) { return false; }

// Windows uses real file paths; the copy-free picker is not needed there.
void GoldpinsPlatformPlugin::PickDocument(
    std::function<void(ErrorOr<std::optional<PickedDocument>> reply)> result) {
  result(std::optional<PickedDocument>());
}

void GoldpinsPlatformPlugin::ReadDocument(
    const std::string&, std::function<void(ErrorOr<std::vector<uint8_t>> reply)> result) {
  result(FlutterError("unsupported"));
}

void GoldpinsPlatformPlugin::WriteDocument(
    const std::string&, const std::vector<uint8_t>&,
    std::function<void(std::optional<FlutterError> reply)> result) {
  result(FlutterError("unsupported"));
}

}  // namespace goldpins_platform
