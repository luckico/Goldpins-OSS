// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef FLUTTER_PLUGIN_GOLDPINS_PLATFORM_PLUGIN_H_
#define FLUTTER_PLUGIN_GOLDPINS_PLATFORM_PLUGIN_H_

#include <flutter/plugin_registrar_windows.h>

#include <functional>
#include <memory>
#include <optional>
#include <string>

#include "messages.g.h"

namespace goldpins_platform {

// Link channel on Windows. Not implemented yet (SP-03); all calls report "unsupported".
class GoldpinsPlatformPlugin : public flutter::Plugin, public LinkHostApi {
 public:
  static void RegisterWithRegistrar(flutter::PluginRegistrarWindows *registrar);

  GoldpinsPlatformPlugin() = default;
  virtual ~GoldpinsPlatformPlugin() = default;
  GoldpinsPlatformPlugin(const GoldpinsPlatformPlugin&) = delete;
  GoldpinsPlatformPlugin& operator=(const GoldpinsPlatformPlugin&) = delete;

  void PickFolder(const std::string& key, const std::string* initial_path,
                  std::function<void(ErrorOr<std::optional<std::string>> reply)> result) override;
  ErrorOr<std::optional<std::string>> RestoreFolder(const std::string& key) override;
  std::optional<FlutterError> ForgetFolder(const std::string& key) override;
  ErrorOr<bool> IsAppRunning(const std::string& app_id) override;
  ErrorOr<bool> LaunchApp(const std::string& app_id) override;
  ErrorOr<bool> OpenUrl(const std::string& url) override;
  void PickDocument(std::function<void(ErrorOr<std::optional<PickedDocument>> reply)> result) override;
  void ReadDocument(const std::string& id,
                    std::function<void(ErrorOr<std::vector<uint8_t>> reply)> result) override;
  void WriteDocument(const std::string& id, const std::vector<uint8_t>& bytes,
                     std::function<void(std::optional<FlutterError> reply)> result) override;
};

}  // namespace goldpins_platform

#endif  // FLUTTER_PLUGIN_GOLDPINS_PLATFORM_PLUGIN_H_
