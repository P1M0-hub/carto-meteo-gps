package ch.francois.carto_meteo_gps

import android.app.Activity
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.Settings
import android.view.WindowManager
import java.io.File
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val ENGINE_ID = "spot"

        /// Vrai pendant un enregistrement de trace (dit par Spot, côté Dart).
        @Volatile
        private var keepAlive = false

        private const val PICK_BACKUP_DIR = 4242

        /// Dossier des copies de sauvegarde, dans Téléchargements.
        private const val BACKUP_SUBDIR = "Spot"
    }

    /// Spot V3 test (identifiant en « .v3 ») a son propre dossier.
    private val backupSubdir: String
        get() = if (packageName.endsWith(".v3")) "Spot V3 test" else BACKUP_SUBDIR

    /// Réponse en attente du choix du dossier « Restaurer mes traces ».
    private var pendingRestore: MethodChannel.Result? = null

    /// Le moteur Flutter (tout Spot : carte, trace, chrono) est gardé à part de
    /// l'écran. Quand on ferme Spot (balayage dans les applis récentes, retour),
    /// Android détruit l'écran ; pendant un enregistrement, le moteur continue
    /// de tourner avec le service GPS au premier plan, et la trace aussi.
    override fun provideFlutterEngine(context: Context): FlutterEngine {
        val cache = FlutterEngineCache.getInstance()
        cache.get(ENGINE_ID)?.let { return it }
        val engine = FlutterEngine(context.applicationContext)
        engine.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint.createDefault()
        )
        cache.put(ENGINE_ID, engine)
        return engine
    }

    /// Hors enregistrement, Spot se ferme vraiment comme avant.
    override fun shouldDestroyEngineWithHost(): Boolean = !keepAlive

    override fun onDestroy() {
        val destroyEngine = shouldDestroyEngineWithHost()
        super.onDestroy()
        // Moteur détruit avec l'écran : ne plus le proposer au prochain lancement.
        if (destroyEngine) FlutterEngineCache.getInstance().remove(ENGINE_ID)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Sauvegarde automatique des traces dans Téléchargements/Spot, et
        // restauration après une réinstallation (choix du dossier imposé par
        // Android : l'appli réinstallée ne voit plus ses anciens fichiers).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "spot/backup")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "save" -> {
                        val name = call.argument<String>("name")
                        val text = call.argument<String>("text")
                        if (name == null || text == null) {
                            result.success(false)
                        } else {
                            Thread {
                                val ok = try {
                                    saveBackup(name, text)
                                } catch (e: Exception) {
                                    false
                                }
                                Handler(Looper.getMainLooper()).post { result.success(ok) }
                            }.start()
                        }
                    }
                    "restore" -> {
                        pendingRestore?.success(null)
                        pendingRestore = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            intent.putExtra(
                                DocumentsContract.EXTRA_INITIAL_URI,
                                Uri.parse(
                                    "content://com.android.externalstorage.documents/document/primary%3ADownload%2F${Uri.encode(backupSubdir)}"
                                ),
                            )
                        }
                        try {
                            startActivityForResult(intent, PICK_BACKUP_DIR)
                        } catch (e: Exception) {
                            pendingRestore = null
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "spot/background")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "keepAlive" -> {
                        keepAlive = call.arguments as? Boolean ?: false
                        result.success(null)
                    }
                    // Écran allumé pendant les vidéos du tuto.
                    "keepScreenOn" -> {
                        val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                        if (call.arguments == true) window.addFlags(flag)
                        else window.clearFlags(flag)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        // Autorisation « Installer des applis inconnues » pour Spot, utilisée
        // par les mises à jour : savoir si elle est accordée, ouvrir le réglage.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "spot/install")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "canInstall" -> result.success(
                        Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
                            packageManager.canRequestPackageInstalls()
                    )
                    "openInstallSettings" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startActivity(
                                Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName"),
                                )
                            )
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /// Écrit (ou remplace) un fichier dans Téléchargements/Spot.
    private fun saveBackup(name: String, text: String): Boolean {
        val bytes = text.toByteArray(Charsets.UTF_8)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            @Suppress("DEPRECATION")
            val dir = File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                backupSubdir,
            )
            if (!dir.exists() && !dir.mkdirs()) return false
            File(dir, name).writeBytes(bytes)
            return true
        }
        val resolver = contentResolver
        val collection = MediaStore.Downloads.EXTERNAL_CONTENT_URI
        val relPath = Environment.DIRECTORY_DOWNLOADS + "/" + backupSubdir + "/"
        var uri: Uri? = null
        resolver.query(
            collection,
            arrayOf(MediaStore.MediaColumns._ID),
            MediaStore.MediaColumns.DISPLAY_NAME + "=? AND " +
                MediaStore.MediaColumns.RELATIVE_PATH + "=?",
            arrayOf(name, relPath),
            null,
        )?.use { c ->
            if (c.moveToFirst()) {
                uri = android.content.ContentUris.withAppendedId(collection, c.getLong(0))
            }
        }
        if (uri == null) {
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                put(
                    MediaStore.MediaColumns.MIME_TYPE,
                    if (name.endsWith(".json")) "application/json" else "application/gpx+xml",
                )
                put(MediaStore.MediaColumns.RELATIVE_PATH, relPath)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            uri = resolver.insert(collection, values) ?: return false
            resolver.openOutputStream(uri!!, "w")?.use { it.write(bytes) } ?: return false
            val done = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
            resolver.update(uri!!, done, null, null)
        } else {
            resolver.openOutputStream(uri!!, "wt")?.use { it.write(bytes) } ?: return false
        }
        return true
    }

    /// Lit les fichiers .gpx et .json du dossier choisi par l'utilisateur.
    private fun readBackupDir(tree: Uri): List<Map<String, String>> {
        val out = mutableListOf<Map<String, String>>()
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(
            tree,
            DocumentsContract.getTreeDocumentId(tree),
        )
        contentResolver.query(
            children,
            arrayOf(
                DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            ),
            null,
            null,
            null,
        )?.use { c ->
            while (c.moveToNext()) {
                val id = c.getString(0)
                val name = c.getString(1) ?: continue
                val lower = name.lowercase()
                if (!lower.endsWith(".gpx") && !lower.endsWith(".json")) continue
                val doc = DocumentsContract.buildDocumentUriUsingTree(tree, id)
                val text = contentResolver.openInputStream(doc)?.use {
                    it.readBytes().toString(Charsets.UTF_8)
                } ?: continue
                out.add(mapOf("name" to name, "text" to text))
            }
        }
        return out
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != PICK_BACKUP_DIR) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = pendingRestore ?: return
        pendingRestore = null
        val tree = data?.data
        if (resultCode != Activity.RESULT_OK || tree == null) {
            result.success(null)
            return
        }
        Thread {
            val files = try {
                readBackupDir(tree)
            } catch (e: Exception) {
                null
            }
            Handler(Looper.getMainLooper()).post { result.success(files) }
        }.start()
    }
}
