#include "include/goldpins_platform/goldpins_platform_plugin_c_api.h"

#include <flutter/plugin_registrar_windows.h>

#include "goldpins_platform_plugin.h"

void GoldpinsPlatformPluginCApiRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  goldpins_platform::GoldpinsPlatformPlugin::RegisterWithRegistrar(
      flutter::PluginRegistrarManager::GetInstance()
          ->GetRegistrar<flutter::PluginRegistrarWindows>(registrar));
}
