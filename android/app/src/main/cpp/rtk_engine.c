/*
 * Mesin RTK Phone RTK (SPEC.md) di atas RTKLIB demo5 (rtklib/, tidak diubah).
 *
 * - Base: stream NTRIP client RTKLIB (stream.c) → input_rtcm3 → obs base,
 *   ephemeris (1019/1020/1042/1046) dan posisi stasiun (1005/1006).
 * - Rover: observasi HP per epoch dikirim dari Kotlin (RtkNative.processEpoch)
 *   → obsd_t → rtkpos (kinematik) → solusi.
 * - GGA rover dikirim ke caster tiap 10 s (mountpoint VRS/MAX/iMAX).
 *
 * Satu engine global; semua pemanggilan JNI dari satu thread Kotlin
 * (RtkWorker), dijaga mutex untuk aman.
 */
#include <jni.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include "rtklib/rtklib.h"
#include "nlos_screen.h"

#define GGA_INTERVAL 10.0
#define GGA_MOVE 2000.0          /* m, posisi yang dikirim ke caster baru diganti sejauh ini */
#define STATION_LOCK 15.0        /* s diam sebelum pindah stasiun; < maxtdiff agar posisi tidak putus */
#ifndef FILTER_MAX_OFF
#define FILTER_MAX_OFF 20.0      /* m, beda solusi RTK - DGNSS yang wajar */
#endif
#ifndef FILTER_OFF_EPOCHS
#define FILTER_OFF_EPOCHS 5      /* epoch berturut-turut berbeda -> filter dimulai lagi */
#endif
/*
 * m, galat Float/DGPS HP yang tidak dilihat filter. Filter menganggap gangguan
 * pseudorange acak sehingga sd-nya mengecil bersama waktu (0,7 m setelah 3
 * menit), padahal pantulan dan bias fase menetap. Terukur pada rekaman Xiaomi
 * 14T Pro di antara gedung: galat tengah 3,1 m berapa pun sd-nya; dengan 3 m
 * ini 61 % posisi ada di dalam akurasinya (sebelumnya 18 %).
 */
#define PHONE_ERROR 3.0
#define FLOAT_HOLD 10.0          /* s, Float bertahan saat carrier phase sesaat < 4 */
#define DAILY_EVERY 60.0         /* s antar pengisian orbit dari berkas harian */
#define BASE_POS_WAIT 60.0       /* s menunggu posisi stasiun base yang baru */

typedef struct {
    int open;
    rtk_t rtk;
    rtcm_t rtcm;
    stream_t base;
    prcopt_t opt;
    obsd_t baseobs[MAXOBS];
    int nbase;
    int obsStaid;               /* ID stasiun pengirim observasi base */
    double obsHeard;            /* s, terakhir stasiun itu terdengar */
    char basePath[1024];        /* berkas rekaman byte RTCM3; kosong = tidak direkam */
    FILE *baseFile;
    int nextStaid;              /* stasiun lain yang posisinya sudah diketahui */
    double nextPos[3];
    int posStaid;               /* ID stasiun pengirim posisi base */
    int waitPos;                /* stasiun berganti, posisinya belum datang */
    double waitSince;
    int sendgga;
    gtime_t lastgga;
    int hasApprox;              /* posisi kasar HP (GPS biasa) tersedia */
    double approx[3];           /* ECEF (m), dipakai GGA sebelum ada solusi */
    double ggapos[3];           /* ECEF (m), posisi terakhir yang dikirim ke caster */
    long long bytes;
    long long bytesWindow;      /* byte sejak cek laju terakhir */
    gtime_t rateTime;
    double bps;
    gtime_t msgtime[400];       /* waktu terakhir tiap jenis pesan (indeks nmsg3) */
    uint32_t msgcount[400];
    int reflected;              /* sinyal pantulan yang dibuang; -1 = tak dinilai */
    double dgnss[3];            /* posisi DGNSS dari penyaring (ECEF) */
    gtime_t dgnssTime;
    gtime_t dailyTime;          /* terakhir orbit harian dipakai mengisi */
    int off;                    /* epoch berturut-turut solusi RTK jauh dari dgnss */
    gtime_t floatTime;          /* terakhir kali solusi Float/Fix */
    char err[256];
    const char *reason;         /* alasan mesin menolak solusi RTKLIB */
    char diag[256];             /* kenapa epoch terakhir (tidak) punya posisi */
} engine_t;

static engine_t E;

/* Orbit dari berkas harian (RINEX); bertahan melewati open/close. */
static nav_t DAILY;

/* Callback UI yang wajib disediakan aplikasi RTKLIB (postpos/convrnx). */
int showmsg(const char *format, ...) { return 0; }
void settspan(gtime_t ts, gtime_t te) {}
void settime(gtime_t time) {}
static pthread_mutex_t LOCK = PTHREAD_MUTEX_INITIALIZER;

static void set_phone_options(prcopt_t *o, double elmaskDeg) {
    *o = prcopt_default;
    o->mode = PMODE_KINEMA;
    o->nf = 3;                       /* L1 + L2 + L5: L5/E5a/B2a = indeks 2 */
    o->navsys = SYS_GPS | SYS_GAL | SYS_CMP | SYS_QZS; /* GLONASS: bias antar-frekuensi HP */
    o->elmin = elmaskDeg * D2R;
    o->sateph = EPHOPT_BRDC;
    o->modear = ARMODE_CONT;
    o->glomodear = 0;
    o->bdsmodear = 1;
    o->arfilter = 1;
    o->minfix = 10;
    o->maxout = 20;
    o->ionoopt = IONOOPT_BRDC;
    o->tropopt = TROPOPT_SAAS;
    o->dynamics = 1;                 /* tanpa ini posisi dimulai lagi tiap detik */
    o->refpos = POSOPT_RTCM;
    o->maxtdiff = 30.0;
    /* Pseudorange HP jauh lebih kasar dari receiver geodetik. */
    o->eratio[0] = o->eratio[1] = o->eratio[2] = 500.0;
    o->err[1] = 0.01;
    o->err[2] = 0.01;
    o->thresar[0] = 3.0;
}

