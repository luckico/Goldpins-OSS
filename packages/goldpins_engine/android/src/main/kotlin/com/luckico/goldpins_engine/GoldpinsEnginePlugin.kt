// SPDX-License-Identifier: GPL-3.0-or-later
package com.luckico.goldpins_engine

import io.flutter.embedding.engine.plugins.FlutterPlugin

/**
 * Loads the engine through the JVM before Dart runs, so the VM calls JNI_OnLoad and .NET's
 * platform crypto can reach Java. Dart then binds to the already-loaded library.
 */
class GoldpinsEnginePlugin : FlutterPlugin {
    companion object {
        private val loaded: Boolean = runCatching { System.loadLibrary("goldpins_engine") }.isSuccess
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        // Touch the companion so the library is loaded at registration time. When it is missing
        // (32-bit device), Dart reports the engine as unavailable.
        loaded
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {}
}
