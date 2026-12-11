package io.github.sandirizqi.terestria.rawgnss

import java.time.LocalDateTime
import java.util.Locale
import kotlin.math.abs

/**
 * Penulis RINEX 3.04 observasi (mixed) untuk sesi rekam Phone RTK.
 *
 * Body (epoch) ditulis bertahap ke [body]; header disusun di akhir lewat
 * [header] karena sistem yang muncul, waktu obs pertama/terakhir, dan posisi
 * perkiraan baru diketahui setelah merekam. Urutan tipe obs per sistem TETAP
 * ([OBS_TYPES]) sehingga kolom body tidak bergantung pada urutan munculnya band.
 */
class RinexObsWriter(private val body: Appendable) {

    data class Meta(
        val markerName: String,
        val receiverModel: String,
        val receiverVersion: String,
        val approxXyz: DoubleArray?,
        val program: String = "Terestria",
        val runDateUtc: LocalDateTime,
    )

    companion object {
        private val GPS_LIKE = listOf("1C", "5Q")

        /** Kode sinyal RINEX (pita+atribut) per sistem, urutan tetap. */
        val SIGNALS: Map<String, List<String>> = linkedMapOf(
            "GPS" to GPS_LIKE,
            "GLO" to listOf("1C"),
            "GAL" to GPS_LIKE + "7Q",
            "BDS" to listOf("2I", "1P", "5P"),
            "QZS" to GPS_LIKE,
            "IRN" to listOf("5A"),
        )

        val SYS_CHAR = mapOf("GPS" to 'G', "GLO" to 'R', "GAL" to 'E', "BDS" to 'C', "QZS" to 'J', "IRN" to 'I')

        /** Band app (GnssCodes.band) → kode sinyal RINEX. */
        fun signalCode(sys: String, band: String): String? = when (sys to band) {
            "GPS" to "L1", "QZS" to "L1", "GAL" to "E1", "GLO" to "G1" -> "1C"
            "GPS" to "L5", "QZS" to "L5", "GAL" to "E5a" -> "5Q"
            "GAL" to "E5b" -> "7Q"
            "BDS" to "B1I" -> "2I"
            "BDS" to "B1C" -> "1P"
            "BDS" to "B2a" -> "5P"
            "IRN" to "L5" -> "5A"
            else -> null
        }

        fun obsTypes(sys: String): List<String> =
            SIGNALS[sys].orEmpty().flatMap { s -> listOf("C$s", "L$s", "D$s", "S$s") }

        private val GPS_EPOCH: LocalDateTime = LocalDateTime.of(1980, 1, 6, 0, 0, 0)

        /**
         * GPST (ns sejak epoch GPS) → kalender GPST, dibulatkan ke 100 ns
         * (presisi RINEX F11.7) agar tak pernah tercetak "60.0000000".
         */
        fun gpsCalendar(gpsNanos: Long, fracNanos: Double): Pair<LocalDateTime, Double> {
            val total = Math.floorDiv(gpsNanos, 100L) + Math.round(Math.floorMod(gpsNanos, 100L) / 100.0 + fracNanos / 100.0)
            val sec = Math.floorDiv(total, 10_000_000L)
            val ticks = Math.floorMod(total, 10_000_000L)
            val t = GPS_EPOCH.plusSeconds(sec)
            return t to (t.second + ticks / 1e7)
        }

        /** Urutan satelit dalam epoch: G, R, E, C, J, I lalu PRN. */
        private val SAT_ORDER = compareBy<String>({ "GRECJI".indexOf(it[0]) }, { it })

        /**
         * Header untuk body `.part` yatim (app mati saat merekam): semua sistem
         * didaftarkan dan TIME OF FIRST OBS diambil dari baris epoch pertama.
         */
        fun recoveryHeader(meta: Meta, firstEpochLine: String): String {
            val w = RinexObsWriter(StringBuilder())
            w.systemsSeen.addAll(SIGNALS.keys)
            val p = firstEpochLine.removePrefix(">").trim().split(Regex("\\s+"))
            if (p.size >= 6) {
                w.firstTimeOverride = String.format(Locale.US, "%6d%6d%6d%6d%6d%13.7f     GPS",
                    p[0].toInt(), p[1].toInt(), p[2].toInt(), p[3].toInt(), p[4].toInt(), p[5].toDouble())
            }
            return w.header(meta)
        }

        fun line(content: String, label: String): String =
            content.take(60).padEnd(60) + label.take(20) + "\n"
    }

    private val systemsSeen = linkedSetOf<String>()

    /** Sistem yang muncul di body (kode GPS/GLO/GAL/BDS/QZS/IRN). */
    val systems: Set<String> get() = systemsSeen

    /** TIME OF FIRST OBS hasil parse (pemulihan), menggantikan [first]. */
    private var firstTimeOverride: String? = null
    private var first: Epoch? = null
    private var last: Epoch? = null
    var epochCount = 0
        private set

    private data class Epoch(val nanos: Long, val frac: Double)

