package io.github.sandirizqi.terestria

import com.graphhopper.GHRequest
import com.graphhopper.GraphHopper
import com.graphhopper.config.Profile
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

class RoadGraphStoreTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private lateinit var osm: File
    private lateinit var dir: File
    private lateinit var building: File
    private var builds = 0

    @Before
    fun siapkan() {
        osm = tmp.newFile("roads.osm")
        // Jalan tol lurus dari 1 ke 2, dan jalur setapak yang memutar lewat 3.
        osm.writeText(
            """<osm version='0.6'>
            <node id='1' lat='0' lon='0' version='1'/><node id='2' lat='0' lon='0.01' version='1'/>
            <node id='3' lat='0.003' lon='0.005' version='1'/>
            <way id='1' version='1'><nd ref='1'/><nd ref='2'/><tag k='highway' v='motorway'/></way>
            <way id='2' version='1'><nd ref='1'/><nd ref='3'/><nd ref='2'/><tag k='highway' v='footway'/></way>
            </osm>"""
        )
        dir = File(tmp.root, "graph")
        building = File(tmp.root, "graph-building")
    }

    private fun store(source: File = osm) =
        RoadGraphStore(dir, log = { if (it.startsWith("building")) builds++ }) { folder ->
            GraphHopper().apply {
                setOSMFile(source.path)
                setGraphHopperLocation(folder.path)
                setEncodedValuesString("road_class")
                setProfiles(RoutingPlugin.CAR, RoutingPlugin.FOOT)
                setMinNetworkSize(0)
            }
        }

    private fun meters(graph: GraphHopper, profile: Profile): Double {
        val r = graph.route(GHRequest(0.0, 0.0, 0.0, 0.01).setProfile(profile.name))
        assertFalse(r.errors.toString(), r.hasErrors())
        return r.best.distance
    }

    @Test
    fun pejalanKakiTidakLewatJalanTol() {
        val graph = store().open(false)
        assertEquals(1112.0, meters(graph, RoutingPlugin.CAR), 5.0)
        assertEquals(1297.0, meters(graph, RoutingPlugin.FOOT), 5.0)
    }

    @Test
    fun grafTersimpanDipakaiLagiTanpaMenyusunUlang() {
        store().open(false).close()
        val graph = store().open(false)
        assertEquals(1, builds)
        assertEquals(1297.0, meters(graph, RoutingPlugin.FOOT), 5.0)
        assertFalse(building.exists())
    }

    @Test
    fun grafYangKehilanganBerkasTetapMemberiRute() {
        store().open(false).close()
        val names = dir.list()!!.sorted()
        assertTrue(names.size >= 5)
        for (name in names) {
            assertTrue(File(dir, name).delete())
            val graph = store().open(false)
            assertEquals("tanpa $name", 1297.0, meters(graph, RoutingPlugin.FOOT), 5.0)
            graph.close()
            store().open(true).close()
        }
    }

    @Test
    fun sisaPenyusunanYangTerputusDibuang() {
        building.mkdirs()
        File(building, "nodes").writeText("setengah jadi")
        assertEquals(1297.0, meters(store().open(false), RoutingPlugin.FOOT), 5.0)
        assertFalse(building.exists())
    }

    @Test
    fun penyusunanGagalTidakMeninggalkanGraf() {
        val broken = tmp.newFile("broken.osm").apply { writeText("bukan data jalan") }
        try {
            store(broken).open(false)
            fail("harus gagal")
        } catch (_: Exception) {
        }
        assertFalse(dir.exists())
        assertFalse(building.exists())
        assertEquals(1297.0, meters(store().open(false), RoutingPlugin.FOOT), 5.0)
    }

    @Test
    fun paksaSusunUlangMemakaiDataBaru() {
        store().open(false).close()
        store().open(true).close()
        assertEquals(2, builds)
    }
}
