/*
 * Pergantian stasiun base di tengah aliran (mountpoint "Nearest" saat user
 * bergerak): observasi base baru tidak boleh dipakai dengan posisi base lama,
 * dan ambiguitas lama harus dibuang. Pesan RTCM diberikan langsung ke mesin.
 */
#include <stdio.h>
#include "../../main/cpp/rtk_engine.c"

static int bad = 0;
#define CHECK(c, what) do { int ok_ = (c); printf("%s %s\n", ok_ ? "ok  " : "FAIL", what); if (!ok_) bad = 1; } while (0)

static void obs(int staid, double now) {
    E.rtcm.staid = staid; E.rtcm.obs.n = 5; E.rtcm.obsflag = 1;
    base_message(1, now);
}
/* Deskripsi antena (1008/1033): ret 5 juga, tetapi tanpa posisi baru. */
static void antenna(int staid, double now) {
    E.rtcm.staid = staid; setbitu(E.rtcm.buff, 24, 12, 1033);
    base_message(5, now);
}
static void pos(int staid, double x, double now) {
    E.rtcm.staid = staid; setbitu(E.rtcm.buff, 24, 12, 1006);
    E.rtcm.sta.pos[0] = x; E.rtcm.sta.pos[1] = 5857560.0; E.rtcm.sta.pos[2] = -280000.0;
    base_message(5, now);
}

int main(void) {
    set_phone_options(&E.opt, 15.0);
    rtkinit(&E.rtk, &E.opt);
    init_rtcm(&E.rtcm);

    obs(1, 0); pos(1, -2476899.0, 1);
    CHECK(E.nbase == 5 && E.rtk.rb[0] == -2476899.0, "base pertama langsung dipakai");

    E.rtk.x[0] = 7; E.rtk.nfix = 9;
    obs(1, 2); pos(1, -2476899.0, 3);
    CHECK(E.rtk.x[0] == 7 && E.rtk.nfix == 9, "stasiun sama: filter tidak disentuh");

    obs(2, 4);
    CHECK(E.nbase == 0, "stasiun baru, posisinya belum datang: observasi ditahan");
    antenna(2, 5); obs(2, 6);
    CHECK(E.nbase == 0 && E.rtk.x[0] == 7, "pesan antena bukan posisi: tetap menunggu");
    pos(2, -2400000.0, 8);
    CHECK(E.rtk.rb[0] == -2400000.0, "posisi base baru dipakai");
    CHECK(E.rtk.x[0] == 0 && E.rtk.nfix == 0, "filter di-reset");
    obs(2, 9);
    CHECK(E.nbase == 5, "observasi stasiun baru dipakai");

    pos(4, -2300000.0, 9);
    CHECK(E.nbase == 0, "posisi datang lebih dulu: observasi lama dibuang");
    obs(4, 9);
    CHECK(E.nbase == 5, "posisinya sudah ada: tidak menunggu lagi");

    obs(3, 10); obs(3, 10 + BASE_POS_WAIT + 1);
    CHECK(E.nbase == 5, "posisi tak pernah datang: tidak menahan selamanya");
    rtkfree(&E.rtk); free_rtcm(&E.rtcm);
    return bad;
}
