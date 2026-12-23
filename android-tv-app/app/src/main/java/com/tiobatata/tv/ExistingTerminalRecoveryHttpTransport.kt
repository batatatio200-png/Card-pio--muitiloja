package com.tiobatata.tv

import org.json.JSONObject
import org.json.JSONTokener
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URI
import java.net.URL
import java.util.GregorianCalendar
import java.util.Locale
import java.util.TimeZone
import javax.net.ssl.HttpsURLConnection

/** Configuration is supplied by the build variant; release builds receive an empty URL and false. */
internal data class RecoveryEndpointConfig private constructor(val baseUrl: String) {
    val host: String = URI(baseUrl).host

    companion object {
        fun create(enabled: Boolean, configuredBaseUrl: String): RecoveryEndpointConfig? {
            if (!enabled || configuredBaseUrl.isBlank()) return null
            return try {
                val uri = URI(configuredBaseUrl)
                if (!uri.scheme.equals("https", true) || uri.host.isNullOrBlank() ||
                    uri.rawUserInfo != null || uri.port !in listOf(-1, 443) ||
                    uri.rawPath != "/functions/v1/" || uri.rawQuery != null || uri.rawFragment != null ||
                    !uri.host.matches(Regex("^[a-z0-9-]+\\.supabase\\.co$")) ||
                    configuredBaseUrl != "https://${uri.host}/functions/v1/") return null
                RecoveryEndpointConfig(configuredBaseUrl)
            } catch (_: Exception) { null }
        }
    }
}

/** Strict, bounded response parsing for the ID-less recovery draft endpoint contract. */
internal object ExistingTerminalRecoveryResponseParser {
    private const val MAX_BODY_BYTES = 2048

    fun parseBegin(body: String, nowMillis: Long): PendingRecoveryChallenge? {
        val json = exactObject(body, setOf("challenge_id", "display_code", "expires_at")) ?: return null
        val challengeId = json.optString("challenge_id", null)
        val code = json.optString("display_code", null)
        val expiresAt = parseIsoMillis(json.optString("expires_at", null)) ?: return null
        if (!SecurityRules.isTerminalId(challengeId) || code == null || !code.matches(Regex("^[0-9]{10}$")) ||
            expiresAt <= nowMillis || expiresAt - nowMillis > 5 * 60 * 1000L) return null
        return PendingRecoveryChallenge(challengeId, code, expiresAt)
    }

    /** Pending and malformed responses both produce no approval; neither can reach the vault. */
    fun parseStatus(
        body: String,
        expectedChallengeId: String,
        expectedVerifierHash: String,
        nowMillis: Long
    ): TrustedRecoveryApproval? {
        val token = parseObject(body) ?: return null
        return try {
            if (token.length() == 1 && token.get("approved") is Boolean && !token.getBoolean("approved")) return null
            val expectedKeys = setOf("approved", "challenge_id", "terminal_id", "expires_at", "approved_at")
            if (token.keys().asSequence().toSet() != expectedKeys || token.get("approved") !is Boolean ||
                !token.getBoolean("approved")) return null
            val challengeId = token.get("challenge_id") as? String ?: return null
            val terminalId = token.get("terminal_id") as? String ?: return null
            val expiresAt = parseIsoMillis(token.get("expires_at") as? String ?: return null) ?: return null
            val approvedAt = parseIsoMillis(token.get("approved_at") as? String ?: return null) ?: return null
            if (challengeId != expectedChallengeId || !SecurityRules.isTerminalId(terminalId) ||
                !expectedVerifierHash.matches(Regex("^[0-9a-f]{64}$")) || expiresAt <= nowMillis ||
                approvedAt > nowMillis || approvedAt > expiresAt) return null
            TrustedRecoveryApproval(challengeId, terminalId, expectedVerifierHash, expiresAt, approvedAt)
        } catch (_: Exception) { null }
    }

    private fun exactObject(body: String, keys: Set<String>): JSONObject? {
        val value = parseObject(body) ?: return null
        return value.takeIf { it.keys().asSequence().toSet() == keys }
    }

    private fun parseObject(body: String): JSONObject? {
        if (body.toByteArray(Charsets.UTF_8).size > MAX_BODY_BYTES) return null
        val text = body.trim()
        if (text.length < 2 || text.first() != '{' || text.last() != '}') return null
        return try {
            val tokener = JSONTokener(text)
            val value = tokener.nextValue() as? JSONObject ?: return null
            if (tokener.nextClean() != '\u0000') return null
            // org.json accepts duplicate keys by keeping the last value; reject duplicates before trust.
            val memberNames = Regex("\"([A-Za-z_][A-Za-z0-9_]*)\"\\s*:").findAll(text).map { it.groupValues[1] }.toList()
            if (memberNames.size != memberNames.toSet().size) return null
            value
        } catch (_: Exception) { null }
    }

