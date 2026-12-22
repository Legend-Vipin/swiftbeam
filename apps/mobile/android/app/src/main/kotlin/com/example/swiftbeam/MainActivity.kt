package com.example.swiftbeam

import android.annotation.SuppressLint
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.wifi.WifiManager
import android.net.wifi.p2p.WifiP2pConfig
import android.net.wifi.p2p.WifiP2pDevice
import android.net.wifi.p2p.WifiP2pManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val methodChannelName = "com.swiftbeam/wifi_direct"
    private val eventChannelName = "com.swiftbeam/wifi_direct_events"

    private var multicastLock: WifiManager.MulticastLock? = null
    private var highPerfWifiLock: WifiManager.WifiLock? = null
    private var wifiManager: WifiManager? = null

    private var p2pManager: WifiP2pManager? = null
    private var p2pChannel: WifiP2pManager.Channel? = null
    private var p2pReceiver: BroadcastReceiver? = null
    private var hotspotReservation: WifiManager.LocalOnlyHotspotReservation? = null
    private var eventSink: EventChannel.EventSink? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        wifiManager = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        multicastLock = wifiManager?.createMulticastLock("swiftbeamMulticastLock")?.apply {
            setReferenceCounted(true)
            acquire()
        }

        // Acquire high-performance Wi-Fi lock for peak Wi-Fi 6/6E throughput
        val lockMode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            WifiManager.WIFI_MODE_FULL_LOW_LATENCY
        } else {
            @Suppress("DEPRECATION")
            WifiManager.WIFI_MODE_FULL_HIGH_PERF
        }
        highPerfWifiLock = wifiManager?.createWifiLock(lockMode, "swiftbeamHighPerfWifiLock")?.apply {
            setReferenceCounted(true)
        }

        initWifiP2p()
    }

    private fun initWifiP2p() {
        p2pManager = getSystemService(Context.WIFI_P2P_SERVICE) as? WifiP2pManager
        p2pChannel = p2pManager?.initialize(this, Looper.getMainLooper(), null)

        val intentFilter = IntentFilter().apply {
            addAction(WifiP2pManager.WIFI_P2P_STATE_CHANGED_ACTION)
            addAction(WifiP2pManager.WIFI_P2P_PEERS_CHANGED_ACTION)
            addAction(WifiP2pManager.WIFI_P2P_CONNECTION_CHANGED_ACTION)
            addAction(WifiP2pManager.WIFI_P2P_THIS_DEVICE_CHANGED_ACTION)
        }

        p2pReceiver = object : BroadcastReceiver() {
            @SuppressLint("MissingPermission")
            override fun onReceive(context: Context?, intent: Intent?) {
                when (intent?.action) {
                    WifiP2pManager.WIFI_P2P_PEERS_CHANGED_ACTION -> {
                        p2pManager?.requestPeers(p2pChannel) { peerList ->
                            val peers = peerList.deviceList.map { device ->
                                mapOf(
                                    "name" to (device.deviceName ?: "Unknown"),
                                    "address" to (device.deviceAddress ?: ""),
                                    "status" to device.status
                                )
                            }
                            emitEvent(mapOf("type" to "peersUpdated", "peers" to peers))
                        }
                    }
                    WifiP2pManager.WIFI_P2P_CONNECTION_CHANGED_ACTION -> {
                        p2pManager?.requestConnectionInfo(p2pChannel) { info ->
                            if (info != null && info.groupFormed) {
                                val goIp = info.groupOwnerAddress?.hostAddress ?: "192.168.49.1"
                                p2pManager?.requestGroupInfo(p2pChannel) { group ->
                                    emitEvent(
                                        mapOf(
                                            "type" to "connectionChanged",
                                            "groupFormed" to true,
                                            "isGroupOwner" to info.isGroupOwner,
                                            "groupOwnerIp" to goIp,
                                            "ssid" to (group?.networkName ?: ""),
                                            "passphrase" to (group?.passphrase ?: "")
                                        )
                                    )
                                }
                            } else {
                                emitEvent(
                                    mapOf(
                                        "type" to "connectionChanged",
                                        "groupFormed" to false
                                    )
                                )
                            }
                        }
                    }
                }
            }
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(p2pReceiver, intentFilter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(p2pReceiver, intentFilter)
        }
    }

    @SuppressLint("MissingPermission")
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, eventChannelName).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            }
        )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, methodChannelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "startWifiDirectHost" -> {
                    highPerfWifiLock?.let { if (!it.isHeld) it.acquire() }
                    val mgr = p2pManager
                    val ch = p2pChannel
                    if (mgr == null || ch == null) {
                        result.error("UNAVAILABLE", "Wi-Fi P2P not supported on this device", null)
                        return@setMethodCallHandler
                    }
                    mgr.createGroup(ch, object : WifiP2pManager.ActionListener {
                        override fun onSuccess() {
                            mgr.requestGroupInfo(ch) { group ->
                                result.success(
                                    mapOf(
                                        "active" to true,
                                        "mode" to "wifi_direct",
                                        "ssid" to (group?.networkName ?: ""),
                                        "passphrase" to (group?.passphrase ?: ""),
                                        "ip" to "192.168.49.1"
                                    )
                                )
                            }
                        }

                        override fun onFailure(reason: Int) {
                            result.error("P2P_GROUP_FAILED", "createGroup failed with code $reason", null)
                        }
                    })
                }

                "startLocalOnlyHotspot" -> {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                        result.error("UNSUPPORTED", "LocalOnlyHotspot requires Android 8.0+", null)
                        return@setMethodCallHandler
                    }
                    highPerfWifiLock?.let { if (!it.isHeld) it.acquire() }
                    hotspotReservation?.close()
                    hotspotReservation = null

                    try {
                        wifiManager?.startLocalOnlyHotspot(
                            object : WifiManager.LocalOnlyHotspotCallback() {
                                override fun onStarted(reservation: WifiManager.LocalOnlyHotspotReservation?) {
                                    hotspotReservation = reservation
                                    val ssid: String
                                    val passphrase: String
                                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                                        val softAp = reservation?.softApConfiguration
                                        ssid = softAp?.ssid ?: "SwiftBeam-Hotspot"
                                        passphrase = softAp?.passphrase ?: ""
                                    } else {
                                        @Suppress("DEPRECATION")
                                        val cfg = reservation?.wifiConfiguration
                                        @Suppress("DEPRECATION")
                                        ssid = cfg?.SSID ?: "SwiftBeam-Hotspot"
                                        @Suppress("DEPRECATION")
                                        passphrase = cfg?.preSharedKey ?: ""
                                    }
                                    val payload = mapOf(
                                        "active" to true,
                                        "mode" to "local_only_hotspot",
                                        "ssid" to ssid,
                                        "passphrase" to passphrase,
                                        "ip" to "192.168.43.1"
                                    )
                                    emitEvent(mapOf("type" to "hotspotStarted") + payload)
                                    result.success(payload)
                                }

                                override fun onStopped() {
                                    hotspotReservation = null
                                    emitEvent(mapOf("type" to "hotspotStopped"))
                                }

                                override fun onFailed(reason: Int) {
                                    result.error("HOTSPOT_FAILED", "LocalOnlyHotspot failed with code $reason", null)
                                }
                            },
                            Handler(Looper.getMainLooper())
                        )
                    } catch (e: Exception) {
                        result.error("HOTSPOT_EXCEPTION", e.message, null)
                    }
                }

                "discoverPeers" -> {
                    val mgr = p2pManager
                    val ch = p2pChannel
                    if (mgr == null || ch == null) {
                        result.error("UNAVAILABLE", "Wi-Fi P2P not supported", null)
                        return@setMethodCallHandler
                    }
                    mgr.discoverPeers(ch, object : WifiP2pManager.ActionListener {
                        override fun onSuccess() {
                            result.success(true)
                        }

                        override fun onFailure(reason: Int) {
                            result.error("DISCOVER_FAILED", "discoverPeers failed: $reason", null)
                        }
                    })
                }

                "connectToPeer" -> {
                    val address = call.argument<String>("address")
                    val mgr = p2pManager
                    val ch = p2pChannel
                    if (address.isNullOrEmpty() || mgr == null || ch == null) {
                        result.error("INVALID_ARGS", "Missing peer address or P2P unavailable", null)
                        return@setMethodCallHandler
                    }
                    val config = WifiP2pConfig().apply {
                        deviceAddress = address
                    }
                    mgr.connect(ch, config, object : WifiP2pManager.ActionListener {
                        override fun onSuccess() {
                            result.success(true)
                        }

                        override fun onFailure(reason: Int) {
                            result.error("CONNECT_FAILED", "P2P connect failed: $reason", null)
                        }
                    })
                }

                "stopWifiDirect" -> {
                    hotspotReservation?.close()
                    hotspotReservation = null
                    p2pManager?.removeGroup(p2pChannel, null)
                    p2pManager?.stopPeerDiscovery(p2pChannel, null)
                    highPerfWifiLock?.let { if (it.isHeld) it.release() }
                    result.success(true)
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun emitEvent(data: Map<String, Any?>) {
        Handler(Looper.getMainLooper()).post {
            eventSink?.success(data)
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        try {
            p2pReceiver?.let { unregisterReceiver(it) }
        } catch (_: Exception) {}
        hotspotReservation?.close()
        p2pManager?.removeGroup(p2pChannel, null)
        highPerfWifiLock?.let {
            if (it.isHeld) it.release()
        }
        multicastLock?.let {
            if (it.isHeld) it.release()
        }
    }
}
