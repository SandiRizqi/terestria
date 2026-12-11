/*
 * Jalur lengkap mesin: base mengirim RTCM sungguhan (1006, ephemeris, MSM5),
 * HP memberi pseudorange kasar dan carrier phase yang jarang. Harus keluar
 * posisi; bila tidak bisa, diagnosa harus menyebut sebabnya.
 */
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include "../../main/cpp/rtk_engine.c"

static int bad = 0;
#define CHECK(c, what) do { int ok_ = (c); printf("%s %s\n", ok_ ? "ok  " : "FAIL", what); if (!ok_) bad = 1; } while (0)

/* ---- JNIEnv tiruan ---- */
typedef struct { int n; void *p; } arr_t;
static double OUT[16];
static jsize j_len(JNIEnv *e, jarray a) { return ((arr_t *)a)->n; }
static void *j_get(JNIEnv *e, jarray a, jboolean *c) { return ((arr_t *)a)->p; }
static void j_rel(JNIEnv *e, jarray a, void *p, jint m) {}
static jobject j_item(JNIEnv *e, jobjectArray a, jsize i) { return (jobject)((char **)((arr_t *)a)->p)[i]; }
static const char *j_utf(JNIEnv *e, jstring s, jboolean *c) { return (const char *)s; }
static void j_relutf(JNIEnv *e, jstring s, const char *c) {}
static void j_del(JNIEnv *e, jobject o) {}
static jdoubleArray j_new(JNIEnv *e, jsize n) { return (jdoubleArray)OUT; }
static void j_set(JNIEnv *e, jdoubleArray a, jsize s, jsize n, const jdouble *v) { memcpy(OUT, v, n * sizeof(double)); }

/* ---- satelit tiruan ---- */
static nav_t N;
static rtcm_t TX;
static double gauss(void) { double s = 0; int i; for (i = 0; i < 12; i++) s += rand() / (double)RAND_MAX; return s - 6; }

static void add_sat(int sys, int prn, int k, int total, gtime_t t) {
    eph_t *e = &N.eph[satno(sys, prn) - 1];
    int w;
    double tow = time2gpst(t, &w), toe = floor(tow / 7200) * 7200;
    if (sys == SYS_GAL) toe = floor(tow / 600) * 600;
    if (sys == SYS_CMP) toe = floor((tow - 14) / 3600) * 3600 + 14; /* BDT kelipatan 8 s */
    e->sat = satno(sys, prn);
    e->week = w; e->toes = toe; e->toe = e->toc = gpst2time(w, toe); e->ttr = t; e->fit = 4;
    e->iode = e->iodc = 10 + k;
    if (sys == SYS_CMP) e->toes = time2bdt(gpst2bdt(e->toe), &e->week);
    if (sys == SYS_GAL) e->code = (1 << 0) | (1 << 9);
    e->A = sys == SYS_GAL ? 29600e3 : sys == SYS_CMP ? 27906e3 : 26560e3;
    e->e = 0.005; e->i0 = 55 * D2R; e->omg = 0.3; e->deln = 4e-9; e->OMGd = -8e-9; e->f0 = 1e-5 * k / total;
    e->OMG0 = 2 * PI * (k % 6) / 6.0 - PI + (sys == SYS_GAL ? 0.3 : sys == SYS_CMP ? 0.6 : 0);
    e->M0 = fmod(2 * PI * k / total * 2.3, 2 * PI) - PI;
}

/* Observasi L1 di [rr]: noise pseudorange [sp] m, peluang carrier [pl]. */
static int observe(gtime_t t, const double *rr, obsd_t *o, double sp, double pl, double el) {
    double pos[3];
    int s, n = 0, q, svh;
    ecef2pos(rr, pos);
    for (s = 1; s <= MAXSAT; s++) {
        double rs[6], dts[2], var, e[3], az[2], r = 2.2e7, delay;
        uint8_t code = satsys(s, NULL) == SYS_CMP ? CODE_L2I : CODE_L1C;
        if (!N.eph[s - 1].sat) continue;
        for (q = 0; q < 4; q++) {
            satpos(timeadd(t, -r / CLIGHT), t, s, EPHOPT_BRDC, &N, rs, dts, &var, &svh);
            r = geodist(rs, rr, e);
        }
        if (satazel(pos, e, az) < el * D2R) continue;
        delay = tropmodel(t, pos, az, 0.7) - CLIGHT * dts[0];
        memset(o + n, 0, sizeof(*o));
        o[n].time = t; o[n].sat = s; o[n].code[0] = code; o[n].SNR[0] = 40;
        o[n].P[0] = r + delay + ionmodel(t, N.ion_gps, pos, az) + sp * gauss();
        if (rand() / (double)RAND_MAX < pl)
            o[n].L[0] = (r + delay - ionmodel(t, N.ion_gps, pos, az)) * sat2freq(s, code, &N) / CLIGHT + 100;
        n++;
    }
    return n;
}

