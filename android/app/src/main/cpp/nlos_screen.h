/*
 * Buang sinyal pantulan (NLOS) dari observasi HP sebelum RTKLIB.
 *
 * Di antara gedung, antena HP menerima satelit yang tertutup lewat pantulan:
 * pseudorange-nya kelebihan puluhan sampai ratusan meter. Batas residual
 * RTKLIB diukur dari posisi yang sudah ditarik sinyal itu, jadi tidak
 * menolong. Di sini posisi DGNSS dicari dengan bobot yang makin ketat
 * (graduated Geman-McClure): dimulai dari semua satelit, berakhir pada
 * kelompok terbesar yang saling cocok. Sinyal di luar kelompok dibuang.
 */
#ifndef NLOS_SCREEN_H
#define NLOS_SCREEN_H

#include <math.h>
#include <string.h>
#include "rtklib/rtklib.h"

#ifndef NLOS_SCALE
#define NLOS_SCALE 8.0           /* m, skala akhir ~ noise pseudorange HP */
#endif
#ifndef NLOS_LIMIT
#define NLOS_LIMIT 15.0          /* m, residual di atas ini = pantulan */
#endif
#ifndef NLOS_NEGATIVE
#define NLOS_NEGATIVE 3.0        /* kelonggaran skala untuk residual negatif */
#endif
#ifndef NLOS_KEEP
#define NLOS_KEEP 30.0           /* m, gerak wajar sejak epoch sebelumnya */
#endif
#ifndef NLOS_PREFER
#define NLOS_PREFER 1.1          /* utamakan kelanjutan posisi sebelumnya */
#endif
#ifndef NLOS_MIN_SATS
#define NLOS_MIN_SATS 7          /* satelit yang saling cocok, paling sedikit */
#endif
#define NLOS_GROUPS (4 * NFREQ)  /* GPS/GAL/BDS/QZS x frekuensi */
#define NLOS_NX (4 + NLOS_GROUPS)
#define NLOS_BIAS 15.0           /* m, beda jam antar sistem/frekuensi */

typedef struct {
    int i, f, group;
    double rs[3], y, w;          /* y: pseudorange terkoreksi base */
    double e[3], v;
} nlos_row_t;

static double nlos_sq(double v) { return v * v; }

static int nlos_system(int sat) {
    switch (satsys(sat, NULL)) {
        case SYS_GPS: return 0;
        case SYS_GAL: return 1;
        case SYS_CMP: return 2;
        case SYS_QZS: return 3;
    }
    return -1;
}

/* Jarak model (geometri - jam satelit + troposfer) di [rr]; 0 = tak bisa. */
static int nlos_range(const double *rr, const double *rs, double clk, gtime_t t,
                      double elmin, double *e, double *range) {
    static const double zenith[2] = {0.0, 90.0 * D2R};
    double pos[3], azel[2], r = geodist(rs, rr, e);
    if (r <= 0.0) return 0;
    ecef2pos(rr, pos);
    if (satazel(pos, e, azel) < elmin) return 0;
    *range = r - CLIGHT * clk + tropmodel(t, pos, zenith, 0.0) * tropmapf(t, pos, azel, NULL);
    return 1;
}

static int nlos_sat(const obsd_t *o, double P, gtime_t t, const nav_t *nav,
                    const prcopt_t *opt, double *rs, double *clk) {
    obsd_t ob;
    double s[6], dts[2], var;
    int svh;
    memset(&ob, 0, sizeof(ob));
    ob.time = o->time;
    ob.sat = o->sat;
    ob.P[0] = P;
    satposs(t, &ob, 1, nav, opt->sateph, s, dts, &var, &svh);
    if (norm(s, 3) < 1.0 || satexclude(o->sat, var, svh, opt)) return 0;
    memcpy(rs, s, 3 * sizeof(double));
    *clk = dts[0];
    return 1;
}

/*
 * Pantulan hanya bisa MENAMBAH jarak: residual negatif besar berarti posisinya
 * yang salah, jadi tidak boleh diabaikan semudah residual positif.
 */
static double nlos_weight(double v, double scale) {
    double s = v < 0.0 ? scale * NLOS_NEGATIVE : scale;
    return nlos_sq(nlos_sq(s) / (nlos_sq(s) + nlos_sq(v)));
}

/*
 * Posisi DGNSS robust mulai dari [rr] (ikut diubah). [scale] 0 = posisi awal
 * belum diketahui: kuadrat terkecil biasa dulu, lalu diperketat dari residual
 * terbesar. Return skor kecocokan, -1 bila gagal.
 */