static int rtcm_type(int index) {
    if (index >= 1 && index <= 299) return index + 1000;
    if (index >= 300 && index <= 329) return index - 300 + 4070;
    return 0;
}

/*
 * RTKLIB memasangkan satelit rover-base dengan menelusuri dua daftar yang
 * harus urut nomor satelit; Android mengirim tanpa urutan. Tanpa ini hampir
 * semua satelit tidak terpasang dan posisi tidak keluar.
 */
static int by_sat(const void *a, const void *b) {
    return (int)((const obsd_t *)a)->sat - (int)((const obsd_t *)b)->sat;
}

/*
 * Isi satelit yang orbitnya belum datang dari caster, atau sudah > 2 jam,
 * dengan orbit berkas harian yang terdekat waktunya. Caster tetap utama.
 */
static void use_daily_orbits(gtime_t t) {
    static int best[MAXSAT];
    int i;
    if (!DAILY.n || (E.dailyTime.time && fabs(timediff(t, E.dailyTime)) < DAILY_EVERY)) return;
    E.dailyTime = t;
    for (i = 0; i < MAXSAT; i++) best[i] = -1;
    for (i = 0; i < DAILY.n; i++) {
        const eph_t *e = DAILY.eph + i;
        int s = e->sat - 1, sys = satsys(e->sat, NULL);
        double dt = timediff(e->toe, t);
        if (!(sys & E.opt.navsys) || fabs(dt) > MAXDTOE) continue;
        if (sys == SYS_GAL && ((e->code & (1 << 8)) || dt >= 0.0)) continue; /* I/NAV, seperti 1046 */
        if (best[s] < 0 || fabs(dt) < fabs(timediff(DAILY.eph[best[s]].toe, t))) best[s] = i;
    }
    for (i = 0; i < MAXSAT; i++) {
        eph_t *e = E.rtcm.nav.eph + i;
        if (best[i] < 0 || (e->sat && fabs(timediff(e->toe, t)) <= MAXDTOE)) continue;
        *e = DAILY.eph[best[i]];
    }
}

/* Penyaring pantulan; posisi sebelumnya dipakai bila umurnya < 30 s. */
static void screen_reflections(obsd_t *obs, int n, gtime_t t) {
    E.reflected = -1;
    if (E.nbase <= 0 || fabs(timediff(t, E.baseobs[0].time)) > E.opt.maxtdiff) return;
    if (E.dgnssTime.time && fabs(timediff(t, E.dgnssTime)) > 30.0) memset(E.dgnss, 0, sizeof(E.dgnss));
    E.reflected = nlos_screen(obs, n, E.baseobs, E.nbase, &E.rtcm.nav, E.rtk.rb, &E.opt, E.dgnss);
    if (E.reflected >= 0) E.dgnssTime = t;
}

/* Buang semua ambiguitas & posisi filter, posisi base dipertahankan. */
static void reset_filter(void) {
    double rb[6];
    memcpy(rb, E.rtk.rb, sizeof(rb));
    rtkfree(&E.rtk);
    rtkinit(&E.rtk, &E.opt);
    memcpy(E.rtk.rb, rb, sizeof(rb));
}

/* Posisi stasiun base; berbeda dari yang dipakai = filter mulai dari awal. */
static void set_base_position(int staid, const double *pos) {
    double d[3];
    int j, known = norm(E.rtk.rb, 3) > 0.0;
    for (j = 0; j < 3; j++) d[j] = pos[j] - E.rtk.rb[j];
    for (j = 0; j < 3; j++) E.rtk.rb[j] = pos[j];
    for (j = 3; j < 6; j++) E.rtk.rb[j] = 0.0;
    if (E.waitPos || (known && norm(d, 3) > 1.0)) {
        reset_filter();
        E.nbase = 0; /* observasi terakhir milik stasiun lama */
    }
    E.posStaid = staid;
    E.waitPos = 0;
}

/*
 * Satu pesan RTCM selesai di-decode ([ret] = input_rtcm3, [now] detik).
 * Mountpoint "nearest"/VRS bisa berganti stasiun di tengah aliran, kadang
 * bolak-balik. Stasiun yang dipakai dipertahankan sampai diam STATION_LOCK;
 * setelah itu observasi stasiun baru ditahan sampai posisinya diketahui, lalu
 * filter mulai dari awal.
 */
static void base_message(int ret, double now) {
    int j, staid = E.rtcm.staid;
    int other = staid && E.obsStaid && staid != E.obsStaid;
    int locked = other && now - E.obsHeard < STATION_LOCK;
    if (ret == 1 && E.rtcm.obsflag) {
        int nb = E.rtcm.obs.n < MAXOBS ? E.rtcm.obs.n : MAXOBS;
        E.rtcm.obsflag = 0;
        if (locked) return;
        if (other && staid != E.posStaid) {
            if (staid == E.nextStaid) {
                set_base_position(staid, E.nextPos);
            } else {
                E.waitPos = 1;
                E.waitSince = now;
            }
        }
        if (staid) E.obsStaid = staid;
        E.obsHeard = now;
        if (E.waitPos && now - E.waitSince < BASE_POS_WAIT) {
            E.nbase = 0;
            return;
        }
        E.waitPos = 0;
        for (j = 0; j < nb; j++) {
            E.baseobs[j] = E.rtcm.obs.data[j];
            E.baseobs[j].rcv = 2;
        }
        qsort(E.baseobs, nb, sizeof(obsd_t), by_sat);
        E.nbase = nb;
    } else if (ret == 5 && norm(E.rtcm.sta.pos, 3) > 0.0) {
        int type = getbitu(E.rtcm.buff, 24, 12);
        /* Posisi stasiun 1005/1006 = ARP (standar RTCM) → dipakai langsung
         * sebagai posisi base. */
        if (type != 1005 && type != 1006) return; /* 1008/1033: antena saja */
        if (locked) {
            E.nextStaid = staid;
            matcpy(E.nextPos, E.rtcm.sta.pos, 3, 1);
            return;
        }
        set_base_position(staid, E.rtcm.sta.pos);
    }
}