static void send(int type, int sync, gtime_t t) {
    int i;
    if (!gen_rtcm3(&TX, type, 0, sync)) { printf("gen %d gagal\n", type); bad = 1; return; }
    for (i = 0; i < TX.nbyte; i++) base_message(input_rtcm3(&E.rtcm, TX.buff[i]), (double)t.time);
}

enum { NORMAL, NO_RANGE, REFLECTED, FEW };

static void rover_epoch(JNIEnv *env, gtime_t t, const double *rr, double pl, int mode) {
    obsd_t o[MAXOBS];
    jchar sys[MAXOBS]; jint prn[MAXOBS], lli[MAXOBS]; char *code[MAXOBS];
    double P[MAXOBS], L[MAXOBS], D[MAXOBS], S[MAXOBS], tow;
    int i, week, n = observe(t, rr, o, 5.0, pl, 10);
    arr_t a[8] = {{n, sys}, {n, prn}, {n, code}, {n, P}, {n, L}, {n, D}, {n, S}, {n, lli}};
    if (mode == FEW) a[0].n = a[1].n = n = 5;
    for (i = n - 1; i > 0; i--) { /* Android mengirim satelit tanpa urutan */
        int k = rand() % (i + 1);
        obsd_t tmp = o[i]; o[i] = o[k]; o[k] = tmp;
    }
    for (i = 0; i < n; i++) {
        int p, s = satsys(o[i].sat, &p);
        sys[i] = s == SYS_GPS ? 'G' : s == SYS_GAL ? 'E' : 'C';
        prn[i] = p; code[i] = s == SYS_CMP ? "2I" : "1C"; lli[i] = 0; D[i] = NAN; S[i] = 40;
        P[i] = mode == NO_RANGE ? NAN : o[i].P[0];
        L[i] = o[i].L[0] ? o[i].L[0] : NAN;
        /* sepertiga satelit tertutup gedung: hanya pantulannya yang terdengar */
        if (mode == REFLECTED && o[i].sat % 3 == 0) { P[i] += 60 + o[i].sat * 37 % 300; S[i] = 28; }
    }
    tow = time2gpst(t, &week);
    JFN(processEpoch)(env, NULL, week, tow, (jcharArray)&a[0], (jintArray)&a[1], (jobjectArray)&a[2],
                      (jdoubleArray)&a[3], (jdoubleArray)&a[4], (jdoubleArray)&a[5], (jdoubleArray)&a[6], (jintArray)&a[7]);
}

/* Galat horizontal (m) hasil terakhir terhadap [rr]. */
static double miss(const double *pr, const double *rr) {
    double got[3] = {OUT[1] * D2R, OUT[2] * D2R, OUT[3]}, x[3], d[3], enu[3];
    int i;
    pos2ecef(got, x);
    for (i = 0; i < 3; i++) d[i] = x[i] - rr[i];
    ecef2enu(pr, d, enu);
    return hypot(enu[0], enu[1]);
}

/* Berkas RINEX observasi L1 sederhana. */
static FILE *rnx_open(const char *path, const double *rr) {
    FILE *fp = fopen(path, "w");
    fprintf(fp, "%9.2f%11s%-40s%-20s\n", 3.04, "", "OBSERVATION DATA    M", "RINEX VERSION / TYPE");
    fprintf(fp, "%14.4f%14.4f%14.4f%18s%-20s\n", rr[0], rr[1], rr[2], "", "APPROX POSITION XYZ");
    fprintf(fp, "%14.4f%14.4f%14.4f%18s%-20s\n", 0.0, 0.0, 0.0, "", "ANTENNA: DELTA H/E/N");
    fprintf(fp, "%-60s%-20s\n%-60s%-20s\n%-60s%-20s\n", "G    3 C1C L1C S1C", "SYS / # / OBS TYPES",
            "E    3 C1C L1C S1C", "SYS / # / OBS TYPES", "C    3 C2I L2I S2I", "SYS / # / OBS TYPES");
    fprintf(fp, "%60s%-20s\n", "", "END OF HEADER");
    return fp;
}

