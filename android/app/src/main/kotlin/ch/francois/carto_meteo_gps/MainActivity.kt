package ch.francois.carto_meteo_gps

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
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
    }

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
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "spot/background")
            .setMethodCallHandler { call, result ->
                if (call.method == "keepAlive") {
                    keepAlive = call.arguments as? Boolean ?: false
                    result.success(null)
                } else {
                    result.notImplemented()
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
}
