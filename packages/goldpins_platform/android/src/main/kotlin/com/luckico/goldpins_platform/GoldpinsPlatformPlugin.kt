// SPDX-License-Identifier: GPL-3.0-or-later
package com.luckico.goldpins_platform

import android.app.Activity
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.PluginRegistry
import java.io.FileOutputStream
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Android platform access. In-place documents use the storage access framework with persisted
 * read-write grants (technical design §6.7). The Kinkan folder link is not implemented yet (LINK-S6).
 * Saves sent with "Open with" arrive as view intents and open the same way (F-01).
 */
class GoldpinsPlatformPlugin : FlutterPlugin, ActivityAware, PluginRegistry.ActivityResultListener,
    PluginRegistry.NewIntentListener, LinkHostApi, IncomingFilesHostApi, ExportHostApi {
    private lateinit var context: Context
    private var activity: ActivityPluginBinding? = null
    private var pendingPick: CompletableDeferred<Uri?>? = null
    private var pendingExport: CompletableDeferred<Uri?>? = null
    private val incoming = mutableListOf<IncomingFile>()
    private var flutterApi: IncomingFilesFlutterApi? = null

    private val resolver: ContentResolver get() = context.contentResolver

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        LinkHostApi.setUp(binding.binaryMessenger, this)
        IncomingFilesHostApi.setUp(binding.binaryMessenger, this)
        ExportHostApi.setUp(binding.binaryMessenger, this)
        flutterApi = IncomingFilesFlutterApi(binding.binaryMessenger)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        LinkHostApi.setUp(binding.binaryMessenger, null)
        IncomingFilesHostApi.setUp(binding.binaryMessenger, null)
        ExportHostApi.setUp(binding.binaryMessenger, null)
        flutterApi = null
    }

    // ---- Activity ----

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding
        binding.addActivityResultListener(this)
        binding.addOnNewIntentListener(this)
        binding.activity.intent?.let { receive(it) }
    }

    override fun onNewIntent(intent: Intent): Boolean = receive(intent)

    override fun takeIncomingFiles(): List<IncomingFile> {
        val out = incoming.toList()
        incoming.clear()
        return out
    }

    private fun receive(intent: Intent): Boolean {
        val uri = when (intent.action) {
            Intent.ACTION_VIEW, Intent.ACTION_EDIT -> intent.data
            Intent.ACTION_SEND -> @Suppress("DEPRECATION") (intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri)
            else -> null
        } ?: return false
        // Handle each intent once, also across activity re-creation.
        intent.action = null
        try {
            resolver.takePersistableUriPermission(uri, RW)
        } catch (e: SecurityException) {
            // Grant lasts while the activity lives; saving may then need the file to be picked again.
        }
        incoming.add(IncomingFile(displayName(uri), null, uri.toString()))
        val api = flutterApi
        if (api != null) CoroutineScope(Dispatchers.Main).launch { runCatching { api.incomingFilesAvailable() } }
        return true
    }

    override fun onDetachedFromActivityForConfigChanges() = detach()
    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)
    override fun onDetachedFromActivity() = detach()

    private fun detach() {
        activity?.removeOnNewIntentListener(this)
        activity?.removeActivityResultListener(this)
        activity = null
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        val d = when (requestCode) {
            PICK_DOCUMENT -> pendingPick.also { pendingPick = null }
            CREATE_DOCUMENT -> pendingExport.also { pendingExport = null }
            else -> return false
        } ?: return true
        d.complete(if (resultCode == Activity.RESULT_OK) data?.data else null)
        return true
    }

    // ---- Folder link (LINK-S6, not implemented) ----

    override suspend fun pickFolder(key: String, initialPath: String?): String? = null
    override fun restoreFolder(key: String): String? = null
    override fun forgetFolder(key: String) {}
    override fun isAppRunning(appId: String): Boolean = false

    override fun launchApp(appId: String): Boolean {
        val intent = context.packageManager.getLaunchIntentForPackage(appId) ?: return false
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        context.startActivity(intent)
        return true
    }

    // Kinkan registers no link on Android yet (LINK-S6).
    override fun openUrl(url: String): Boolean = false

    // ---- In-place documents ----

    override suspend fun pickDocument(): PickedDocument? {
        val act = activity?.activity ?: return null
        pendingPick?.complete(null)
        val result = CompletableDeferred<Uri?>()
        pendingPick = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("*/*")
            .addFlags(RW or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
        act.startActivityForResult(intent, PICK_DOCUMENT)
        val uri = result.await() ?: return null
        try {
            resolver.takePersistableUriPermission(uri, RW)
        } catch (e: SecurityException) {
            // Provider does not offer write access; reading still works, writing will fail with a clear error.
        }
        return PickedDocument(uri.toString(), displayName(uri))
    }

    override suspend fun readDocument(id: String): ByteArray = withContext(Dispatchers.IO) {
        val uri = Uri.parse(id)
        resolver.openInputStream(uri)?.use { it.readBytes() }
            ?: throw FlutterError("read_failed", "no stream")
    }

    override suspend fun writeDocument(id: String, bytes: ByteArray) = withContext(Dispatchers.IO) {
        val uri = Uri.parse(id)
        // "wt" truncates; providers that refuse it get a plain write of the same length.
        val pfd = try {
            resolver.openFileDescriptor(uri, "wt")
        } catch (e: Exception) {
            resolver.openFileDescriptor(uri, "w")
        } ?: throw FlutterError("write_failed", "no descriptor")
        pfd.use {
            FileOutputStream(it.fileDescriptor).use { out ->
                out.channel.truncate(0)
                out.write(bytes)
                out.flush()
                out.fd.sync()
            }
        }
    }

    // ---- Export (save a new file) ----

    override suspend fun exportFile(name: String, bytes: ByteArray): Boolean {
        val act = activity?.activity ?: throw FlutterError("export_failed", "no activity")
        pendingExport?.complete(null)
        val result = CompletableDeferred<Uri?>()
        pendingExport = result
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("application/octet-stream")
            .putExtra(Intent.EXTRA_TITLE, name)
        act.startActivityForResult(intent, CREATE_DOCUMENT)
        val uri = result.await() ?: return false
        writeDocument(uri.toString(), bytes)
        return true
    }

    private fun displayName(uri: Uri): String {
        resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
            if (c.moveToFirst()) {
                val name = c.getString(0)
                if (!name.isNullOrEmpty()) return name
            }
        }
        return uri.lastPathSegment?.substringAfterLast('/') ?: "save"
    }

    private companion object {
        const val PICK_DOCUMENT = 0x5370
        const val CREATE_DOCUMENT = 0x5371
        const val RW = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
    }
}
