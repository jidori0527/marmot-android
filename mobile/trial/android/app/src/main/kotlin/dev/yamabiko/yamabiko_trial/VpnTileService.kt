package dev.yamabiko.yamabiko_trial

import android.app.PendingIntent
import android.content.Intent
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import java.lang.ref.WeakReference

/** Quick Settings tile: opens the transparent action activity, which toggles
 *  the VPN without needing the Flutter UI. */
class VpnTileService : TileService() {
    override fun onStartListening() {
        super.onStartListening()
        visible = WeakReference(this)
        render()
    }

    override fun onStopListening() {
        if (visible?.get() === this) visible = null
        super.onStopListening()
    }

    private fun render() {
        val tile = qsTile ?: return
        tile.label = "Marmot"
        tile.state = if (YamabikoVpnService.isUp) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.updateTile()
    }

    override fun onClick() {
        super.onClick()
        if (isLocked) unlockAndRun { toggle() } else toggle()
    }

    @Suppress("DEPRECATION")
    private fun toggle() {
        val intent = Intent(this, TileActionActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (Build.VERSION.SDK_INT >= 34) {
            startActivityAndCollapse(
                PendingIntent.getActivity(
                    this,
                    0,
                    intent,
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                ),
            )
        } else {
            startActivityAndCollapse(intent)
        }
    }

    companion object {
        private var visible: WeakReference<VpnTileService>? = null

        fun refresh() {
            android.os.Handler(android.os.Looper.getMainLooper()).post { visible?.get()?.render() }
        }
    }
}