static double nlos_solve(nlos_row_t *R, int n, const obsd_t *obs, double *rr, double scale) {
    double x[NLOS_NX] = {0}, score = 0.0;
    int it, i, j, k, plain = scale > 0.0 ? 0 : 5;
    for (it = 0; it < 40; it++) {
        double N[NLOS_NX * NLOS_NX] = {0}, b[NLOS_NX] = {0}, worst = 0.0;
        score = 0.0;
        if (it == 0 && !plain) { /* jam dari median, posisi sudah dipercaya */
            double v[MAXOBS * NFREQ], rng, t;
            for (i = 0; i < n; i++) {
                if (!nlos_range(rr, R[i].rs, 0.0, obs[R[i].i].time, -PI, R[i].e, &rng)) return -1.0;
                v[i] = R[i].y - rng;
                for (j = i; j > 0 && v[j] < v[j - 1]; j--) { t = v[j]; v[j] = v[j - 1]; v[j - 1] = t; }
            }
            x[3] = v[n / 3]; /* pantulan ada di sisi atas */
        }
        for (i = 0; i < n; i++) {
            nlos_row_t *r = R + i;
            double h[NLOS_NX] = {0}, rng, w = r->w, g = 1.0;
            if (!nlos_range(rr, r->rs, 0.0, obs[r->i].time, -PI, r->e, &rng)) return -1.0;
            r->v = r->y - rng - x[3] - x[4 + r->group];
            if (fabs(r->v) > worst) worst = fabs(r->v);
            if (it >= plain) g = nlos_weight(r->v, scale);
            score += w * g;
            w *= g;
            for (k = 0; k < 3; k++) h[k] = -r->e[k];
            h[3] = h[4 + r->group] = 1.0;
            for (j = 0; j < NLOS_NX; j++) {
                if (h[j] == 0.0) continue;
                b[j] += w * h[j] * r->v;
                for (k = 0; k < NLOS_NX; k++) N[j + k * NLOS_NX] += w * h[j] * h[k];
            }
        }
        if (it == 39) break;
        for (k = 0; k < NLOS_GROUPS; k++) {
            double w = nlos_sq(NLOS_SCALE / NLOS_BIAS);
            N[(4 + k) * (1 + NLOS_NX)] += w;
            b[4 + k] -= w * x[4 + k];
        }
        if (matinv(N, NLOS_NX)) return -1.0;
        for (j = 0; j < NLOS_NX; j++) {
            double dx = 0.0;
            for (k = 0; k < NLOS_NX; k++) dx += N[j + k * NLOS_NX] * b[k];
            if (j < 3) rr[j] += dx; else x[j] += dx;
        }
        if (it + 1 == plain) scale = worst;
        else if (it >= plain) scale *= 0.8;
        if (scale < NLOS_SCALE) scale = NLOS_SCALE;
    }
    return score;
}

/*
 * obs[0..nu-1] rover dan base[0..nb-1], keduanya urut satelit. [rr] masuk =
 * posisi DGNSS epoch sebelumnya bila masih baru (nol = tidak ada), keluar =
 * posisi epoch ini. Return jumlah sinyal yang dibuang, -1 bila satelit terlalu
 * sedikit untuk menilai (observasi tidak diubah).
 */
static int nlos_screen(obsd_t *obs, int nu, const obsd_t *base, int nb, const nav_t *nav,
                       const double *rb, const prcopt_t *opt, double *rr) {
    static nlos_row_t R[MAXOBS * NFREQ], T[MAXOBS * NFREQ];
    double fresh[3], best, score;
    int i, j, f, k, n = 0, sats = 0, rejected = 0;

    if (norm(rb, 3) <= 0.0) return -1;
    for (i = j = 0; i < nu && j < nb; ) {
        int s;
        if (obs[i].sat < base[j].sat) { i++; continue; }
        if (obs[i].sat > base[j].sat) { j++; continue; }
        if ((s = nlos_system(obs[i].sat)) >= 0 && (satsys(obs[i].sat, NULL) & opt->navsys)) {
            int used = 0;
            for (f = 0; f < NFREQ; f++) {
                double rsb[3], clkb, clk, e[3], rng;
                nlos_row_t *r = R + n;
                if (obs[i].P[f] == 0.0 || base[j].P[f] == 0.0) continue;
                if (!nlos_sat(obs + i, obs[i].P[f], obs[i].time, nav, opt, r->rs, &clk) ||
                    !nlos_sat(base + j, base[j].P[f], obs[i].time, nav, opt, rsb, &clkb) ||
                    !nlos_range(rb, rsb, clkb, base[j].time, 0.0, e, &rng)) continue;
                r->i = i; r->f = f; r->group = s * NFREQ + f;
                r->y = obs[i].P[f] - (base[j].P[f] - rng) + CLIGHT * clk;
                /* sinyal lemah lebih sering pantulan */
                r->w = pow(10.0, (obs[i].SNR[f] > 40.0f ? 0.0 : obs[i].SNR[f] - 40.0) / 20.0);
                n++;
                used = 1;
            }
            sats += used;
        }
        i++; j++;
    }
    if (sats < NLOS_MIN_SATS) return -1;

    /* Dua titik awal: dari nol, dan dari posisi sebelumnya; pilih yang paling
     * banyak satelitnya cocok. */
    for (k = 0; k < 3; k++) fresh[k] = rb[k];
    memcpy(T, R, n * sizeof(nlos_row_t));
    best = nlos_solve(T, n, obs, fresh, 0.0);
    if (norm(rr, 3) > 0.0 && (score = nlos_solve(R, n, obs, rr, NLOS_KEEP)) * NLOS_PREFER >= best)
        best = score;
    else {
        memcpy(R, T, n * sizeof(nlos_row_t));
        for (k = 0; k < 3; k++) rr[k] = fresh[k];
    }
    if (best < 0.0) return -1;

    /* Tiga koordinat + jam: perlu satelit lebih agar kesepakatan berarti. */
    for (i = 0, sats = 0, j = -1; i < n; i++) {
        if (fabs(R[i].v) > NLOS_LIMIT || R[i].i == j) continue;
        j = R[i].i;
        sats++;
    }
    if (sats < NLOS_MIN_SATS) return -1;

    for (i = 0; i < n; i++) {
        nlos_row_t *r = R + i;
        if (fabs(r->v) <= NLOS_LIMIT) continue;
        obs[r->i].P[r->f] = obs[r->i].L[r->f] = 0.0;
        rejected++;
    }
    return rejected;
}

#endif
