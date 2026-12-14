package com.sathchalo.app

import android.location.Address
import android.location.Geocoder
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val channelName = "com.sathchalo/geocoder"
    private val executor = Executors.newSingleThreadExecutor()
    private val plusCodeRegex = Regex("\\b[23456789CFGHJMPQRVWX]{4,8}\\+[23456789CFGHJMPQRVWX]{2,4}\\b", RegexOption.IGNORE_CASE)
    private val pinCodeRegex = Regex("^\\d{5,6}$")
    private val pureNumberRegex = Regex("^[\\d\\-/]+$")

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "reverseGeocode" -> {
                        val lat = call.argument<Double>("lat")
                        val lng = call.argument<Double>("lng")
                        if (lat == null || lng == null) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        reverseGeocodeNative(lat, lng, result)
                    }
                    "geocodeAddress" -> {
                        val query = call.argument<String>("query")
                        if (query.isNullOrBlank()) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        geocodeAddressNative(query, result)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun reverseGeocodeNative(
        lat: Double,
        lng: Double,
        result: MethodChannel.Result
    ) {
        if (!Geocoder.isPresent()) {
            result.success(null)
            return
        }
        val geocoder = Geocoder(this, Locale.ENGLISH)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            try {
                geocoder.getFromLocation(lat, lng, 5) { addresses ->
                    val label = formatAddresses(addresses)
                    runOnUiThread { result.success(label) }
                }
            } catch (_: Exception) {
                runOnUiThread { result.success(null) }
            }
        } else {
            executor.execute {
                try {
                    @Suppress("DEPRECATION")
                    val addresses = geocoder.getFromLocation(lat, lng, 5)
                    val label = formatAddresses(addresses)
                    runOnUiThread { result.success(label) }
                } catch (_: Exception) {
                    runOnUiThread { result.success(null) }
                }
            }
        }
    }

    private fun geocodeAddressNative(
        query: String,
        result: MethodChannel.Result
    ) {
        if (!Geocoder.isPresent()) {
            result.success(null)
            return
        }
        val geocoder = Geocoder(this, Locale.ENGLISH)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            try {
                geocoder.getFromLocationName(query, 5) { addresses ->
                    val first = addresses.firstOrNull { it.hasLatitude() && it.hasLongitude() }
                    val payload = if (first != null) {
                        mapOf("lat" to first.latitude, "lng" to first.longitude)
                    } else null
                    runOnUiThread { result.success(payload) }
                }
            } catch (_: Exception) {
                runOnUiThread { result.success(null) }
            }
        } else {
            executor.execute {
                try {
                    @Suppress("DEPRECATION")
                    val addresses = geocoder.getFromLocationName(query, 5)
                    val first = addresses?.firstOrNull { it.hasLatitude() && it.hasLongitude() }
                    val payload = if (first != null) {
                        mapOf("lat" to first.latitude, "lng" to first.longitude)
                    } else null
                    runOnUiThread { result.success(payload) }
                } catch (_: Exception) {
                    runOnUiThread { result.success(null) }
                }
            }
        }
    }

    private fun isMeaningfulToken(raw: String?): Boolean {
        val s = raw?.trim() ?: return false
        if (s.isEmpty()) return false
        val lower = s.lowercase(Locale.ENGLISH)
        if (lower == "unnamed road" || lower == "unnamed" || lower == "india" || lower == "rajasthan") {
            return false
        }
        if (plusCodeRegex.containsMatchIn(s)) return false
        if (pinCodeRegex.matches(s) || pureNumberRegex.matches(s)) return false
        return true
    }

    private fun formatAddresses(addresses: List<Address>?): String? {
        if (addresses.isNullOrEmpty()) return null
        val collected = mutableListOf<String>()

        fun addIfUnique(part: String?) {
            val cleaned = part?.replace(plusCodeRegex, "")?.trim() ?: return
            if (!isMeaningfulToken(cleaned)) return
            val lower = cleaned.lowercase(Locale.ENGLISH)
            if (collected.none { it.lowercase(Locale.ENGLISH) == lower }) {
                collected.add(cleaned)
            }
        }

        // First scan structured POI / road / neighbourhood / locality across top candidates
        for (addr in addresses) {
            val feat = addr.featureName
            if (isMeaningfulToken(feat) && feat != addr.locality && feat != addr.adminArea) {
                addIfUnique(feat)
            }
            addIfUnique(addr.thoroughfare)
            addIfUnique(addr.subLocality)
            addIfUnique(addr.locality)
            if (collected.size >= 3) break
        }

        // Fallback to parsed addressLine(0) if structured fields were sparse
        if (collected.isEmpty()) {
            val line0 = addresses.firstOrNull()?.getAddressLine(0)
            if (!line0.isNullOrBlank()) {
                line0.split(',').forEach { addIfUnique(it) }
            }
        }

        return if (collected.isNotEmpty()) collected.take(3).joinToString(", ") else null
    }
}