/* Rekam koreksi apa adanya (RTCM3) untuk diolah ulang; dibuka saat ada data. */
static void record_base(const uint8_t *buff, int n) {
    if (!E.basePath[0]) return;
    if (!E.baseFile && !(E.baseFile = fopen(E.basePath, "ab"))) {
        E.basePath[0] = 0;
        return;
    }
    fwrite(buff, 1, n, E.baseFile);
    fflush(E.baseFile); /* ~1 kB/s; app bisa dimatikan kapan saja */
}

static void set_base_file(const char *path) {
    if (E.baseFile) fclose(E.baseFile);
    E.baseFile = NULL;
    snprintf(E.basePath, sizeof(E.basePath), "%s", path);
}

/* Baca semua byte NTRIP yang tersedia dan decode RTCM3. */
static void poll_base(void) {
    uint8_t buff[4096];
    int n, i, ret;
    gtime_t now = utc2gpst(timeget());

    while ((n = strread(&E.base, buff, sizeof(buff))) > 0) {
        E.bytes += n;
        E.bytesWindow += n;
        record_base(buff, n);
        for (i = 0; i < n; i++) {
            ret = input_rtcm3(&E.rtcm, buff[i]);
            base_message(ret, (double)now.time);
        }
    }
    for (i = 0; i < 400; i++) {
        if (E.rtcm.nmsg3[i] != E.msgcount[i]) {
            E.msgcount[i] = E.rtcm.nmsg3[i];
            E.msgtime[i] = now;
        }
    }
    if (E.rateTime.time == 0) E.rateTime = now;
    {
        double dt = timediff(now, E.rateTime);
        if (dt >= 2.0) {
            E.bps = E.bytesWindow / dt;
            E.bytesWindow = 0;
            E.rateTime = now;
        }
    }
}

/*
 * Mountpoint ber-GGA (InaCORS: Nearest/VRS/MAX/iMAX) baru mengirim data setelah
 * menerima posisi rover. Solusi RTKLIB sendiri butuh ephemeris dari caster itu,
 * jadi sebelum ada solusi dipakai posisi GPS HP; kalau tidak, keduanya saling
 * menunggu sampai timeout. GGA dikirim segera setelah tersambung (juga setelah
 * sambung ulang), lalu tiap GGA_INTERVAL. Posisinya baru diganti setelah pindah
 * GGA_MOVE: posisi yang goyang membuat caster berganti stasiun.
 */
static void freeze_gga(double *rr) {
    double d[3];
    int j;
    for (j = 0; j < 3; j++) d[j] = rr[j] - E.ggapos[j];
    if (norm(d, 3) > GGA_MOVE) matcpy(E.ggapos, rr, 3, 1);
    matcpy(rr, E.ggapos, 3, 1);
}

static void send_gga(void) {
    gtime_t now = utc2gpst(timeget());
    uint8_t buff[1024];
    sol_t sol = E.rtk.sol;
    int n;
    if (!E.sendgga) return;
    if (strstat(&E.base, NULL) < 2) { /* belum tersambung / menunggu jawaban */
        E.lastgga.time = 0;
        return;
    }
    if (E.lastgga.time && timediff(now, E.lastgga) < GGA_INTERVAL) return;
    if (sol.stat == SOLQ_NONE) {
        int j;
        if (!E.hasApprox) return;
        memset(&sol, 0, sizeof(sol));
        sol.stat = SOLQ_SINGLE;
        sol.time = now;
        sol.ns = 8;
        for (j = 0; j < 3; j++) sol.rr[j] = E.approx[j];
    }
    freeze_gga(sol.rr);
    n = outnmea_gga(buff, &sol);
    if (strwrite(&E.base, buff, n) > 0) E.lastgga = now; /* gagal: coba lagi */
}

/*
 * Ringkasan satu epoch untuk menelusuri "tidak ada solusi": dari satelit HP
 * ber-pseudorange, berapa yang punya orbit dan juga terlihat oleh base.
 */
static void diagnose(const obsd_t *obs, int nu) {
    int i, j, f, range = 0, phase = 0, orbit = 0, common = 0, n;
    char *msg = E.rtk.errbuf, *last = msg, *p;
    double age = E.nbase > 0 && nu > 0 ? timediff(obs[0].time, E.baseobs[0].time) : 0.0;
    for (i = 0; i < nu; i++) {
        double rs[6], dts[2], var, hasP = 0, hasL = 0;
        int svh, ok;
        for (f = 0; f < NFREQ; f++) {
            if (obs[i].P[f] != 0.0) hasP = 1;
            if (obs[i].L[f] != 0.0) hasL = 1;
        }
        if (!hasP || !(satsys(obs[i].sat, NULL) & E.opt.navsys)) continue;
        range++;
        if (hasL) phase++;
        ok = satpos(obs[i].time, obs[i].time, obs[i].sat, E.opt.sateph, &E.rtcm.nav,
                    rs, dts, &var, &svh) && !satexclude(obs[i].sat, var, svh, &E.opt);
        if (!ok) continue;
        orbit++;
        for (j = 0; j < E.nbase; j++) if (E.baseobs[j].sat == obs[i].sat) { common++; break; }
    }
    n = snprintf(E.diag, sizeof(E.diag), "sats %d, range %d, carrier %d, orbit %d, in base %d, reflected %d, base age %.1f s",
                 nu, range, phase, orbit, common, E.reflected, age);
    if (E.rtk.sol.stat != SOLQ_NONE) return;
    /* baris terakhir errbuf = alasan gagal (tanpa jam di depannya) */
    for (p = msg; *p; p++) if (*p == '\n' && p[1]) last = p + 1;
    if ((p = strchr(last, ' '))) last = p + 1;
    if (E.reason) last = (char *)E.reason;
    snprintf(E.diag + n, sizeof(E.diag) - n, "; %.120s", *last ? last : "no reason given");
    if ((p = strchr(E.diag, '\n'))) *p = 0;
}