    /** Tulis satu epoch; return false bila tidak ada satelit yang layak. */
    fun write(e: GnssObsConverter.Epoch): Boolean {
        // sat "G05" → (kode sinyal → obs)
        val bySat = sortedMapOf<String, MutableMap<String, GnssObsConverter.Obs>>(SAT_ORDER)
        for (o in e.obs) {
            val ch = SYS_CHAR[o.sys] ?: continue
            val code = signalCode(o.sys, o.band) ?: continue
            if (o.pseudorange == null && o.carrierCycles == null) continue
            if (o.sys == "GLO" && o.prn !in 1..27) continue // svid FCN, bukan slot
            // Android memberi QZSS svid 193+; RINEX J01 = PRN 193.
            val prn = if (o.sys == "QZS") o.prn - 192 else o.prn
            val sat = ch + prn.toString().padStart(2, '0')
            bySat.getOrPut(sat) { linkedMapOf() }[code] = o
        }
        if (bySat.isEmpty()) return false

        val (t, sec) = gpsCalendar(e.gpsTimeNanos, e.gpsTimeFracNanos)
        body.append(
            String.format(
                Locale.US, "> %4d %02d %02d %02d %02d%11.7f  0%3d\n",
                t.year, t.monthValue, t.dayOfMonth, t.hour, t.minute, sec, bySat.size,
            )
        )
        for ((sat, sigs) in bySat) {
            val sys = SYS_CHAR.entries.first { it.value == sat[0] }.key
            systemsSeen += sys
            val sb = StringBuilder(sat)
            for (code in SIGNALS[sys].orEmpty()) {
                val o = sigs[code]
                sb.append(field(o?.pseudorange, null))
                sb.append(field(o?.carrierCycles, if (o?.lossOfLock == true) 1 else null))
                sb.append(field(o?.doppler?.takeIf { o.pseudorange != null || o.carrierCycles != null }, null))
                sb.append(field(o?.cn0, null))
            }
            body.append(sb.toString().trimEnd()).append('\n')
        }
        val ep = Epoch(e.gpsTimeNanos, e.gpsTimeFracNanos)
        if (first == null) first = ep
        last = ep
        epochCount++
        return true
    }

    /**
     * [lli] ditulis juga bila nilainya kosong: sinyal yang putus saat carrier
     * phase hilang harus tetap memulai ambiguitas baru ketika muncul lagi.
     */
    private fun field(v: Double?, lli: Int?): String {
        val value = if (v == null || v.isNaN() || abs(v) >= 1e10) " ".repeat(14)
            else String.format(Locale.US, "%14.3f", v)
        return value + (lli?.toString() ?: " ") + " "
    }

    fun header(meta: Meta): String {
        val sb = StringBuilder()
        sb.append(line(String.format(Locale.US, "%9.2f%11s%-20s%-20s", 3.04, "", "OBSERVATION DATA", "M"),
            "RINEX VERSION / TYPE"))
        val run = meta.runDateUtc
        sb.append(line(meta.program.padEnd(20) + meta.program.padEnd(20) +
            String.format(Locale.US, "%04d%02d%02d %02d%02d%02d UTC", run.year, run.monthValue, run.dayOfMonth,
                run.hour, run.minute, run.second), "PGM / RUN BY / DATE"))
        sb.append(line(meta.markerName, "MARKER NAME"))
        sb.append(line("", "OBSERVER / AGENCY"))
        sb.append(line("".padEnd(20) + meta.receiverModel.take(20).padEnd(20) + meta.receiverVersion.take(20),
            "REC # / TYPE / VERS"))
        sb.append(line("".padEnd(20) + meta.receiverModel.take(20), "ANT # / TYPE"))
        val xyz = meta.approxXyz ?: doubleArrayOf(0.0, 0.0, 0.0)
        sb.append(line(String.format(Locale.US, "%14.4f%14.4f%14.4f", xyz[0], xyz[1], xyz[2]), "APPROX POSITION XYZ"))
        sb.append(line(String.format(Locale.US, "%14.4f%14.4f%14.4f", 0.0, 0.0, 0.0), "ANTENNA: DELTA H/E/N"))
        for (sys in SIGNALS.keys.filter { it in systemsSeen }) {
            val types = obsTypes(sys)
            types.chunked(13).forEachIndexed { i, chunk ->
                val head = if (i == 0) String.format(Locale.US, "%c  %3d", SYS_CHAR[sys], types.size) else "      "
                sb.append(line(head + chunk.joinToString("") { " $it" }, "SYS / # / OBS TYPES"))
            }
        }
        (firstTimeOverride ?: first?.let { timeLine(it) })?.let { sb.append(line(it, "TIME OF FIRST OBS")) }
        last?.let { sb.append(line(timeLine(it), "TIME OF LAST OBS")) }
        if ("GLO" in systemsSeen) {
            sb.append(line("  0", "GLONASS SLOT / FRQ #"))
            sb.append(line("", "GLONASS COD/PHS/BIS"))
        }
        sb.append(line("", "END OF HEADER"))
        return sb.toString()
    }

    private fun timeLine(e: Epoch): String {
        val (t, sec) = gpsCalendar(e.nanos, e.frac)
        return String.format(Locale.US, "%6d%6d%6d%6d%6d%13.7f     GPS",
            t.year, t.monthValue, t.dayOfMonth, t.hour, t.minute, sec)
    }
}

/** WGS84 geodetik → ECEF (meter), untuk APPROX POSITION XYZ. */
fun llhToEcef(latDeg: Double, lonDeg: Double, h: Double): DoubleArray {
    val a = 6378137.0
    val e2 = 6.69437999014e-3
    val lat = Math.toRadians(latDeg)
    val lon = Math.toRadians(lonDeg)
    val n = a / Math.sqrt(1 - e2 * Math.sin(lat) * Math.sin(lat))
    return doubleArrayOf(
        (n + h) * Math.cos(lat) * Math.cos(lon),
        (n + h) * Math.cos(lat) * Math.sin(lon),
        (n * (1 - e2) + h) * Math.sin(lat),
    )
}
