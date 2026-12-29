package io.github.sandirizqi.terestria

import com.graphhopper.GraphHopper
import java.io.File
import java.io.IOException

/**
 * Graf jalan yang tersimpan di [dir]. Graf disusun di folder sementara dan baru dipindah ke [dir]
 * setelah lengkap, jadi [dir] tidak pernah berisi graf setengah jadi walau app ditutup di tengah
 * penyusunan. [create] membuat GraphHopper yang siap memuat atau menyusun graf di folder yang diberikan.
 */
class RoadGraphStore(
    private val dir: File,
    private val log: (String) -> Unit = {},
    private val create: (File) -> GraphHopper,
) {
    private companion object {
        /** Berkas graf GraphHopper 7. */
        val FILES = listOf("nodes", "edges", "geometry", "edgekv_keys", "edgekv_vals", "location_index", "properties")
    }

    private val building = File(dir.path + "-building")

    fun open(forceRebuild: Boolean): GraphHopper {
        delete(building)
        if (forceRebuild) delete(dir)
        load()?.let { return it }
        delete(dir)
        log("building the road graph")
        val graph = create(building)
        try {
            graph.importOrLoad()
            if (!building.renameTo(dir)) throw IOException("Could not store the road graph")
        } catch (e: Throwable) {
            graph.close()
            delete(building)
            throw e
        }
        return graph
    }

    /** Graf tersimpan; null bila belum ada atau tidak bisa dibaca. Kehabisan memori tetap dilempar. */
    private fun load(): GraphHopper? {
        if (!dir.exists()) return null
        // GraphHopper memuat graf tanpa sebagian berkasnya tanpa galat, lalu setiap rute gagal.
        if (FILES.any { !File(dir, it).exists() }) {
            log("stored road graph is incomplete")
            return null
        }
        val graph = create(dir)
        try {
            if (graph.load()) return graph
        } catch (e: Exception) {
            log("stored road graph cannot be read: $e")
        }
        graph.close()
        return null
    }

    private fun delete(folder: File) {
        if (folder.exists() && !folder.deleteRecursively()) throw IOException("Could not remove ${folder.name}")
    }
}