/* Mulai filter dari posisi DGNSS yang sudah disaring. */
static void seed_filter(void) {
    int i, nx;
    reset_filter();
    nx = E.rtk.nx;
    for (i = 0; i < 9; i++) {
        E.rtk.x[i] = i < 3 ? E.dgnss[i] : 1e-6;
        E.rtk.P[i + i * nx] = 100.0;
    }
}

/*
 * Solusi RTK hanya dipakai bila satelitnya cukup untuk mengenali pantulan dan
 * hasilnya cocok dengan DGNSS yang disaring. Filter yang tersesat dimulai lagi.
 */
static void check_solution(gtime_t t) {
    sol_t *sol = &E.rtk.sol;
    double d[3];
    int j;
    if (sol->stat == SOLQ_NONE) return;
    if (E.reflected < 0) {
        sol->stat = SOLQ_NONE;
        E.reason = "too few satellites in common with the base to check for reflections";
        return;
    }
    for (j = 0; j < 3; j++) d[j] = sol->rr[j] - E.dgnss[j];
    /* Satu epoch beda = DGNSS-nya yang meleset; beda terus = filternya. */
    if (norm(d, 3) <= FILTER_MAX_OFF) {
        E.off = 0;
        for (j = 0; j < 3; j++) E.dgnss[j] = sol->rr[j];
    } else if (++E.off >= FILTER_OFF_EPOCHS) {
        E.off = 0;
        seed_filter();
        sol->stat = SOLQ_NONE;
        E.reason = "filter restarted, it drifted away from the satellites";
        return;
    }
    if (sol->stat == SOLQ_FIX || sol->stat == SOLQ_FLOAT) E.floatTime = t;
    else if (sol->stat == SOLQ_DGPS && E.floatTime.time && timediff(t, E.floatTime) <= FLOAT_HOLD)
        sol->stat = SOLQ_FLOAT;
}

/* Gabungkan PHONE_ERROR ke sd [out] (4 n, 5 e, 6 u). Fix memakai sd mesin. */
static void add_phone_error(double *out) {
    const double h = PHONE_ERROR * PHONE_ERROR / 2.0; /* dibagi utara dan timur */
    if (out[0] == SOLQ_NONE || out[0] == SOLQ_FIX) return;
    out[4] = sqrt(out[4] * out[4] + h);
    out[5] = sqrt(out[5] * out[5] + h);
    out[6] = sqrt(out[6] * out[6] + 2.0 * h);
}

/*
 * Satu epoch rover ([nobs] satelit, belum urut; larik muat MAXOBS * 2) terhadap
 * base yang tersimpan. [out] = double[16], lihat processEpoch.
 */
static void solve_epoch(obsd_t *obs, int nobs, gtime_t t, double *out) {
    int j;
    qsort(obs, nobs, sizeof(obsd_t), by_sat);
    use_daily_orbits(t);
    if (nobs > 0) screen_reflections(obs, nobs, t);
    /* base: epoch terbaru (umur dicek RTKLIB lewat maxtdiff) */
    for (j = 0; j < E.nbase && nobs < MAXOBS * 2; j++) obs[nobs++] = E.baseobs[j];

    if (nobs > 0) {
        int nu = nobs;
        while (nu > 0 && obs[nu - 1].rcv == 2) nu--;
        E.rtk.neb = 0;
        E.rtk.errbuf[0] = 0;
        E.reason = NULL;
        if (E.reflected >= 0 && norm(E.rtk.x, 3) <= 0.0) seed_filter();
        rtkpos(&E.rtk, obs, nobs, &E.rtcm.nav);
        E.rtk.errbuf[E.rtk.neb < MAXERRMSG ? E.rtk.neb : MAXERRMSG - 1] = 0;
        check_solution(t);
        diagnose(obs, nu);
        send_gga();
    }
    if (E.rtk.sol.stat != SOLQ_NONE) {
        double pos[3], P3[9], Q[9], azel[MAXSAT * 2], dop[4];
        int ns = 0;
        ecef2pos(E.rtk.sol.rr, pos);
        P3[0] = E.rtk.sol.qr[0]; P3[4] = E.rtk.sol.qr[1]; P3[8] = E.rtk.sol.qr[2];
        P3[1] = P3[3] = E.rtk.sol.qr[3];
        P3[5] = P3[7] = E.rtk.sol.qr[4];
        P3[2] = P3[6] = E.rtk.sol.qr[5];
        covenu(pos, P3, Q);
        for (j = 0; j < MAXSAT; j++) {
            if (!E.rtk.ssat[j].vs) continue;
            azel[ns * 2] = E.rtk.ssat[j].azel[0];
            azel[ns * 2 + 1] = E.rtk.ssat[j].azel[1];
            ns++;
        }
        dops(ns, azel, E.opt.elmin, dop);
        out[0] = E.rtk.sol.stat;
        out[1] = pos[0] * R2D;
        out[2] = pos[1] * R2D;
        out[3] = pos[2];
        out[4] = Q[4] > 0 ? sqrt(Q[4]) : 0; /* n */
        out[5] = Q[0] > 0 ? sqrt(Q[0]) : 0; /* e */
        out[6] = Q[8] > 0 ? sqrt(Q[8]) : 0; /* u */
        add_phone_error(out);
        out[7] = E.rtk.sol.ns;
        out[8] = E.rtk.sol.age;
        out[9] = E.rtk.sol.ratio;
        out[10] = dop[0]; out[11] = dop[1]; out[12] = dop[2]; out[13] = dop[3];
        if (norm(E.rtk.rb, 3) > 0) {
            double d[3];
            for (j = 0; j < 3; j++) d[j] = E.rtk.sol.rr[j] - E.rtk.rb[j];
            out[14] = norm(d, 3);
        }
        out[15] = E.nbase;
    }
}

/* ---- Olah ulang rekaman -------------------------------------------------- */

static volatile int CANCEL;      /* diminta berhenti */
static volatile int PROGRESS;    /* 0..1000 */

/* Berkas base: RTCM3 (rekaman sendiri) atau RINEX observasi. */
typedef struct {
    FILE *fp;
    int rinex;
    rnxctr_t rnx;
} basefile_t;

