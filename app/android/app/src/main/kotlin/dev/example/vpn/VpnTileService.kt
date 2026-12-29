package dev.example.vpn

import android.net.VpnService
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import android.widget.Toast

/**
 * Quick Settings toggle: starts or stops the VPN in place, without opening
 * the app. The first connection still needs the system VPN consent dialog,
 * which can only be shown by the app, so the tile asks to connect once there.
 * Long-pressing the tile opens MainActivity: the system launches the
 * activity that handles {@code android.service.quicksettings.action.QS_TILE_PREFERENCES}.
 */
class VpnTileService : TileService() {
    override fun onStartListening() {
        super.onStartListening()
        updateTile()
    }

    override fun onClick() {
        super.onClick()
        if (VlessVpnService.isActive) {
            VlessVpnService.stop(this)
            setTileState(false)
            return
        }

        val prefs = getSharedPreferences(VlessVpnService.PREFS, MODE_PRIVATE)
        val config = prefs.getString(VlessVpnService.EXTRA_CONFIG, null)
        if (config.isNullOrBlank()) {
            Toast.makeText(
                this,
                "Сначала подключитесь в приложении Vision client",
                Toast.LENGTH_SHORT,
            ).show()
            updateTile()
            return
        }
        if (VpnService.prepare(this) != null) {
            Toast.makeText(
                this,
                "Разрешите VPN в приложении Vision client",
                Toast.LENGTH_SHORT,
            ).show()
            updateTile()
            return
        }

        VlessVpnService.start(
            this,
            config,
            prefs.getString(VlessVpnService.EXTRA_NAME, null) ?: "VLESS",
            prefs.getInt(VlessVpnService.EXTRA_PING, -1),
            prefs.getInt(VlessVpnService.EXTRA_MTU, 1500),
            prefs.getString(VlessVpnService.EXTRA_HOST, null) ?: "",
            prefs.getInt(VlessVpnService.EXTRA_PORT, 443),
            fromTile = true,
        )
        setTileState(true)
    }

    private fun setTileState(active: Boolean) {
        val tile = qsTile ?: return
        tile.state = if (active) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        if (Build.VERSION.SDK_INT >= 29) {
            tile.label = "Vision client"
            tile.subtitle = if (active) "Подключено" else "Отключено"
        }
        tile.updateTile()
    }

    private fun updateTile() = setTileState(VlessVpnService.isActive)
}
