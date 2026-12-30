package dev.yamabiko.yamabiko_trial

import android.app.Activity
import android.content.Intent
import android.net.VpnService
import android.os.Build
import android.os.Bundle
import org.json.JSONArray

/** Transparent entry point for the Quick Settings tile. Reads the last config
 *  saved by the Flutter app and starts/stops the real VPN service. */
class TileActionActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (YamabikoVpnService.isUp) {
            val stop = Intent(this, YamabikoVpnService::class.java)
                .setAction(YamabikoVpnService.ACTION_STOP)
                .putExtra(YamabikoVpnService.EXTRA_STOP, true)
            try {
                startService(stop)
                VpnTileService.refresh()
            } catch (_: Throwable) {
            }
            finish()
            return
        }

        val sp = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE)
        val config = sp.getString("flutter.tileToml", "") ?: ""
        val authorized = sp.getBoolean("flutter.tileAuthorized", false)
        if (config.isEmpty() || !authorized) {
            // No node/config yet, or the VPN permission was never granted:
            // open the real app so the user can do it in the normal UI.
            startActivity(
                Intent(this, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            )
            finish()
            return
        }

        val prepare = VpnService.prepare(this)
        if (prepare != null) {
            // The system consent dialog is the only way to get permission;
            // after it returns the user can tap the tile again.
            startActivity(prepare)
            finish()
            return
        }

        val mode = sp.getString("flutter.tilePerAppMode", "") ?: ""
        val apps = ArrayList<String>()
        try {
            val arr = JSONArray(sp.getString("flutter.tilePerAppJson", "[]") ?: "[]")
            for (i in 0 until arr.length()) apps.add(arr.optString(i))
        } catch (_: Throwable) {
        }
        val start = Intent(this, YamabikoVpnService::class.java)
            .putExtra(YamabikoVpnService.EXTRA_CONFIG, config)
            .putExtra(YamabikoVpnService.EXTRA_PERAPP_MODE, mode)
            .putStringArrayListExtra(YamabikoVpnService.EXTRA_PERAPP, apps)
        try {
            if (Build.VERSION.SDK_INT >= 26) startForegroundService(start) else startService(start)
            VpnTileService.refresh()
        } catch (_: Throwable) {
        }
        finish()
    }
}