static int open_base_file(basefile_t *b, const char *path) {
    char head[81] = "";
    double enu[3], pos[3], d[3], rr[3];
    int j;
    memset(b, 0, sizeof(*b));
    if (!(b->fp = fopen(path, "rb"))) return 0;
    head[fread(head, 1, 80, b->fp)] = 0;
    rewind(b->fp);
    if (!strstr(head, "RINEX VERSION")) return 1;
    b->rinex = 1;
    if (!init_rnxctr(&b->rnx)) return 0;
    if (!open_rnxctr(&b->rnx, b->fp) || b->rnx.type != 'O' || norm(b->rnx.sta.pos, 3) <= 0.0) return 0;
    /* posisi di header = marker; tambah offset antena seperti ARP di RTCM 1005 */
    for (j = 0; j < 3; j++) enu[j] = b->rnx.sta.deltype ? 0.0 : b->rnx.sta.del[j];
    ecef2pos(b->rnx.sta.pos, pos);
    enu2ecef(pos, enu, d);
    for (j = 0; j < 3; j++) rr[j] = b->rnx.sta.pos[j] + (b->rnx.sta.deltype ? b->rnx.sta.del[j] : d[j]);
    set_base_position(0, rr);
    return 1;
}

static void close_base_file(basefile_t *b) {
    if (b->rinex) free_rnxctr(&b->rnx);
    if (b->fp) fclose(b->fp);
}

/* Baca satu byte/epoch base. Return hasil input_rtcm3 (1 = observasi), -2 = habis. */
static int next_base(basefile_t *b) {
    int c, ret, j;
    if (!b->rinex) {
        if ((c = fgetc(b->fp)) == EOF) return -2;
        ret = input_rtcm3(&E.rtcm, (uint8_t)c);
        base_message(ret, (double)E.rtcm.time.time);
        return ret;
    }
    if ((ret = input_rnxctr(&b->rnx, b->fp)) != 1) return ret;
    for (j = 0; j < b->rnx.obs.n; j++) {
        E.baseobs[j] = b->rnx.obs.data[j];
        E.baseobs[j].rcv = 2;
    }
    qsort(E.baseobs, j, sizeof(obsd_t), by_sat);
    E.nbase = j;
    return 1;
}

/*
 * Baca seluruh rekaman sekali dulu: orbit yang baru datang di tengah sesi dan
 * posisi stasiun pertama dipakai sejak epoch pertama.
 */
static void scan_base(basefile_t *b, gtime_t t0) {
    double first[3] = {0};
    int staid = 0, ret;
    if (b->rinex) return;
    while (!CANCEL && (ret = next_base(b)) != -2) {
        if (ret == 2 && satsys(E.rtcm.ephsat, NULL) != SYS_GLO && E.rtcm.ephsat > 0) {
            const eph_t *e = E.rtcm.nav.eph + E.rtcm.ephsat - 1 + (E.rtcm.ephset ? MAXSAT : 0);
            if (DAILY.n >= DAILY.nmax) {
                int nmax = DAILY.nmax + 1024;
                eph_t *p = (eph_t *)realloc(DAILY.eph, sizeof(eph_t) * nmax);
                if (!p) return;
                DAILY.eph = p;
                DAILY.nmax = nmax;
            }
            if (e->sat) DAILY.eph[DAILY.n++] = *e;
        }
        if (norm(first, 3) <= 0.0 && norm(E.rtk.rb, 3) > 0.0) {
            matcpy(first, E.rtk.rb, 3, 1);
            staid = E.posStaid;
        }
    }
    rewind(b->fp);
    free_rtcm(&E.rtcm);
    init_rtcm(&E.rtcm);
    E.rtcm.time = t0;
    E.nbase = E.obsStaid = E.nextStaid = E.waitPos = 0;
    memset(E.rtk.rb, 0, sizeof(E.rtk.rb));
    if (norm(first, 3) > 0.0) set_base_position(staid, first);
}

static void swap_base(obsd_t *o, int *n) {
    int i, m = E.nbase > *n ? E.nbase : *n;
    for (i = 0; i < m; i++) {
        obsd_t x = o[i];
        o[i] = E.baseobs[i];
        E.baseobs[i] = x;
    }
    i = *n;
    *n = E.nbase;
    E.nbase = i;
}

/*
 * Olah [obsPath] terhadap [basePath], tulis posisi per epoch ke [outPath] (CSV,
 * waktu UTC). [count]: 0 epoch, 1 Fix, 2 Float, 3 DGPS. Return NULL atau alasan
 * gagal.
 */