    /** Accept RFC 3339 timestamps with Z or an explicit ±HH:MM offset, including fractions. */
    internal fun parseIsoMillis(value: String?): Long? {
        if (value == null) return null
        val match = Regex("^(\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2})(?:\\.(\\d{1,9}))?(Z|[+-]\\d{2}:\\d{2})$").matchEntire(value) ?: return null
        val baseText = match.groupValues[1]
        val calendar = GregorianCalendar(TimeZone.getTimeZone("UTC"), Locale.US).apply {
            isLenient = false
            clear()
        }
        return try {
            calendar.set(baseText.substring(0, 4).toInt(), baseText.substring(5, 7).toInt() - 1,
                baseText.substring(8, 10).toInt(), baseText.substring(11, 13).toInt(),
                baseText.substring(14, 16).toInt(), baseText.substring(17, 19).toInt())
            val baseMillis = calendar.timeInMillis
            val fraction = match.groupValues[2]
            val millis = (fraction + "000").take(3).toIntOrNull() ?: 0
            val zone = match.groupValues[3]
            val offsetMillis = if (zone == "Z") 0 else {
                val sign = if (zone[0] == '+') 1 else -1
                val hours = zone.substring(1, 3).toIntOrNull() ?: return null
                val minutes = zone.substring(4, 6).toIntOrNull() ?: return null
                if (hours > 23 || minutes > 59) return null
                sign * (hours * 60L + minutes) * 60_000L
            }
            baseMillis + millis - offsetMillis
        } catch (_: Exception) { null }
    }

    // A private sentinel distinguishes malformed from the valid pending {approved:false} body.
    private val INVALID = TrustedRecoveryApproval("", "", "", 0L, 0L)
}

/** Native POST-only transport for the explicitly enabled test build. It never logs request data. */
internal class HttpsExistingTerminalRecoveryTransport(
    private val config: RecoveryEndpointConfig,
    private val clock: () -> Long = System::currentTimeMillis
) : ExistingTerminalRecoveryTransport {
    @Volatile private var activeChallenge: Pair<String, String>? = null

    override fun createUnbound(verifierHash: String): PendingRecoveryChallenge? {
        activeChallenge = null
        if (!verifierHash.matches(Regex("^[0-9a-f]{64}$"))) return null
        val response = post("tv-terminal-recovery-begin", JSONObject().put("verifier_hash", verifierHash).toString()) ?: return null
        val pending = ExistingTerminalRecoveryResponseParser.parseBegin(response, clock()) ?: return null
        activeChallenge = pending.challengeId to verifierHash
        return pending
    }

    override fun checkApproved(challengeId: String, deviceSecret: ByteArray): TrustedRecoveryApproval? {
        val active = activeChallenge ?: return null
        if (active.first != challengeId || !SecurityRules.isTerminalId(challengeId) || deviceSecret.size != 32) return null
        val secret = encodeBase64Url(deviceSecret)
        // The secret is serialized only into this short-lived POST body; it is never placed in a URL or logged.
        val body = JSONObject().put("challenge_id", challengeId).put("device_secret", secret).toString()
        val response = post("tv-terminal-recovery-status", body) ?: return null
        return ExistingTerminalRecoveryResponseParser.parseStatus(response, challengeId, active.second, clock())
    }

    private fun post(functionName: String, body: String): String? {
        val url = try { URL(config.baseUrl + functionName) } catch (_: Exception) { return null }
        if (url.protocol != "https" || url.host != config.host || url.port !in listOf(-1, 443) ||
            url.userInfo != null || url.query != null || url.ref != null ||
            url.path != "/functions/v1/$functionName") return null
        var connection: HttpsURLConnection? = null
        return try {
            connection = (url.openConnection() as? HttpsURLConnection) ?: return null
            connection.hostnameVerifier = HttpsURLConnection.getDefaultHostnameVerifier()
            connection.instanceFollowRedirects = false
            connection.requestMethod = "POST"
            connection.connectTimeout = 8_000
            connection.readTimeout = 8_000
            connection.doOutput = true
            connection.setRequestProperty("Origin", "https://tio-batata-cardapio.netlify.app")
            connection.setRequestProperty("Content-Type", "application/json; charset=utf-8")
            connection.setRequestProperty("Accept", "application/json")
            connection.setRequestProperty("Cache-Control", "no-store")
            val requestBytes = body.toByteArray(Charsets.UTF_8)
            try {
                if (requestBytes.size > MAX_REQUEST_BYTES) return null
                connection.outputStream.use { it.write(requestBytes) }
            } finally {
                requestBytes.fill(0)
            }
            if (connection.responseCode != HttpURLConnection.HTTP_OK) return null
            val contentType = connection.contentType?.substringBefore(';')?.trim()
            if (!contentType.equals("application/json", ignoreCase = true)) return null
            val stream = connection.inputStream
            val bytes = stream.use { readBounded(it, MAX_RESPONSE_BYTES) } ?: return null
            String(bytes, Charsets.UTF_8).also { bytes.fill(0) }
        } catch (_: Exception) {
            null
        } finally {
            connection?.disconnect()
        }
    }

    private fun readBounded(input: java.io.InputStream, maximum: Int): ByteArray? {
        val output = ByteArrayOutputStream(minOf(maximum, 512))
        val buffer = ByteArray(512)
        while (true) {
            val count = input.read(buffer)
            if (count < 0) break
            if (output.size() + count > maximum) return null
            output.write(buffer, 0, count)
        }
        return output.toByteArray()
    }

    private fun encodeBase64Url(bytes: ByteArray): String {
        val alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
        val output = StringBuilder(43)
        var accumulator = 0
        var bits = 0
        for (byte in bytes) {
            accumulator = (accumulator shl 8) or (byte.toInt() and 0xff)
            bits += 8
            while (bits >= 6) {
                bits -= 6
                output.append(alphabet[(accumulator ushr bits) and 63])
                accumulator = accumulator and ((1 shl bits) - 1)
            }
        }
        if (bits > 0) output.append(alphabet[(accumulator shl (6 - bits)) and 63])
        return output.toString()
    }

    private companion object {
        const val MAX_REQUEST_BYTES = 2048
        const val MAX_RESPONSE_BYTES = 2048
    }
}