static void rnx_epoch(FILE *fp, gtime_t t, const obsd_t *o, int n) {
    double e[6];
    char id[8];
    int i;
    time2epoch(t, e);
    fprintf(fp, "> %4.0f %02.0f %02.0f %02.0f %02.0f%11.7f  0%3d\n", e[0], e[1], e[2], e[3], e[4], e[5], n);
    for (i = 0; i < n; i++) {
        satno2id(o[i].sat, id);
        fprintf(fp, "%-3s%14.3f  ", id, o[i].P[0]);
        if (o[i].L[0] != 0.0) fprintf(fp, "%14.3f  ", o[i].L[0]); else fprintf(fp, "%16s", "");
        fprintf(fp, "%14.3f\n", 40.0);
    }
}

/* Galat horizontal terbesar dan jumlah baris CSV hasil olah ulang. */
static int csv_check(const char *path, const double *pr, const double *rr, double *worst) {
    char line[512];
    int n = 0;
    FILE *fp = fopen(path, "r");
    *worst = 0;
    if (!fp) return 0;
    fgets(line, sizeof(line), fp);
    while (fgets(line, sizeof(line), fp)) {
        sscanf(line, "%*[^,],%lf,%lf,%lf", OUT + 1, OUT + 2, OUT + 3);
        if (miss(pr, rr) > *worst) *worst = miss(pr, rr);
        n++;
    }
    fclose(fp);
    return n;
}