static const char *reprocess(const char *obsPath, const char *basePath, const char *outPath,
                             double elmaskDeg, int *count) {
    static const char *QUALITY[] = {"", "fix", "float", "", "dgps"};
    const char *fail = NULL;
    rnxctr_t rov;
    basefile_t base;
    obsd_t *obs = (obsd_t *)calloc(MAXOBS * 2, sizeof(obsd_t));
    FILE *fr = fopen(obsPath, "rb"), *fo = NULL;
    long size = 1;
    int ret = 0, done = 0, j, nprev = 0;
    obsd_t *prev = (obsd_t *)calloc(MAXOBS, sizeof(obsd_t)); /* epoch base sebelumnya */
    double prevRb[3] = {0};
    gtime_t heard = {0};

    memset(&E, 0, sizeof(E));
    memset(&base, 0, sizeof(base));
    memset(&rov, 0, sizeof(rov));
    set_phone_options(&E.opt, elmaskDeg);
    rtkinit(&E.rtk, &E.opt);
    init_rtcm(&E.rtcm);
    strinit(&E.base);
    init_rnxctr(&rov);
    if (fr) {
        fseek(fr, 0, SEEK_END);
        size = ftell(fr) + 1;
        rewind(fr);
    }
    if (!obs || !prev || !fr || !open_rnxctr(&rov, fr) || rov.type != 'O') {
        fail = "The recording could not be read";
    } else {
        while ((ret = input_rnxctr(&rov, fr)) == 0) ;
        if (ret != 1) fail = "The recording has no satellite data";
    }
    E.rtcm.time = rov.time;
    if (!fail && !open_base_file(&base, basePath)) fail = "The base file could not be read";
    if (!fail) scan_base(&base, rov.time);
    if (!fail && norm(E.rtk.rb, 3) <= 0.0) fail = "The base file has no station position";
    if (!fail && !(fo = fopen(outPath, "w"))) fail = "The result could not be saved";
    if (fo) fprintf(fo, "time_utc,latitude,longitude,ellipsoid_height_m,quality,sd_north_m,"
                        "sd_east_m,sd_up_m,satellites,correction_age_s,baseline_m\n");
    while (!fail && !CANCEL && ret != -2) {
        double out[16] = {0}, ep[6];
        gtime_t t = rov.time;
        if (ret == 1) {
            int ahead, r;
            /* [heard] = observasi terakhir, juga dari stasiun yang ditahan: jangan
             * membaca jauh ke depan hanya karena stasiun berganti */
            while (!done && timediff(heard, t) < -0.5) {
                if (E.nbase > 0) {
                    memcpy(prev, E.baseobs, sizeof(E.baseobs));
                    nprev = E.nbase;
                    matcpy(prevRb, E.rtk.rb, 3, 1);
                }
                r = next_base(&base);
                done = r == -2;
                if (r == 1) heard = base.rinex ? base.rnx.time : E.rtcm.time;
            }
            /* jeda koreksi: epoch sebelum jeda bisa lebih dekat waktunya */
            ahead = nprev > 0 && E.nbase > 0 && !memcmp(prevRb, E.rtk.rb, sizeof(prevRb)) &&
                    fabs(timediff(prev[0].time, t)) < fabs(timediff(E.baseobs[0].time, t));
            if (ahead) swap_base(prev, &nprev);
            for (j = 0; j < rov.obs.n; j++) {
                obs[j] = rov.obs.data[j];
                obs[j].rcv = 1;
            }
            solve_epoch(obs, rov.obs.n, t, out);
            if (ahead) swap_base(prev, &nprev);
            count[0]++;
            if (out[0] == SOLQ_FIX) count[1]++;
            if (out[0] == SOLQ_FLOAT) count[2]++;
            if (out[0] == SOLQ_DGPS) count[3]++;
            if (out[0] == SOLQ_FIX || out[0] == SOLQ_FLOAT || out[0] == SOLQ_DGPS) {
                time2epoch(gpst2utc(t), ep);
                fprintf(fo, "%04.0f-%02.0f-%02.0fT%02.0f:%02.0f:%06.3fZ,%.9f,%.9f,%.3f,%s,%.3f,%.3f,%.3f,%d,%.1f,%.1f\n",
                        ep[0], ep[1], ep[2], ep[3], ep[4], floor(ep[5] * 1000) / 1000, out[1], out[2], out[3],
                        QUALITY[(int)out[0]], out[4], out[5], out[6], (int)out[7], out[8], out[14]);
            }
        }
        PROGRESS = (int)(1000.0 * ftell(fr) / size);
        ret = input_rnxctr(&rov, fr);
    }
    if (CANCEL) fail = "Cancelled";
    if (fo) fclose(fo);
    if (fail) remove(outPath); /* juga hasil lama: jangan dikira hasil ini */
    if (fr) fclose(fr);
    close_base_file(&base);
    free_rnxctr(&rov);
    free(obs);
    free(prev);
    rtkfree(&E.rtk);
    free_rtcm(&E.rtcm);
    freenav(&DAILY, 0xFF);
    memset(&E, 0, sizeof(E));
    return fail;
}

/* ---- JNI: io.github.sandirizqi.terestria.rawgnss.RtkNative ---------------- */

#define JFN(name) Java_io_github_sandirizqi_terestria_rawgnss_RtkNative_##name

JNIEXPORT jstring JNICALL JFN(version)(JNIEnv *env, jclass cls) {
    char v[64];
    snprintf(v, sizeof(v), "RTKLIB %s %s", VER_RTKLIB, PATCH_LEVEL);
    return (*env)->NewStringUTF(env, v);
}