int main(void) {
    struct JNINativeInterface fn;
    const struct JNINativeInterface *pfn = &fn;
    JNIEnv *env = (JNIEnv *)&pfn;
    double pb[3] = {-6.1290 * D2R, 106.8120 * D2R, 21.6}, pr[3] = {-6.2288 * D2R, 106.8253 * D2R, 40}, rb[3], rr[3];
    double worst = 0;
    gtime_t t0 = utc2gpst(timeget()), t;
    int i, ep, sol = 0;
    t0.sec = 0;
    memset(&fn, 0, sizeof(fn));
    fn.GetArrayLength = j_len; fn.GetCharArrayElements = (void *)j_get; fn.GetIntArrayElements = (void *)j_get;
    fn.GetDoubleArrayElements = (void *)j_get; fn.ReleaseCharArrayElements = (void *)j_rel;
    fn.ReleaseIntArrayElements = (void *)j_rel; fn.ReleaseDoubleArrayElements = (void *)j_rel;
    fn.GetObjectArrayElement = j_item; fn.GetStringUTFChars = j_utf; fn.ReleaseStringUTFChars = j_relutf;
    fn.DeleteLocalRef = j_del; fn.NewDoubleArray = j_new; fn.SetDoubleArrayRegion = j_set;

    N.n = MAXSAT * 2; N.eph = calloc(N.n, sizeof(eph_t));
    for (i = 0; i < 31; i++) add_sat(SYS_GPS, i + 1, i, 31, t0);
    for (i = 0; i < 24; i++) add_sat(SYS_GAL, i + 1, i, 24, t0);
    for (i = 0; i < 24; i++) add_sat(SYS_CMP, i + 11, i, 24, t0);
    pos2ecef(pb, rb); pos2ecef(pr, rr);
    set_phone_options(&E.opt, 15.0);
    rtkinit(&E.rtk, &E.opt); init_rtcm(&E.rtcm); strinitcom(); strinit(&E.base); E.open = 1;
    init_rtcm(&TX); TX.staid = 7; matcpy(TX.sta.pos, rb, 3, 1);
    memcpy(TX.nav.eph, N.eph, MAXSAT * sizeof(eph_t));

    for (ep = 0; ep < 30; ep++) {
        t = timeadd(t0, ep);
        TX.time = t;
        TX.obs.n = observe(t, rb, TX.obs.data, 0.3, 1.0, 5);
        if (ep == 0) send(1006, 0, t);
        send(1075, 1, t); send(1095, 1, t); send(1125, 0, t);
        if (ep == 1) {
            rover_epoch(env, t, rr, 0.1, NORMAL);
            CHECK(OUT[0] == 0 && strstr(E.diag, "orbit 0"), "tanpa ephemeris: diagnosa menyebut orbit 0");
            for (i = 1; i <= MAXSAT; i++) if (N.eph[i - 1].sat) {
                int s = satsys(i, NULL);
                TX.ephsat = i; TX.ephset = 0;
                send(s == SYS_GPS ? 1019 : s == SYS_GAL ? 1046 : 1042, 0, t);
            }
        }
        if (ep < 2) continue;
        rover_epoch(env, t, rr, 0.1, NORMAL);
        if (!OUT[0]) { printf("%s\n", E.diag); continue; }
        sol++;
        if (miss(pr, rr) > worst) worst = miss(pr, rr);
    }
    printf("%d/28 posisi, galat terbesar %.1f m; %s\n", sol, worst, E.diag);
    CHECK(sol == 28 && worst < 15, "carrier phase jarang: tetap ada posisi terkoreksi");
    CHECK(OUT[0] != SOLQ_FIX && hypot(OUT[4], OUT[5]) >= 3.0 && OUT[6] >= 3.0,
          "Float/DGPS: akurasi tidak pernah lebih baik dari galat khas HP");
    {
        double fix[16] = {SOLQ_FIX, 0, 0, 0, 0.01, 0.02, 0.03}, flt[16] = {SOLQ_FLOAT, 0, 0, 0, 0.5, 0.5, 4.0};
        add_phone_error(fix); add_phone_error(flt);
        CHECK(fix[4] == 0.01 && fix[5] == 0.02 && fix[6] == 0.03, "Fix: akurasi mesin apa adanya");
        CHECK(fabs(hypot(flt[4], flt[5]) - sqrt(9.5)) < 1e-9 && fabs(flt[6] - 5.0) < 1e-9,
              "Float: galat khas HP digabung, bukan menggantikan");
    }

    /* Mulai lagi di antara gedung: filter kosong, sepertiga satelit pantulan. */
    reset_filter();
    memset(E.dgnss, 0, sizeof(E.dgnss));
    for (worst = sol = 0; ep < 60; ep++) {
        t = timeadd(t0, ep);
        TX.time = t;
        TX.obs.n = observe(t, rb, TX.obs.data, 0.3, 1.0, 5);
        send(1075, 1, t); send(1095, 1, t); send(1125, 0, t);
        rover_epoch(env, t, rr, 0.4, REFLECTED);
        if (!OUT[0]) { printf("%s\n", E.diag); continue; }
        sol++;
        if (miss(pr, rr) > worst) worst = miss(pr, rr);
    }
    printf("%d/30 posisi, galat terbesar %.1f m; %s\n", sol, worst, E.diag);
    CHECK(sol == 30 && worst < 15, "di antara gedung: sinyal pantulan dibuang");
    rover_epoch(env, t, rr, 1.0, FEW);
    CHECK(OUT[0] == 0 && strstr(E.diag, "too few"), "satelit terlalu sedikit untuk diperiksa: tidak disebut terkoreksi");
    printf("%s\n", E.diag);
    rover_epoch(env, t, rr, 1.0, NO_RANGE);
    CHECK(OUT[0] == 0 && strstr(E.diag, "range 0") && strchr(E.diag, ';'), "tanpa pseudorange: diagnosa menyebut range 0");
    printf("%s\n", E.diag);

    /* Mulai baru tanpa satu pun pesan ephemeris dari caster: orbit berkas harian. */
    {
        char path[] = "/tmp/brdcXXXXXX", *paths[1] = {path};
        arr_t files = {1, paths};
        rnxopt_t ro;
        FILE *fp = fdopen(mkstemp(path), "w");
        memset(&ro, 0, sizeof(ro));
        ro.rnxver = 304; ro.navsys = SYS_ALL;
        outrnxnavh(fp, &ro, &N);
        for (i = 0; i < N.n; i++) if (N.eph[i].sat) outrnxnavb(fp, &ro, N.eph + i);
        fclose(fp);

        rtkfree(&E.rtk); free_rtcm(&E.rtcm);
        memset(&E, 0, sizeof(E));
        set_phone_options(&E.opt, 15.0);
        rtkinit(&E.rtk, &E.opt); init_rtcm(&E.rtcm); strinit(&E.base); E.open = 1;
        for (worst = sol = 0, i = ep; ep < i + 20; ep++) {
            t = timeadd(t0, ep);
            TX.time = t;
            TX.obs.n = observe(t, rb, TX.obs.data, 0.3, 1.0, 5);
            send(1006, 0, t); send(1075, 1, t); send(1095, 1, t); send(1125, 0, t);
            if (ep == i) {
                rover_epoch(env, t, rr, 0.1, NORMAL);
                CHECK(OUT[0] == 0 && strstr(E.diag, "orbit 0"), "belum ada orbit sama sekali");
                CHECK(JFN(loadOrbits)(env, NULL, (jobjectArray)&files) == 79, "berkas harian terbaca");
            }
            rover_epoch(env, t, rr, 0.1, NORMAL);
            if (!OUT[0]) { printf("%s\n", E.diag); continue; }
            sol++;
            if (miss(pr, rr) > worst) worst = miss(pr, rr);
        }
        printf("%d/20 posisi, galat terbesar %.1f m; %s\n", sol, worst, E.diag);
        CHECK(sol == 20 && worst < 15, "posisi langsung keluar dengan orbit harian");

        /* Orbit dari caster tidak ditimpa. */
        i = satno(SYS_GPS, 5) - 1;
        E.rtcm.nav.eph[i] = N.eph[i]; E.rtcm.nav.eph[i].iode = 99;
        E.dailyTime.time = 0;
        use_daily_orbits(t);
        CHECK(E.rtcm.nav.eph[i].iode == 99, "orbit caster yang masih baru dipertahankan");
        E.rtcm.nav.eph[i].toe = timeadd(t, -9000);
        E.dailyTime.time = 0;
        use_daily_orbits(t);
        CHECK(E.rtcm.nav.eph[i].iode != 99, "orbit caster yang basi diganti");
        unlink(path);
    }

    /* Olah ulang: orbit baru dikirim pada detik ke-20, tetap dipakai sejak awal. */
    {
        char dir[] = "/tmp/reproXXXXXX", po[64], pb3[64], pbr[64], out[64];
        int count[4] = {0};
        const char *err;
        FILE *fo, *fb, *fr;
        obsd_t o[MAXOBS];
        mkdtemp(dir);
        sprintf(po, "%s/r.obs", dir); sprintf(pb3, "%s/b.rtcm3", dir);
        sprintf(pbr, "%s/b.obs", dir); sprintf(out, "%s/o.csv", dir);
        fo = rnx_open(po, rr); fb = fopen(pb3, "wb"); fr = rnx_open(pbr, rb);
        for (ep = 0; ep < 40; ep++) {
            const int types[] = {1006, 1075, 1095, 1125};
            t = timeadd(t0, ep);
            TX.time = t;
            TX.obs.n = observe(t, rb, TX.obs.data, 0.3, 1.0, 5);
            rnx_epoch(fr, t, TX.obs.data, TX.obs.n);
            for (i = 0; i < 4; i++) {
                gen_rtcm3(&TX, types[i], 0, i == 1 || i == 2);
                fwrite(TX.buff, 1, TX.nbyte, fb);
            }
            for (i = 1; ep == 20 && i <= MAXSAT; i++) if (N.eph[i - 1].sat) {
                int s = satsys(i, NULL);
                TX.ephsat = i; TX.ephset = 0;
                gen_rtcm3(&TX, s == SYS_GPS ? 1019 : s == SYS_GAL ? 1046 : 1042, 0, 0);
                fwrite(TX.buff, 1, TX.nbyte, fb);
            }
            i = observe(t, rr, o, 5.0, 0.1, 10);
            rnx_epoch(fo, t, o, i);
        }
        fclose(fo); fclose(fb); fclose(fr);
        rtkfree(&E.rtk); free_rtcm(&E.rtcm);

        err = reprocess(po, pb3, out, 15.0, count);
        i = csv_check(out, pr, rr, &worst);
        printf("%s: %d epoch, %d posisi, galat terbesar %.1f m\n", err ? err : "ok", count[0], i, worst);
        CHECK(!err && count[0] == 40 && i >= 39 && worst < 15, "olah ulang dengan rekaman RTCM3");
        CHECK(!E.open && !DAILY.n, "mesin kembali kosong");

        /* Base RINEX tidak membawa orbit: dari berkas harian. */
        DAILY.eph = malloc(sizeof(eph_t) * N.n); DAILY.n = DAILY.nmax = N.n;
        memcpy(DAILY.eph, N.eph, sizeof(eph_t) * N.n);
        err = reprocess(po, pbr, out, 15.0, count);
        i = csv_check(out, pr, rr, &worst);
        printf("%s: %d posisi, galat terbesar %.1f m\n", err ? err : "ok", i, worst);
        CHECK(!err && i >= 39 && worst < 15, "olah ulang dengan base RINEX");
        err = reprocess(po, "/tmp/tidak-ada", out, 15.0, count);
        CHECK(err && strstr(err, "base file") && access(out, F_OK), "base tak terbaca: alasan jelas, tanpa berkas hasil");
        CANCEL = 1;
        err = reprocess(po, pb3, out, 15.0, count);
        CHECK(err && !strcmp(err, "Cancelled") && access(out, F_OK), "dibatalkan: tanpa berkas hasil");
        CANCEL = 0;
        unlink(po); unlink(pb3); unlink(pbr); rmdir(dir);
    }
    return bad;
}