/** path NTRIP RTKLIB: "user:pass@host:port/mountpoint" (kosong = tanpa base). */
JNIEXPORT jboolean JNICALL JFN(open)(JNIEnv *env, jclass cls, jstring jpath,
                                     jdouble elmaskDeg, jboolean sendGga) {
    const char *path = (*env)->GetStringUTFChars(env, jpath, NULL);
    int ok = 1;
    pthread_mutex_lock(&LOCK);
    if (E.open) {
        set_base_file("");
        strclose(&E.base);
        rtkfree(&E.rtk);
        free_rtcm(&E.rtcm);
    }
    memset(&E, 0, sizeof(E));
    set_phone_options(&E.opt, elmaskDeg);
    rtkinit(&E.rtk, &E.opt);
    init_rtcm(&E.rtcm);
    strinitcom();
    strinit(&E.base);
    E.sendgga = sendGga ? 1 : 0;
    if (path[0]) {
        strsettimeout(&E.base, 30000, 10000);
        ok = stropen(&E.base, STR_NTRIPCLI, STR_MODE_RW, path);
        if (!ok) snprintf(E.err, sizeof(E.err), "Could not open NTRIP stream");
    }
    E.open = 1;
    pthread_mutex_unlock(&LOCK);
    (*env)->ReleaseStringUTFChars(env, jpath, path);
    return ok ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT void JNICALL JFN(close)(JNIEnv *env, jclass cls) {
    pthread_mutex_lock(&LOCK);
    if (E.open) {
        set_base_file("");
        strclose(&E.base);
        rtkfree(&E.rtk);
        free_rtcm(&E.rtcm);
        E.open = 0;
    }
    pthread_mutex_unlock(&LOCK);
}

/** Rekam byte RTCM3 dari caster ke [jpath] (ditambahkan); kosong = berhenti. */
JNIEXPORT void JNICALL JFN(recordBase)(JNIEnv *env, jclass cls, jstring jpath) {
    const char *path = (*env)->GetStringUTFChars(env, jpath, NULL);
    pthread_mutex_lock(&LOCK);
    if (E.open) set_base_file(path);
    pthread_mutex_unlock(&LOCK);
    (*env)->ReleaseStringUTFChars(env, jpath, path);
}

/** Ganti orbit harian dengan isi berkas RINEX nav [jpaths]. Return jumlahnya. */
JNIEXPORT jint JNICALL JFN(loadOrbits)(JNIEnv *env, jclass cls, jobjectArray jpaths) {
    nav_t nav;
    int i, n = (*env)->GetArrayLength(env, jpaths);
    memset(&nav, 0, sizeof(nav));
    for (i = 0; i < n; i++) {
        jstring j = (jstring)(*env)->GetObjectArrayElement(env, jpaths, i);
        const char *path = (*env)->GetStringUTFChars(env, j, NULL);
        readrnx(path, 1, "", NULL, &nav, NULL);
        (*env)->ReleaseStringUTFChars(env, j, path);
        (*env)->DeleteLocalRef(env, j);
    }
    pthread_mutex_lock(&LOCK);
    freenav(&DAILY, 0xFF);
    DAILY = nav;
    E.dailyTime.time = 0;
    pthread_mutex_unlock(&LOCK);
    return nav.n;
}

/** Posisi GPS HP (derajat, tinggi elipsoid m) untuk GGA sebelum ada solusi. */
JNIEXPORT void JNICALL JFN(setApproxPosition)(JNIEnv *env, jclass cls,
                                              jdouble lat, jdouble lon, jdouble h) {
    double pos[3] = {lat * D2R, lon * D2R, h};
    pthread_mutex_lock(&LOCK);
    pos2ecef(pos, E.approx);
    E.hasApprox = 1;
    pthread_mutex_unlock(&LOCK);
}

/** Poll NTRIP tanpa epoch rover (menjaga koneksi saat belum ada data HP). */
JNIEXPORT void JNICALL JFN(poll)(JNIEnv *env, jclass cls) {
    pthread_mutex_lock(&LOCK);
    if (E.open) {
        poll_base();
        send_gga();
    }
    pthread_mutex_unlock(&LOCK);
}

/*
 * Satu epoch rover. Larik sejajar per sinyal:
 *   sys (char 'G','R','E','C','J','I'), prn, code (RINEX "1C","5Q",…),
 *   P (m, NaN=kosong), L (cycle, NaN), D (Hz), snr (dB-Hz), lli.
 * Return double[16]:
 *   0 stat(SOLQ) 1 lat 2 lon 3 h 4 sdn 5 sde 6 sdu 7 ns 8 age 9 ratio
 *   10 gdop 11 pdop 12 hdop 13 vdop 14 baseline(m) 15 nbase
 */
JNIEXPORT jdoubleArray JNICALL JFN(processEpoch)(JNIEnv *env, jclass cls,
        jint week, jdouble tow, jcharArray jsys, jintArray jprn, jobjectArray jcode,
        jdoubleArray jP, jdoubleArray jL, jdoubleArray jD, jdoubleArray jsnr, jintArray jlli) {
    double out[16];
    obsd_t obs[MAXOBS * 2];
    int n = (*env)->GetArrayLength(env, jprn), i, j, nobs = 0;
    jchar *sys = (*env)->GetCharArrayElements(env, jsys, NULL);
    jint *prn = (*env)->GetIntArrayElements(env, jprn, NULL);
    jdouble *P = (*env)->GetDoubleArrayElements(env, jP, NULL);
    jdouble *L = (*env)->GetDoubleArrayElements(env, jL, NULL);
    jdouble *D = (*env)->GetDoubleArrayElements(env, jD, NULL);
    jdouble *S = (*env)->GetDoubleArrayElements(env, jsnr, NULL);
    jint *lli = (*env)->GetIntArrayElements(env, jlli, NULL);
    gtime_t t = gpst2time(week, tow);

    memset(out, 0, sizeof(out));
    pthread_mutex_lock(&LOCK);
    if (E.open) {
        poll_base();
        memset(obs, 0, sizeof(obs));
        for (i = 0; i < n; i++) {
            int s, sat, idx, k;
            uint8_t code;
            char cs[8] = {0};
            jstring jc = (jstring)(*env)->GetObjectArrayElement(env, jcode, i);
            const char *c = (*env)->GetStringUTFChars(env, jc, NULL);
            strncpy(cs, c, 7);
            (*env)->ReleaseStringUTFChars(env, jc, c);
            (*env)->DeleteLocalRef(env, jc);
            switch (sys[i]) {
                case 'G': s = SYS_GPS; break;
                case 'R': s = SYS_GLO; break;
                case 'E': s = SYS_GAL; break;
                case 'C': s = SYS_CMP; break;
                case 'J': s = SYS_QZS; break;
                case 'I': s = SYS_IRN; break;
                default: continue;
            }
            if (!(sat = satno(s, prn[i]))) continue;
            code = obs2code(cs);
            if ((idx = code2idx(s, code)) < 0 || idx >= NFREQ) continue;
            for (k = 0; k < nobs; k++) if (obs[k].sat == sat) break;
            if (k == nobs) {
                if (nobs >= MAXOBS) continue;
                obs[nobs].time = t;
                obs[nobs].sat = (uint8_t)sat;
                obs[nobs].rcv = 1;
                nobs++;
            }
            obs[k].code[idx] = code;
            obs[k].P[idx] = isnan(P[i]) ? 0.0 : P[i];
            obs[k].L[idx] = isnan(L[i]) ? 0.0 : L[i];
            obs[k].D[idx] = (float)(isnan(D[i]) ? 0.0 : D[i]);
            obs[k].SNR[idx] = (float)S[i];
            obs[k].LLI[idx] = (uint8_t)lli[i];
        }
        solve_epoch(obs, nobs, t, out);
    }
    pthread_mutex_unlock(&LOCK);

    (*env)->ReleaseCharArrayElements(env, jsys, sys, JNI_ABORT);
    (*env)->ReleaseIntArrayElements(env, jprn, prn, JNI_ABORT);
    (*env)->ReleaseDoubleArrayElements(env, jP, P, JNI_ABORT);
    (*env)->ReleaseDoubleArrayElements(env, jL, L, JNI_ABORT);
    (*env)->ReleaseDoubleArrayElements(env, jD, D, JNI_ABORT);
    (*env)->ReleaseDoubleArrayElements(env, jsnr, S, JNI_ABORT);
    (*env)->ReleaseIntArrayElements(env, jlli, lli, JNI_ABORT);
    {
        jdoubleArray r = (*env)->NewDoubleArray(env, 16);
        (*env)->SetDoubleArrayRegion(env, r, 0, 16, out);
        return r;
    }
}

/*
 * Status stream & base. Return double[]:
 *   0 ntripState(-1 error,0 close,1 wait,2 connect,3 active) 1 bytes 2 bps
 *   3 baseLat 4 baseLon 5 baseH (0 = belum ada) 6 nbase 7 n pesan
 *   lalu pasangan (type, umur detik) untuk tiap jenis pesan RTCM yang diterima.
 * Pesan status teks lewat statusMessage().
 */
JNIEXPORT jdoubleArray JNICALL JFN(status)(JNIEnv *env, jclass cls) {
    double out[8 + 2 * 64];
    int n = 8, i, nm = 0;
    char msg[MAXSTRMSG] = "";
    gtime_t now = utc2gpst(timeget());
    memset(out, 0, sizeof(out));
    pthread_mutex_lock(&LOCK);
    if (E.open) {
        out[0] = strstat(&E.base, msg);
        out[1] = (double)E.bytes;
        out[2] = E.bps;
        if (norm(E.rtk.rb, 3) > 0) {
            double pos[3];
            ecef2pos(E.rtk.rb, pos);
            out[3] = pos[0] * R2D; out[4] = pos[1] * R2D; out[5] = pos[2];
        }
        out[6] = E.nbase;
        for (i = 1; i < 400 && nm < 64; i++) {
            if (!E.msgcount[i]) continue;
            out[n++] = rtcm_type(i);
            out[n++] = E.msgtime[i].time ? timediff(now, E.msgtime[i]) : -1;
            nm++;
        }
        out[7] = nm;
        if (msg[0]) strncpy(E.err, msg, sizeof(E.err) - 1);
    }
    pthread_mutex_unlock(&LOCK);
    {
        jdoubleArray r = (*env)->NewDoubleArray(env, n);
        (*env)->SetDoubleArrayRegion(env, r, 0, n, out);
        return r;
    }
}

JNIEXPORT jstring JNICALL JFN(statusMessage)(JNIEnv *env, jclass cls) {
    char m[256];
    pthread_mutex_lock(&LOCK);
    strncpy(m, E.err, sizeof(m) - 1);
    m[sizeof(m) - 1] = '\0';
    pthread_mutex_unlock(&LOCK);
    return (*env)->NewStringUTF(env, m);
}

/** Satelit base pada epoch terakhir: larik nomor satelit RTKLIB → "G05" dst. */
JNIEXPORT jobjectArray JNICALL JFN(baseSatellites)(JNIEnv *env, jclass cls) {
    char ids[MAXOBS][8];
    int n = 0, i;
    jobjectArray arr;
    pthread_mutex_lock(&LOCK);
    for (i = 0; i < E.nbase && n < MAXOBS; i++) satno2id(E.baseobs[i].sat, ids[n++]);
    pthread_mutex_unlock(&LOCK);
    arr = (*env)->NewObjectArray(env, n, (*env)->FindClass(env, "java/lang/String"), NULL);
    for (i = 0; i < n; i++) {
        jstring s = (*env)->NewStringUTF(env, ids[i]);
        (*env)->SetObjectArrayElement(env, arr, i, s);
        (*env)->DeleteLocalRef(env, s);
    }
    return arr;
}

/** Ringkasan epoch terakhir (teks Inggris, lihat diagnose). */
JNIEXPORT jstring JNICALL JFN(diagnosis)(JNIEnv *env, jclass cls) {
    char d[sizeof(E.diag)];
    pthread_mutex_lock(&LOCK);
    memcpy(d, E.diag, sizeof(d));
    pthread_mutex_unlock(&LOCK);
    return (*env)->NewStringUTF(env, d);
}

/**
 * Olah ulang rekaman; mesin real-time harus mati. [jcount] int[4] diisi jumlah
 * epoch, Fix, Float, DGPS. Return "" atau alasan gagal.
 */
JNIEXPORT jstring JNICALL JFN(reprocess)(JNIEnv *env, jclass cls, jstring jobs, jstring jbase,
                                         jstring jout, jdouble elmaskDeg, jintArray jcount) {
    const char *obs = (*env)->GetStringUTFChars(env, jobs, NULL);
    const char *base = (*env)->GetStringUTFChars(env, jbase, NULL);
    const char *out = (*env)->GetStringUTFChars(env, jout, NULL);
    const char *fail = "Phone RTK is running";
    jint jc[4];
    int count[4] = {0}, i;
    pthread_mutex_lock(&LOCK);
    PROGRESS = 0;
    if (!E.open) fail = reprocess(obs, base, out, elmaskDeg, count);
    pthread_mutex_unlock(&LOCK);
    for (i = 0; i < 4; i++) jc[i] = count[i];
    (*env)->SetIntArrayRegion(env, jcount, 0, 4, jc);
    (*env)->ReleaseStringUTFChars(env, jobs, obs);
    (*env)->ReleaseStringUTFChars(env, jbase, base);
    (*env)->ReleaseStringUTFChars(env, jout, out);
    return (*env)->NewStringUTF(env, fail ? fail : "");
}

/** Hentikan (atau izinkan lagi) olah ulang; aman dari thread mana pun. */
JNIEXPORT void JNICALL JFN(cancelReprocess)(JNIEnv *env, jclass cls, jboolean cancel) {
    CANCEL = cancel ? 1 : 0;
}

/** Kemajuan olah ulang 0..1000; aman dari thread mana pun. */
JNIEXPORT jint JNICALL JFN(reprocessProgress)(JNIEnv *env, jclass cls) {
    return PROGRESS;
}
